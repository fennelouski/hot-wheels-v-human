import Foundation
import Network
import CryptoKit
import Security

/// One authenticated, ordered stream per player. Unlike a shared MCSession,
/// guests cannot message one another or impersonate the arena. Bonjour only
/// carries a fresh public room alias; never a child's name, device name or PIN.
@MainActor final class RaceWire {
    static let service = "_hwvh-race._tcp"
    static let maxFrame = 3_000_000
    static func parameters(code: String, room: String) -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 7
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        let label = Data("hwvh/2/\(room)".utf8)
        let key = Data(HMAC<SHA256>.authenticationCode(for: label, using: SymmetricKey(data: Data(code.utf8))))
        sec_protocol_options_add_pre_shared_key(options, key.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData,
                                                label.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    let id = UUID()
    private let connection: NWConnection
    private var stopped = false
    private var pending = 0
    private var lastSeen = ContinuousClock.now
    private var watchdog: Task<Void, Never>?
    private var onClose: (() -> Void)?
    private var onPacket: ((Data) -> Void)?

    init(_ connection: NWConnection) { self.connection = connection }

    func start(ready: @escaping () -> Void, packet: @escaping (Data) -> Void, closed: @escaping () -> Void) {
        onClose = closed
        onPacket = packet
        connection.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                guard let self, !self.stopped else { return }
                switch state {
                case .ready:
                    ready()
                    self.read(bytes: 4, header: true)
                case .failed, .cancelled: self.close()
                default: break
                }
            }
        }
        connection.start(queue: .main)
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard let self, !self.stopped else { return }
                if self.lastSeen.duration(to: .now) > .seconds(10) { self.close(); return }
                if case .ready = self.connection.state { self.write(Data(), transient: true) }
            }
        }
    }

    /// Zero length is a keepalive. If the link falls behind, drop only
    /// transient samples *before* enqueueing; never strand a finish packet.
    func write(_ payload: Data, transient: Bool = false) {
        guard !stopped, !transient || pending < 2 else { return }
        guard payload.count <= Self.maxFrame, pending < 32 else { close(); return }
        var length = UInt32(payload.count).bigEndian
        let bytes = withUnsafeBytes(of: &length) { Data($0) } + payload
        pending += 1
        connection.send(content: bytes, completion: .contentProcessed { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.pending -= 1
                if error != nil { self.close() }
            }
        })
    }

    private func read(bytes: Int, header: Bool) {
        connection.receive(minimumIncompleteLength: bytes, maximumLength: bytes) { [weak self] data, _, ended, error in
            DispatchQueue.main.async {
                guard let self, !self.stopped else { return }
                guard let data, data.count == bytes, error == nil else { self.close(); return }
                self.lastSeen = .now
                if header {
                    let length = Int(data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian)
                    guard length <= Self.maxFrame else { self.close(); return }
                    if length > 0 { self.read(bytes: length, header: false); return }
                } else { self.onPacket?(data) }
                if ended { self.close() }
                else if !self.stopped { self.read(bytes: 4, header: true) }
            }
        }
    }

    func close() {
        guard !stopped else { return }
        stopped = true
        connection.stateUpdateHandler = nil
        connection.cancel()
        watchdog?.cancel()
        onPacket = nil
        onClose?()
        onClose = nil
    }
}
