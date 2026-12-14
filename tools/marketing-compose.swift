#!/usr/bin/env swift
// Explicit native-capture manifest → complete ten-image platform galleries.
// Usage: swift tools/marketing-compose.swift [--validate] MANIFEST.json
//        swift tools/marketing-compose.swift --self-test
// Relative paths resolve beside the manifest. No screenshot discovery or UI redrawing.

import AppKit
import CoreText
import CryptoKit
import ImageIO

struct MarketingError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw MarketingError(message: message) }
}

// Preserve arbitrary native-capture fields, including arrays and numeric values.
enum JSONValue: Codable, Equatable {
    case string(String), bool(Bool), integer(Int64), unsigned(UInt64), number(Double)
    case array([JSONValue]), object([String: JSONValue]), null
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let v = try? value.decode(Bool.self) { self = .bool(v) }
        else if let v = try? value.decode(String.self) { self = .string(v) }
        else if let v = try? value.decode(Int64.self) { self = .integer(v) }
        else if let v = try? value.decode(UInt64.self) { self = .unsigned(v) }
        else if let v = try? value.decode(Double.self) { self = .number(v) }
        else if let v = try? value.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try value.decode([String: JSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .string(let v): try value.encode(v)
        case .bool(let v): try value.encode(v)
        case .integer(let v): try value.encode(v)
        case .unsigned(let v): try value.encode(v)
        case .number(let v): try value.encode(v)
        case .array(let v): try value.encode(v)
        case .object(let v): try value.encode(v)
        case .null: try value.encodeNil()
        }
    }
    var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }
}

enum Platform: String, Codable, CaseIterable {
    case pad = "ipad-13", tv = "apple-tv"
    var size: CGSize {
        switch self {
        case .pad: return CGSize(width: 2752, height: 2064)
        case .tv: return CGSize(width: 1920, height: 1080)
        }
    }
}
struct Capture: Codable {
    var id: String
    var path: String
    var platform: Platform
    var sha256: String
    var nativeCapture: [String: JSONValue]
}
struct ClaimEvidence: Codable {
    var status: String
    var summary: String
    var sourceBuildRef: String
    var proofPath: String
    var proofSHA256: String
}
struct MarketingImage: Codable {
    var id: String
    var headline: String
    var featureID: String
    var evidence: ClaimEvidence
    var hero: String
    var left: String?
    var right: String?
    var captureIDs: [String] { [left, right, hero].compactMap { $0 } }
}
struct Gallery: Codable {
    var platform: Platform
    var images: [MarketingImage]
}
struct Manifest: Codable {
    var schemaVersion: Int
    var revision: String
    var sourceBuildRef: String
    var outputDirectory: String
    var captures: [Capture]
    var galleries: [Gallery]
    var pendingPlatforms: [Platform]? = nil
}
struct LoadedCapture {
    let metadata: Capture
    let url: URL
    let image: CGImage
    let encodedPixelWidth: Int
    let encodedPixelHeight: Int
    let sourceOrientation: Int
}
struct CompatibleCapture: Codable {
    var id: String
    var platform: Platform
    var sha256: String
    var sourceRevision: String
    var sourceBuildRef: String
    var workingTreeInputsSHA256: String
    var reviewedScope: String
}
struct SourceCompatibilityProof: Codable {
    var schemaVersion: Int
    var status: String
    var targetRevision: String
    var targetSourceBuildRef: String
    var targetNativeInputsPath: String
    var targetNativeInputsSHA256: String
    var captures: [CompatibleCapture]
}

enum Palette: String, Codable, CaseIterable {
    case navyTrackLoops, yellowPitGrid, orangeLaunchLanes, blueToyBlocks
    var colors: (top: NSColor, bottom: NSColor, accent: NSColor) {
        switch self {
        case .navyTrackLoops:
            return (color(15/255, 38/255, 72/255), color(4/255, 14/255, 30/255), color(1, 116/255, 34/255))
        case .yellowPitGrid:
            return (color(1, 215/255, 55/255), color(245/255, 175/255, 20/255), color(17/255, 36/255, 65/255))
        case .orangeLaunchLanes:
            return (color(251/255, 114/255, 32/255), color(176/255, 55/255, 17/255), color(1, 221/255, 83/255))
        case .blueToyBlocks:
            return (color(23/255, 82/255, 127/255), color(9/255, 32/255, 61/255), color(106/255, 202/255, 234/255))
        }
    }
    var headlineColor: NSColor { self == .yellowPitGrid ? color(17/255, 36/255, 65/255) : .white }
}

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}
func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
func isHex(_ text: String, length: Int) -> Bool {
    text.count == length && text.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "0123456789abcdef").contains($0) }
}
func resolve(_ path: String, beside base: URL) -> URL {
    (path.hasPrefix("/") ? URL(fileURLWithPath: path) : base.appendingPathComponent(path)).standardizedFileURL
}
func safeID(_ id: String) -> Bool {
    !id.isEmpty && id.count <= 80 && !id.hasPrefix(".") && !id.contains("..") && id.unicodeScalars.allSatisfy {
        CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" || $0 == "."
    }
}
func validDate(_ string: String) -> Bool {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if formatter.date(from: string) != nil { return true }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: string) != nil
}

func validate(_ manifest: Manifest, beside base: URL, testOnly: Bool = false) throws -> [String: LoadedCapture] {
    try require(manifest.schemaVersion == 1, "Unknown manifest schemaVersion.")
    try require(isHex(manifest.revision.lowercased(), length: 40), "revision must be the full 40-character Git SHA.")
    try require(!manifest.sourceBuildRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Missing sourceBuildRef.")
    try require(!manifest.outputDirectory.isEmpty, "Missing outputDirectory.")
    let output = resolve(manifest.outputDirectory, beside: base)
    try require(testOnly || output.pathComponents.contains("app-store-audit"), "Outputs must be inside app-store-audit.")
    let included = Set(manifest.galleries.map(\.platform))
    let pending = Set(manifest.pendingPlatforms ?? [])
    try require(!included.isEmpty && included.count == manifest.galleries.count,
                "Include one complete gallery per available platform, without duplicates.")
    try require(pending.count == (manifest.pendingPlatforms ?? []).count
                && pending == Set(Platform.allCases).subtracting(included),
                "Explicitly list every unavailable platform in pendingPlatforms; omit it only for a complete two-platform export.")
    try require(manifest.captures.allSatisfy { included.contains($0.platform) },
                "Capture records must belong to an included gallery; keep pending sources in a separate draft manifest.")
    try require(Set(manifest.captures.map(\.id)).count == manifest.captures.count, "Duplicate capture IDs.")
    var loaded: [String: LoadedCapture] = [:]
    var effectiveInputHashes = Set<String>()
    for capture in manifest.captures {
        try require(safeID(capture.id), "Unsafe capture ID: \(capture.id).")
        try require(isHex(capture.sha256.lowercased(), length: 64), "\(capture.id): missing or invalid SHA-256.")
        let provenance = capture.nativeCapture
        let kind = provenance["kind"]?.string
        try require(kind == "native-screenshot" || (testOnly && kind == "test-only-solid-fixture"),
                    "\(capture.id): native capture provenance is required.")
        try require(provenance["platform"]?.string == capture.platform.rawValue, "\(capture.id): provenance platform mismatch.")
        let currentSource = provenance["revision"]?.string == manifest.revision
            && provenance["sourceBuildRef"]?.string == manifest.sourceBuildRef
        let compatibilityPath = provenance["sourceCompatibilityProofPath"]?.string
        let compatibilityHash = provenance["sourceCompatibilityProofSHA256"]?.string
        if !currentSource || compatibilityPath != nil || compatibilityHash != nil {
            try require(!currentSource && !(compatibilityPath?.isEmpty ?? true)
                        && isHex(compatibilityHash ?? "", length: 64),
                        "\(capture.id): older captures require a paired, scoped source compatibility proof.")
            let proofURL = resolve(compatibilityPath!, beside: base)
            let bytes = try Data(contentsOf: proofURL)
            try require(digest(bytes) == compatibilityHash, "\(capture.id): source compatibility proof changed.")
            let proof = try JSONDecoder().decode(SourceCompatibilityProof.self, from: bytes)
            try require(proof.schemaVersion == 1 && proof.status == "verified-native-source-compatibility"
                        && proof.targetRevision == manifest.revision
                        && proof.targetSourceBuildRef == manifest.sourceBuildRef,
                        "\(capture.id): source compatibility proof must name this exact target release.")
            let allowed = proof.captures.filter { $0.id == capture.id }
            try require(allowed.count == 1, "\(capture.id): source compatibility scope does not include this capture exactly once.")
            let record = allowed[0]
            try require(record.platform == capture.platform && record.sha256 == capture.sha256
                        && isHex(record.sourceRevision, length: 40)
                        && record.sourceRevision == provenance["revision"]?.string
                        && record.sourceBuildRef == provenance["sourceBuildRef"]?.string
                        && record.workingTreeInputsSHA256 == provenance["workingTreeInputsSHA256"]?.string
                        && !record.reviewedScope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "\(capture.id): compatibility scope must match original pixels, source, platform and reviewed behavior.")
            let targetInputBytes = try Data(contentsOf: resolve(proof.targetNativeInputsPath, beside: proofURL.deletingLastPathComponent()))
            try require(isHex(proof.targetNativeInputsSHA256, length: 64)
                        && digest(targetInputBytes) == proof.targetNativeInputsSHA256,
                        "\(capture.id): target frozen-input proof changed.")
            if !testOnly {
                let targetInputs = try JSONSerialization.jsonObject(with: targetInputBytes) as? [String: Any]
                try require(targetInputs?["revision"] as? String == manifest.revision,
                            "\(capture.id): target input proof must identify this release revision.")
            }
            effectiveInputHashes.insert(proof.targetNativeInputsSHA256)
        } else if let hash = provenance["workingTreeInputsSHA256"]?.string {
            effectiveInputHashes.insert(hash)
        }
        for field in ["device", "captureMethod", "capturedAtUTC"] {
            try require(!(provenance[field]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
                        "\(capture.id): missing nativeCapture.\(field).")
        }
        try require(validDate(provenance["capturedAtUTC"]!.string!), "\(capture.id): invalid capture timestamp.")
        if !testOnly {
            for field in ["deviceIdentifier", "workingTreeInputsPath", "workingTreeInputsSHA256", "attachmentManifestPath", "attachmentManifestSHA256"] {
                try require(!(provenance[field]?.string?.isEmpty ?? true), "\(capture.id): missing nativeCapture.\(field).")
            }
        }
        for (pathField, hashField) in [("workingTreeInputsPath", "workingTreeInputsSHA256"),
                                      ("attachmentManifestPath", "attachmentManifestSHA256"),
                                      ("testHarnessInputsPath", "testHarnessInputsSHA256"),
                                      ("nativeBuildRecordPath", "nativeBuildRecordSHA256"),
                                      ("testResultSummaryPath", "testResultSummarySHA256"),
                                      ("testResultDetailsPath", "testResultDetailsSHA256")] {
            let proofPath = provenance[pathField]?.string
            let proofHash = provenance[hashField]?.string
            if proofPath != nil || proofHash != nil {
                try require(!(proofPath?.isEmpty ?? true) && isHex(proofHash?.lowercased() ?? "", length: 64),
                            "\(capture.id): \(pathField) and \(hashField) must be supplied together.")
                let proofBytes = try Data(contentsOf: resolve(proofPath!, beside: base))
                try require(digest(proofBytes) == proofHash!.lowercased(),
                            "\(capture.id): \(pathField) proof has changed.")
            }
        }
        let url = resolve(capture.path, beside: base)
        let fileExtension = url.pathExtension.lowercased()
        try require(["png", "jpg", "jpeg"].contains(fileExtension), "\(capture.id): original captures must be PNG or JPEG files.")
        let data = try Data(contentsOf: url)
        try require(digest(data) == capture.sha256.lowercased(), "\(capture.id): source capture hash changed.")
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let sourceType = CGImageSourceGetType(source) as String?,
              (fileExtension == "png" ? sourceType == "public.png" : sourceType == "public.jpeg"),
              CGImageSourceGetCount(source) == 1,
              let encodedImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw MarketingError(message: "\(capture.id): unsupported or unreadable native capture.")
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let orientation = (properties?[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
        try require((1...8).contains(orientation), "\(capture.id): unsupported source orientation metadata.")
        let image: CGImage
        if orientation == 1 {
            image = encodedImage
        } else {
            // Honor native screenshot metadata without rewriting, cropping or retouching the original.
            guard let orientedImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(encodedImage.width, encodedImage.height)
            ] as CFDictionary) else {
                throw MarketingError(message: "\(capture.id): cannot apply standard source orientation.")
            }
            let swapsAxes = (5...8).contains(orientation)
            try require(orientedImage.width == (swapsAxes ? encodedImage.height : encodedImage.width)
                        && orientedImage.height == (swapsAxes ? encodedImage.width : encodedImage.height),
                        "\(capture.id): orientation normalization must retain full native pixel dimensions.")
            image = orientedImage
        }
        let aspect = CGFloat(image.width) / CGFloat(image.height)
        let appropriateShape: Bool
        switch capture.platform {
        case .pad: appropriateShape = (1.20...1.50).contains(aspect)
        case .tv: appropriateShape = (1.76...1.80).contains(aspect)
        }
        try require(appropriateShape, "\(capture.id): source orientation/aspect does not match \(capture.platform.rawValue).")
        if !testOnly {
            let acceptedSize: Bool
            switch capture.platform {
            case .pad: acceptedSize = [(2752, 2064), (2732, 2048)].contains { $0.0 == image.width && $0.1 == image.height }
            case .tv: acceptedSize = [(1920, 1080), (3840, 2160)].contains { $0.0 == image.width && $0.1 == image.height }
            }
            try require(acceptedSize, "\(capture.id): capture must retain an accepted native landscape size for its platform.")
        }
        loaded[capture.id] = LoadedCapture(metadata: capture, url: url, image: image,
                                          encodedPixelWidth: encodedImage.width, encodedPixelHeight: encodedImage.height,
                                          sourceOrientation: orientation)
    }
    if !testOnly {
        try require(effectiveInputHashes.count == 1,
                    "All marketing captures must match one frozen release, directly or through scoped source compatibility proof.")
    }
    for gallery in manifest.galleries {
        try require(gallery.images.count == 10, "\(gallery.platform.rawValue): exactly 10 marketing images are required.")
        try require(Set(gallery.images.map(\.id)).count == 10, "\(gallery.platform.rawValue): duplicate output IDs.")
        for image in gallery.images {
            try require(safeID(image.id), "Unsafe output ID: \(image.id).")
            let words = image.headline.split(whereSeparator: { $0.isWhitespace })
            try require(!words.isEmpty && words.count <= 8 && image.headline.count <= 60,
                        "\(image.id): use a short headline (at most 8 words / 60 characters).")
            try require(safeID(image.featureID), "\(image.id): missing featureID.")
            try require(image.evidence.status == "verified-native-build" || (testOnly && image.evidence.status == "test-only-geometry"),
                        "\(image.id): the headline claim needs verification against the frozen native build.")
            try require(image.evidence.sourceBuildRef == manifest.sourceBuildRef, "\(image.id): headline proof build mismatch.")
            try require(!image.evidence.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "\(image.id): explain the observed behavior that supports the headline.")
            try require(isHex(image.evidence.proofSHA256.lowercased(), length: 64), "\(image.id): missing headline proof hash.")
            let claimProof = try Data(contentsOf: resolve(image.evidence.proofPath, beside: base))
            try require(digest(claimProof) == image.evidence.proofSHA256.lowercased(), "\(image.id): headline proof has changed.")
            try require(Set(image.captureIDs).count == image.captureIDs.count, "\(image.id): each layer must use a distinct capture.")
            guard let hero = loaded[image.hero] else {
                throw MarketingError(message: "\(image.id): unknown hero capture \(image.hero).")
            }
            for id in image.captureIDs {
                guard let capture = loaded[id] else { throw MarketingError(message: "\(image.id): unknown capture \(id).") }
                try require(capture.metadata.platform == gallery.platform, "\(image.id): capture \(id) belongs to another platform.")
                try require(capture.metadata.nativeCapture["device"] == hero.metadata.nativeCapture["device"],
                            "\(image.id): supporting captures must come from the hero's device.")
                if let deviceID = hero.metadata.nativeCapture["deviceIdentifier"] {
                    try require(capture.metadata.nativeCapture["deviceIdentifier"] == deviceID,
                                "\(image.id): supporting capture deviceIdentifier mismatch.")
                }
            }
        }
    }
    return loaded
}

struct LayerTransform: Codable {
    let captureID: String
    let role: String
    let centerX: CGFloat
    let centerY: CGFloat
    let width: CGFloat
    let height: CGFloat
    // CSS/screen convention: negative = counterclockwise, positive = clockwise.
    let rotationDegreesClockwise: CGFloat
    let uniformScale: CGFloat
    let framePadding: CGFloat
}
func layers(for image: MarketingImage, platform: Platform, index: Int, captures: [String: LoadedCapture]) -> [LayerTransform] {
    let size = platform.size, width = size.width, height = size.height
    let variation = CGFloat(index % 3), padding = width * 0.007
    var result: [LayerTransform] = []
    func layer(_ id: String, role: String, center: CGPoint, maxWidth: CGFloat, maxHeight: CGFloat, angle: CGFloat) -> LayerTransform {
        let source = captures[id]!.image
        let scale = min(maxWidth / CGFloat(source.width), maxHeight / CGFloat(source.height))
        return LayerTransform(captureID: id, role: role, centerX: center.x, centerY: center.y,
                              width: CGFloat(source.width) * scale, height: CGFloat(source.height) * scale,
                              rotationDegreesClockwise: angle, uniformScale: scale, framePadding: padding)
    }
    let fanAngle = 9 + variation * 2
    if let left = image.left {
        result.append(layer(left, role: "left", center: CGPoint(x: width * 0.24, y: height * 0.40),
                            maxWidth: width * 0.64, maxHeight: height * 0.61,
                            angle: -fanAngle))
    }
    if let right = image.right {
        result.append(layer(right, role: "right", center: CGPoint(x: width * 0.76, y: height * 0.40),
                            maxWidth: width * 0.64, maxHeight: height * 0.61,
                            angle: fanAngle))
    }
    let source = captures[image.hero]!.image
    let hasFans = image.left != nil || image.right != nil
    let heroWidth = width * (hasFans ? 0.88 : 0.90)
    let heroScale = min(heroWidth / CGFloat(source.width), height * (0.69 - variation * 0.01) / CGFloat(source.height))
    let heroHeight = CGFloat(source.height) * heroScale
    result.append(LayerTransform(captureID: image.hero, role: "hero", centerX: width / 2,
                                 centerY: height * 0.76 - heroHeight / 2,
                                 width: CGFloat(source.width) * heroScale, height: heroHeight,
                                 rotationDegreesClockwise: 0, uniformScale: heroScale, framePadding: padding))
    return result
}

func background(_ context: CGContext, size: CGSize, palette: Palette) {
    let width = size.width, height = size.height, colors = palette.colors
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [colors.bottom.cgColor, colors.top.cgColor] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
    context.saveGState()
    context.clip(to: CGRect(x: 0, y: 0, width: width, height: height * 0.79))
    context.setFillColor(colors.accent.withAlphaComponent(0.18).cgColor)
    context.setStrokeColor(colors.accent.withAlphaComponent(0.32).cgColor)
    context.setLineWidth(width * 0.002)
    switch palette {
    case .navyTrackLoops:
        // Toy orange lanes curl around the screenshots. No app pixels are generated.
        context.setLineCap(.round)
        for (index, inset) in [CGFloat(0.025), 0.105, 0.185].enumerated() {
            let rect = CGRect(x: -width * 0.15, y: -height * 0.24,
                              width: width * (1.27 - inset), height: height * (1.01 - inset))
            context.setStrokeColor(colors.accent.withAlphaComponent(0.14 + CGFloat(index) * 0.025).cgColor)
            context.setLineWidth(width * 0.026)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: width * 0.22,
                                  cornerHeight: height * 0.30, transform: nil))
            context.strokePath()
        }
    case .yellowPitGrid:
        // Warm play-mat checks and start-gate lines, kept below the headline.
        let cell = width * 0.075
        context.setFillColor(colors.accent.withAlphaComponent(0.07).cgColor)
        for row in 0..<12 {
            for column in 0..<16 where (row + column).isMultiple(of: 2) {
                context.fill(CGRect(x: CGFloat(column) * cell - cell,
                                    y: CGFloat(row) * cell - cell,
                                    width: cell, height: cell))
            }
        }
        context.setFillColor(colors.accent.withAlphaComponent(0.15).cgColor)
        context.fill(CGRect(x: width * 0.045, y: 0, width: width * 0.018, height: height * 0.75))
        context.fill(CGRect(x: width * 0.078, y: 0, width: width * 0.007, height: height * 0.75))
    case .orangeLaunchLanes:
        context.saveGState()
        context.translateBy(x: width * 0.50, y: height * 0.23)
        context.rotate(by: -.pi / 8)
        for (index, x) in [CGFloat(-0.53), -0.19, 0.15, 0.49].enumerated() {
            let laneWidth = width * 0.19
            context.setFillColor(colors.accent.withAlphaComponent(index.isMultiple(of: 2) ? 0.15 : 0.08).cgColor)
            context.fill(CGRect(x: width * x, y: -height * 0.70, width: laneWidth, height: height * 1.25))
            context.setStrokeColor(colors.accent.withAlphaComponent(0.26).cgColor)
            context.setLineWidth(width * 0.003)
            context.move(to: CGPoint(x: width * x + laneWidth * 0.15, y: -height * 0.6))
            context.addLine(to: CGPoint(x: width * x + laneWidth * 0.15, y: height * 0.5))
            context.strokePath()
        }
        context.restoreGState()
    case .blueToyBlocks:
        // Offset chunky pieces suggest a toy construction table.
        for row in 0..<5 {
            for column in 0..<8 {
                let x = CGFloat(column) * width * 0.15 - width * (row.isMultiple(of: 2) ? 0.025 : 0.08)
                let y = CGFloat(row) * height * 0.16 - height * 0.06
                let rect = CGRect(x: x, y: y, width: width * 0.105, height: height * 0.10)
                context.setFillColor(colors.accent.withAlphaComponent((row + column).isMultiple(of: 3) ? 0.12 : 0.055).cgColor)
                context.addPath(CGPath(roundedRect: rect, cornerWidth: width * 0.014,
                                      cornerHeight: width * 0.014, transform: nil))
                context.fillPath()
            }
        }
    }
    context.restoreGState()
}

func headline(_ text: String, context: CGContext, size: CGSize, foreground: NSColor = .white) throws {
    let portrait = size.height > size.width
    let area = CGRect(x: size.width * 0.055, y: size.height * 0.825,
                      width: size.width * 0.89, height: size.height * 0.135)
    var fontSize = portrait ? size.width * 0.087 : size.height * 0.077
    let minimum = portrait ? size.width * 0.050 : size.height * 0.050
    while fontSize >= minimum {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        let attributed = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: foreground, .paragraphStyle: paragraph
        ])
        let setter = CTFramesetterCreateWithAttributedString(attributed)
        let measured = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: attributed.length),
                                                                   nil, CGSize(width: area.width, height: .greatestFiniteMagnitude), nil)
        if measured.height <= area.height && measured.height <= fontSize * 2.7 {
            let path = CGPath(rect: CGRect(x: area.minX, y: area.midY - measured.height / 2 - 2,
                                          width: area.width, height: measured.height + 4), transform: nil)
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: attributed.length), path, nil)
            if CTFrameGetVisibleStringRange(frame).length == attributed.length {
                CTFrameDraw(frame, context)
                return
            }
        }
        fontSize -= 2
    }
    throw MarketingError(message: "Headline cannot fit without clipping: \(text)")
}

func draw(_ capture: CGImage, transform: LayerTransform, context: CGContext, canvas: CGSize) {
    context.saveGState()
    context.translateBy(x: transform.centerX, y: transform.centerY)
    // Core Graphics is bottom-left/y-up, so CSS clockwise angles change sign here.
    context.rotate(by: -transform.rotationDegreesClockwise * .pi / 180)
    let imageRect = CGRect(x: -transform.width / 2, y: -transform.height / 2,
                           width: transform.width, height: transform.height)
    let outer = imageRect.insetBy(dx: -transform.framePadding, dy: -transform.framePadding)
    let frame = CGPath(roundedRect: outer, cornerWidth: transform.framePadding,
                       cornerHeight: transform.framePadding, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -canvas.height * 0.006), blur: canvas.width * 0.025,
                      color: color(0, 0, 0, 0.40).cgColor)
    context.addPath(frame)
    context.setFillColor(NSColor.black.cgColor)
    context.fillPath()
    context.restoreGState()
    // No clipping, corner repainting, filters, overlays or retouching inside a capture.
    context.interpolationQuality = .high
    context.draw(capture, in: imageRect)
    context.restoreGState()
}

func jpeg(_ image: MarketingImage, platform: Platform, palette: Palette, transforms: [LayerTransform],
          captures: [String: LoadedCapture]) throws -> Data {
    let size = platform.size
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw MarketingError(message: "Cannot allocate sRGB composition context.")
    }
    background(context, size: size, palette: palette)
    for transform in transforms { draw(captures[transform.captureID]!.image, transform: transform, context: context, canvas: size) }
    // Text is outside capture regions; drawing last keeps shadows from obscuring it.
    try headline(image.headline, context: context, size: size, foreground: palette.headlineColor)
    guard let result = context.makeImage() else { throw MarketingError(message: "Cannot create composition.") }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
        throw MarketingError(message: "Cannot create JPEG destination.")
    }
    CGImageDestinationAddImage(destination, result, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
    try require(CGImageDestinationFinalize(destination), "Cannot encode JPEG.")
    try require(data.length < 10_000_000, "\(image.id): JPEG exceeds the 10 MB limit at quality 0.95.")
    guard let encodedSource = CGImageSourceCreateWithData(data, nil),
          let encoded = CGImageSourceCreateImageAtIndex(encodedSource, 0, nil) else {
        throw MarketingError(message: "\(image.id): JPEG cannot be read back.")
    }
    try require(encoded.width == Int(size.width) && encoded.height == Int(size.height),
                "\(image.id): encoded JPEG has incorrect gallery dimensions.")
    try require(encoded.colorSpace?.name as String? == CGColorSpace.sRGB as String,
                "\(image.id): encoded JPEG must retain the sRGB color space.")
    try require(encoded.alphaInfo == .none || encoded.alphaInfo == .noneSkipFirst || encoded.alphaInfo == .noneSkipLast,
                "\(image.id): output JPEG must be opaque.")
    return data as Data
}

struct SourceProof: Encodable {
    let id: String
    let path: String
    let platform: Platform
    let sha256: String
    let pixelWidth: Int
    let pixelHeight: Int
    let encodedPixelWidth: Int
    let encodedPixelHeight: Int
    let sourceOrientation: Int
    let standardOrientationApplied: Bool
    let nativeCapture: [String: JSONValue]
}
struct OutputProof: Encodable {
    let id: String
    let path: String
    let platform: Platform
    let revision: String
    let sourceBuildRef: String
    let headline: String
    let featureID: String
    let evidence: ClaimEvidence
    let background: Palette
    let sha256: String
    let byteCount: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let jpegQuality: Double
    let colorSpace: String
    let transforms: [LayerTransform]
}
struct Receipt: Encodable {
    let schemaVersion: Int
    let manifestPath: String
    let manifestSHA256: String
    let revision: String
    let sourceBuildRef: String
    let generatedAtUTC: String
    let compositorPath: String
    let compositorSHA256: String
    let coordinates: String
    let exportStatus: String
    let includedPlatforms: [Platform]
    let pendingPlatforms: [Platform]
    let sources: [SourceProof]
    let outputs: [OutputProof]
}

func escapeHTML(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

// Local, read-only review packet. The full-size output opens from each thumbnail.
func relativePath(_ target: URL, from directory: URL) -> String {
    let targetParts = target.standardizedFileURL.pathComponents
    let baseParts = directory.standardizedFileURL.pathComponents
    var common = 0
    while common < min(targetParts.count, baseParts.count) && targetParts[common] == baseParts[common] { common += 1 }
    return (Array(repeating: "..", count: baseParts.count - common) + targetParts.dropFirst(common)).joined(separator: "/")
}

func writeReviewPacket(_ outputs: [OutputProof], manifest: Manifest, captures: [String: LoadedCapture], directory: URL, manifestBase: URL) throws {
    let review = directory.appendingPathComponent("review")
    try FileManager.default.createDirectory(at: review, withIntermediateDirectories: true)
    var sections = ""
    for platform in Platform.allCases {
        let images = outputs.filter { $0.platform == platform }
        if images.isEmpty {
            sections += "<section><h2>\(platform.rawValue) — pending</h2><p>Genuine native captures are pending. No marketing images have been exported for this platform.</p></section>"
            continue
        }
        let cards = images.map { output in
            let relative = "\(platform.rawValue)/\(output.id).jpg"
            let captureIDs = output.transforms.map { $0.captureID }.joined(separator: ", ")
            let sources = output.transforms.map { transform in
                let capture = captures[transform.captureID]!
                let originalRevision = capture.metadata.nativeCapture["revision"]?.string ?? "unknown"
                let originalBuild = capture.metadata.nativeCapture["sourceBuildRef"]?.string ?? "unknown"
                let compatibility = capture.metadata.nativeCapture["sourceCompatibilityProofPath"]?.string.map {
                    "<br><a href=\"\(escapeHTML(relativePath(resolve($0, beside: manifestBase), from: directory)))\">Reviewed source compatibility</a>"
                } ?? ""
                return "<li><a href=\"\(escapeHTML(relativePath(capture.url, from: directory)))\">\(escapeHTML(transform.role)): \(escapeHTML(transform.captureID))</a><br><code>\(capture.metadata.sha256)</code><br>Actual capture revision <code>\(escapeHTML(originalRevision))</code><br>Actual capture build <code>\(escapeHTML(originalBuild))</code>\(compatibility)</li>"
            }.joined()
            return """
            <article><a href="\(escapeHTML(relative))"><img src="\(escapeHTML(relative))" alt="\(escapeHTML(output.headline))"></a>
            <h3>\(escapeHTML(output.id))</h3><p>\(escapeHTML(output.headline))</p>
            <small>\(output.pixelWidth) × \(output.pixelHeight), \(output.byteCount) bytes, sRGB<br>\(escapeHTML(output.background.rawValue))<br>\(escapeHTML(captureIDs))<br>SHA-256 <code>\(output.sha256)</code></small>
            <p>Verified \(escapeHTML(output.featureID)): \(escapeHTML(output.evidence.summary))<br><a href="\(escapeHTML(relativePath(resolve(output.evidence.proofPath, beside: manifestBase), from: directory)))\">Headline evidence</a></p>
            <details><summary>Original native captures</summary><ul>\(sources)</ul></details></article>
            """
        }.joined(separator: "\n")
        sections += "<section><h2>\(platform.rawValue)</h2><p><a href=\"review/\(platform.rawValue)-contact-sheet.png\">Open contact sheet</a></p><div class=\"gallery \("wide")\">\(cards)</div></section>"
        let columns = 5
        let cellWidth: CGFloat = 384
        let imageHeight = cellWidth * platform.size.height / platform.size.width
        let labelHeight: CGFloat = 52, cellHeight = imageHeight + labelHeight
        let size = CGSize(width: cellWidth * CGFloat(columns), height: cellHeight * 2)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(color(7/255, 24/255, 48/255).cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        for (index, output) in images.enumerated() {
            let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: output.path) as CFURL, nil)!
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
            let column = index % columns, row = index / columns
            let x = CGFloat(column) * cellWidth
            let y = size.height - CGFloat(row + 1) * cellHeight
            let previewWidth = cellWidth - 10
            let previewHeight = previewWidth * CGFloat(image.height) / CGFloat(image.width)
            context.draw(image, in: CGRect(x: x + 5, y: y + labelHeight, width: previewWidth, height: previewHeight))
            let label = NSAttributedString(string: output.id, attributes: [
                .font: NSFont.systemFont(ofSize: 18, weight: .medium), .foregroundColor: NSColor.white
            ])
            let line = CTLineCreateWithAttributedString(label)
            let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
            context.textPosition = CGPoint(x: x + (cellWidth - lineWidth) / 2, y: y + 22)
            CTLineDraw(line, context)
        }
        let destination = CGImageDestinationCreateWithURL(review.appendingPathComponent(platform.rawValue + "-contact-sheet.png") as CFURL,
                                                         "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        try require(CGImageDestinationFinalize(destination), "Could not create \(platform.rawValue) review contact sheet.")
    }
    let html = """
    <!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Pocket Stunt Lab marketing review</title><style>
    body{margin:0;padding:40px;background:#071830;color:#fff;font:16px -apple-system,BlinkMacSystemFont,sans-serif}main{max-width:1800px;margin:auto}
    h1{font-size:36px;margin:0 0 12px}h2{font-size:28px;margin:48px 0 12px}h3{font-size:16px;margin:12px 0 8px}p{line-height:1.5}a{color:#a5cef1}
    .gallery{display:grid;gap:24px;align-items:start}.wide{grid-template-columns:repeat(auto-fill,minmax(440px,1fr))}
    article{min-width:0}img{display:block;width:100%;height:auto;border-radius:8px}small{color:#afc4dc;line-height:1.6;display:block}code{overflow-wrap:anywhere}details{margin-top:12px;font-size:14px}li{margin-bottom:12px}
    </style><main><h1>Pocket Stunt Lab marketing review</h1>
    <p>\(outputs.count) composed JPEGs across \(manifest.galleries.count) complete ten-image galleries. Every app image comes from the capture platform shown in its gallery. Click any image for its full size.</p>
    <p>Target release revision <code>\(escapeHTML(manifest.revision))</code><br>Target build reference <code>\(escapeHTML(manifest.sourceBuildRef))</code><br>Actual capture revisions are recorded separately below each image.<br>
    <a href="marketing-provenance.json">Source hashes, native capture details and layout transforms</a></p>
    \(sections)</main></html>
    """
    try Data(html.utf8).write(to: directory.appendingPathComponent("review-index.html"), options: .atomic)
}

func makeImages(manifestURL: URL, validateOnly: Bool) throws {
    let manifestData = try Data(contentsOf: manifestURL)
    let manifest = try JSONDecoder().decode(Manifest.self, from: manifestData)
    let base = manifestURL.deletingLastPathComponent()
    let captures = try validate(manifest, beside: base)
    let directory = resolve(manifest.outputDirectory, beside: base)
    let receiptURL = directory.appendingPathComponent("marketing-provenance.json")
    for gallery in manifest.galleries {
        for image in gallery.images {
            let path = directory.appendingPathComponent(gallery.platform.rawValue).appendingPathComponent(image.id + ".jpg")
            try require(!FileManager.default.fileExists(atPath: path.path), "Refusing to overwrite \(path.path). Use a new outputDirectory.")
        }
    }
    try require(!FileManager.default.fileExists(atPath: receiptURL.path), "Provenance already exists. Use a new outputDirectory.")
    if validateOnly {
        print("Validated \(captures.count) native captures and \(manifest.galleries.reduce(0) { $0 + $1.images.count }) images; no outputs written.")
        return
    }
    var outputs: [OutputProof] = []
    for gallery in manifest.galleries {
        let galleryDirectory = directory.appendingPathComponent(gallery.platform.rawValue)
        try FileManager.default.createDirectory(at: galleryDirectory, withIntermediateDirectories: true)
        for (index, image) in gallery.images.enumerated() {
            let proof = try autoreleasepool { () throws -> OutputProof in
                let palette = Palette.allCases[index % Palette.allCases.count]
                let transforms = layers(for: image, platform: gallery.platform, index: index, captures: captures)
                let data = try jpeg(image, platform: gallery.platform, palette: palette, transforms: transforms, captures: captures)
                let path = galleryDirectory.appendingPathComponent(image.id + ".jpg")
                try data.write(to: path, options: .atomic)
                return OutputProof(id: image.id, path: path.path, platform: gallery.platform, revision: manifest.revision,
                                   sourceBuildRef: manifest.sourceBuildRef, headline: image.headline, featureID: image.featureID, evidence: image.evidence, background: palette,
                                   sha256: digest(data), byteCount: data.count, pixelWidth: Int(gallery.platform.size.width),
                                   pixelHeight: Int(gallery.platform.size.height), jpegQuality: 0.95, colorSpace: "sRGB",
                                   transforms: transforms)
            }
            outputs.append(proof)
            print("Composed \(gallery.platform.rawValue)/\(image.id).jpg")
        }
    }
    for capture in captures.values {
        let current = try Data(contentsOf: capture.url)
        try require(digest(current) == capture.metadata.sha256.lowercased(),
                    "\(capture.metadata.id): source changed during composition; provenance was not finalized.")
    }
    let sources = captures.values.sorted { $0.metadata.id < $1.metadata.id }.map {
        SourceProof(id: $0.metadata.id, path: $0.url.path, platform: $0.metadata.platform, sha256: $0.metadata.sha256,
                    pixelWidth: $0.image.width, pixelHeight: $0.image.height,
                    encodedPixelWidth: $0.encodedPixelWidth, encodedPixelHeight: $0.encodedPixelHeight,
                    sourceOrientation: $0.sourceOrientation, standardOrientationApplied: $0.sourceOrientation != 1,
                    nativeCapture: $0.metadata.nativeCapture)
    }
    let receipt = Receipt(schemaVersion: 1, manifestPath: manifestURL.path, manifestSHA256: digest(manifestData),
                          revision: manifest.revision, sourceBuildRef: manifest.sourceBuildRef,
                          generatedAtUTC: ISO8601DateFormatter().string(from: Date()),
                          compositorPath: URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.path,
                          compositorSHA256: digest(try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[0]))),
                          coordinates: "Pixels; origin bottom-left; rotations recorded clockwise (CSS/screen convention). Layers are back-to-front.",
                          exportStatus: (manifest.pendingPlatforms ?? []).isEmpty ? "complete-platform-export" : "partial-platform-export",
                          includedPlatforms: manifest.galleries.map(\.platform),
                          pendingPlatforms: manifest.pendingPlatforms ?? [],
                          sources: sources, outputs: outputs)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(receipt).write(to: receiptURL, options: .atomic)
    try writeReviewPacket(outputs, manifest: manifest, captures: captures, directory: directory, manifestBase: base)
    print("Recorded source hashes, preserved capture provenance and transforms in \(receiptURL.path).")
}

// Solid fixtures exercise geometry/encoding only; never accepted as native captures by normal execution.
func selfTest() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("hwvh-marketing-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let revision = String(repeating: "f", count: 40)
    let testProof = Data("TEST ONLY: fixture geometry proof".utf8)
    let testProofURL = directory.appendingPathComponent("test-only-proof.txt")
    try testProof.write(to: testProofURL)
    let testEvidence = ClaimEvidence(status: "test-only-geometry", summary: "TEST ONLY: validates fixture geometry, no app claims.",
                                     sourceBuildRef: "TEST-ONLY", proofPath: testProofURL.path, proofSHA256: digest(testProof))
    var captures: [Capture] = []
    for platform in Platform.allCases {
        for (role, fill) in [("hero", color(1, 0, 0)), ("left", color(0, 1, 0)), ("right", color(0, 0, 1))] {
            let size = CGSize(width: (platform.size.width / 10).rounded(), height: (platform.size.height / 10).rounded())
            let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(fill.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            let data = NSMutableData()
            let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            try require(CGImageDestinationFinalize(destination), "Fixture PNG encoding failed.")
            let id = "\(platform.rawValue)-\(role)"
            let path = directory.appendingPathComponent(id + ".png")
            try (data as Data).write(to: path)
            captures.append(Capture(id: id, path: path.path, platform: platform, sha256: digest(data as Data),
                                    nativeCapture: ["kind": .string("test-only-solid-fixture"), "platform": .string(platform.rawValue),
                                                    "revision": .string(revision), "sourceBuildRef": .string("TEST-ONLY"),
                                                    "capturedAtUTC": .string("2026-10-03T00:00:00Z"),
                                                    "device": .string("TEST ONLY: solid color, no app UI"),
                                                    "captureMethod": .string("CGContext solid fixture"),
                                                    "extraPreservedField": .array([.bool(true), .integer(9)])]))
        }
    }
    let galleries = Platform.allCases.map { platform in
        Gallery(platform: platform, images: (0..<10).map {
            MarketingImage(id: String(format: "%02d-test-only", $0 + 1), headline: "TEST ONLY: geometry", featureID: "test-only-geometry", evidence: testEvidence,
                           hero: "\(platform.rawValue)-hero", left: "\(platform.rawValue)-left", right: "\(platform.rawValue)-right")
        })
    }
    let manifest = Manifest(schemaVersion: 1, revision: revision, sourceBuildRef: "TEST-ONLY",
                            outputDirectory: directory.appendingPathComponent("test-only-output").path,
                            captures: captures, galleries: galleries)
    let loaded = try validate(manifest, beside: directory, testOnly: true)
    let roundTrip = try JSONDecoder().decode(Manifest.self, from: JSONEncoder().encode(manifest))
    try require(roundTrip.captures.map(\.nativeCapture) == manifest.captures.map(\.nativeCapture),
                "Unknown native provenance fields must survive encoding.")
    func rejected(_ change: (inout Manifest) -> Void, _ label: String, allowFixtures: Bool = true) throws {
        var invalid = manifest
        change(&invalid)
        var didReject = false
        do { _ = try validate(invalid, beside: directory, testOnly: allowFixtures) } catch { didReject = true }
        try require(didReject, "Validator did not reject \(label).")
    }
    try rejected({ $0.outputDirectory = directory.appendingPathComponent("app-store-audit/test").path }, "test-only provenance in production", allowFixtures: false)
    try rejected({ $0.revision = "" }, "missing revision")
    try rejected({ $0.galleries[0].images[0].evidence.status = "pending-native-verification" }, "unverified headline")
    try rejected({ $0.galleries[0].images[0].evidence.proofSHA256 = String(repeating: "0", count: 64) }, "changed headline proof")
    try rejected({ $0.galleries[0].images[0].evidence.sourceBuildRef = "ANOTHER BUILD" }, "headline proof build mismatch")
    try rejected({ $0.captures[0].nativeCapture = [:] }, "missing native provenance")
    try rejected({ $0.captures[0].nativeCapture["revision"] = .string(String(repeating: "e", count: 40)) }, "older revision without scoped compatibility")
    let compatibilityURL = directory.appendingPathComponent("test-only-source-compatibility.json")
    let compatibleRecord = CompatibleCapture(id: captures[0].id, platform: captures[0].platform, sha256: captures[0].sha256,
                                             sourceRevision: String(repeating: "e", count: 40), sourceBuildRef: "TEST-ONLY-PRIOR",
                                             workingTreeInputsSHA256: digest(testProof), reviewedScope: "TEST ONLY: unchanged fixture geometry")
    let compatibility = SourceCompatibilityProof(schemaVersion: 1, status: "verified-native-source-compatibility",
                                                 targetRevision: revision, targetSourceBuildRef: "TEST-ONLY",
                                                 targetNativeInputsPath: testProofURL.path, targetNativeInputsSHA256: digest(testProof),
                                                 captures: [compatibleRecord])
    let compatibilityBytes = try JSONEncoder().encode(compatibility)
    try compatibilityBytes.write(to: compatibilityURL)
    var retained = manifest
    retained.captures[0].nativeCapture["revision"] = .string(compatibleRecord.sourceRevision)
    retained.captures[0].nativeCapture["sourceBuildRef"] = .string(compatibleRecord.sourceBuildRef)
    retained.captures[0].nativeCapture["workingTreeInputsPath"] = .string(testProofURL.path)
    retained.captures[0].nativeCapture["workingTreeInputsSHA256"] = .string(digest(testProof))
    retained.captures[0].nativeCapture["sourceCompatibilityProofPath"] = .string(compatibilityURL.path)
    retained.captures[0].nativeCapture["sourceCompatibilityProofSHA256"] = .string(digest(compatibilityBytes))
    _ = try validate(retained, beside: directory, testOnly: true)
    for field in ["sourceCompatibilityProofPath", "sourceCompatibilityProofSHA256", "revision", "sourceBuildRef", "workingTreeInputsSHA256"] {
        var invalid = retained
        invalid.captures[0].nativeCapture[field] = .string("changed")
        var rejectedRetained = false
        do { _ = try validate(invalid, beside: directory, testOnly: true) } catch { rejectedRetained = true }
        try require(rejectedRetained, "Validator did not reject changed compatibility \(field).")
    }
    try rejected({ $0.captures[0].path = "missing.png" }, "missing source")
    try rejected({ $0.captures[0].path = "wrong-format.jpg" }, "unknown source format")
    try rejected({ $0.captures[0].sha256 = String(repeating: "0", count: 64) }, "changed source hash")
    for (pathField, hashField) in [("testHarnessInputsPath", "testHarnessInputsSHA256"),
                                  ("nativeBuildRecordPath", "nativeBuildRecordSHA256"),
                                  ("testResultSummaryPath", "testResultSummarySHA256"),
                                  ("testResultDetailsPath", "testResultDetailsSHA256")] {
        var withProof = manifest
        withProof.captures[0].nativeCapture[pathField] = .string(testProofURL.path)
        withProof.captures[0].nativeCapture[hashField] = .string(digest(testProof))
        _ = try validate(withProof, beside: directory, testOnly: true)
        try rejected({ $0.captures[0].nativeCapture[pathField] = .string(testProofURL.path) },
                     "unpaired \(pathField)")
        try rejected({
            $0.captures[0].nativeCapture[pathField] = .string(testProofURL.path)
            $0.captures[0].nativeCapture[hashField] = .string(String(repeating: "0", count: 64))
        }, "changed \(pathField)")
    }
    let rotatedData = NSMutableData()
    let rotatedDestination = CGImageDestinationCreateWithData(rotatedData, "public.png" as CFString, 1, nil)!
    let padIndex = captures.firstIndex { $0.platform == .pad }!
    let fixtureImage = loaded[captures[padIndex].id]!.image
    CGImageDestinationAddImage(rotatedDestination, fixtureImage, [kCGImagePropertyOrientation: 8] as CFDictionary)
    try require(CGImageDestinationFinalize(rotatedDestination), "Rotated fixture PNG encoding failed.")
    let rotatedSource = CGImageSourceCreateWithData(rotatedData, nil)!
    let rotatedProperties = CGImageSourceCopyPropertiesAtIndex(rotatedSource, 0, nil) as? [String: Any]
    try require((rotatedProperties?[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue == 8,
                "Rotated fixture must retain orientation metadata.")
    let rotatedPath = directory.appendingPathComponent("test-only-orientation-8.png")
    try (rotatedData as Data).write(to: rotatedPath)
    try rejected({
        $0.captures[padIndex].path = rotatedPath.path
        $0.captures[padIndex].sha256 = digest(rotatedData as Data)
    }, "orientation normalization yielding the wrong platform aspect")
    let portraitContext = CGContext(data: nil, width: fixtureImage.height, height: fixtureImage.width,
                                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    portraitContext.setFillColor(color(1, 0, 0).cgColor)
    portraitContext.fill(CGRect(x: 0, y: 0, width: fixtureImage.height, height: fixtureImage.width))
    let validOrientedData = NSMutableData()
    let validOrientedDestination = CGImageDestinationCreateWithData(validOrientedData, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(validOrientedDestination, portraitContext.makeImage()!, [kCGImagePropertyOrientation: 8] as CFDictionary)
    try require(CGImageDestinationFinalize(validOrientedDestination), "Valid oriented fixture PNG encoding failed.")
    let validOrientedPath = directory.appendingPathComponent("test-only-valid-pad-orientation-8.png")
    try (validOrientedData as Data).write(to: validOrientedPath)
    var validOrientedManifest = manifest
    validOrientedManifest.captures[padIndex].path = validOrientedPath.path
    validOrientedManifest.captures[padIndex].sha256 = digest(validOrientedData as Data)
    let normalized = try validate(validOrientedManifest, beside: directory, testOnly: true)[captures[padIndex].id]!
    try require(normalized.sourceOrientation == 8 && normalized.image.width == fixtureImage.width
                && normalized.image.height == fixtureImage.height, "Standard source orientation must produce full landscape pixels.")
    let unchangedOrientedData = try Data(contentsOf: validOrientedPath)
    try require(digest(unchangedOrientedData) == digest(validOrientedData as Data),
                "Source orientation normalization must preserve original file bytes.")
    try rejected({ $0.captures[1].nativeCapture["device"] = .string("DIFFERENT TEST DEVICE") }, "cross-device fan")
    try rejected({ $0.galleries[0].images[0].hero = "apple-tv-hero" }, "cross-platform layer")
    try rejected({ $0.galleries[0].images.removeLast() }, "incomplete gallery")
    try rejected({ $0.galleries.removeLast(); $0.captures.removeAll { $0.platform == .tv } }, "unreported pending platform")
    var partial = manifest
    partial.galleries.removeAll { $0.platform == .tv }
    partial.captures.removeAll { $0.platform == .tv }
    partial.pendingPlatforms = [.tv]
    _ = try validate(partial, beside: directory, testOnly: true)
    for gallery in galleries {
        let image = gallery.images[0]
        let transforms = layers(for: image, platform: gallery.platform, index: 0, captures: loaded)
        try require(transforms.last?.role == "hero" && transforms.last?.rotationDegreesClockwise == 0, "Hero must be upright and in front.")
        let left = transforms[0], right = transforms[1]
        let leftTopX = left.centerX + left.height / 2 * sin(left.rotationDegreesClockwise * .pi / 180)
        let rightTopX = right.centerX + right.height / 2 * sin(right.rotationDegreesClockwise * .pi / 180)
        try require(leftTopX < left.centerX && rightTopX > right.centerX, "Supporting captures must fan outward.")
        let data = try jpeg(image, platform: gallery.platform, palette: .navyTrackLoops, transforms: transforms, captures: loaded)
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let result = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        try require(result.width == Int(gallery.platform.size.width) && result.height == Int(gallery.platform.size.height), "Incorrect Apple output dimensions.")
        try require(result.colorSpace?.name as String? == CGColorSpace.sRGB as String, "JPEG must retain sRGB.")
        func pixel(_ fractionX: CGFloat) -> [UInt8] {
            let crop = result.cropping(to: CGRect(x: (CGFloat(result.width) * fractionX).rounded(),
                                                  y: (CGFloat(result.height) * 0.58).rounded(), width: 1, height: 1))!
            var bytes = [UInt8](repeating: 0, count: 4)
            bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return bytes
        }
        let hero = pixel(0.50), leftPixel = pixel(0.07), rightPixel = pixel(0.93)
        try require(hero[0] > 220 && hero[1] < 30 && hero[2] < 30, "Hero must cover both fans.")
        try require(leftPixel[1] > 220 && leftPixel[0] < 30, "Left fixture not visible outside hero.")
        try require(rightPixel[2] > 220 && rightPixel[0] < 30, "Right fixture not visible outside hero.")
        print("PASS TEST ONLY \(gallery.platform.rawValue): dimensions, sRGB, hero layering and outward fan geometry.")
    }
    for capture in captures {
        let data = try Data(contentsOf: URL(fileURLWithPath: capture.path))
        try require(digest(data) == capture.sha256, "A source fixture was altered.")
    }
    print("PASS validator rejection checks; fixture bytes unchanged. Temporary test images removed.")
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments == ["--self-test"] { try selfTest() }
    else if arguments.count == 2 && arguments[0] == "--validate" {
        try makeImages(manifestURL: URL(fileURLWithPath: arguments[1]).standardizedFileURL, validateOnly: true)
    } else if arguments.count == 1 && !arguments[0].hasPrefix("--") {
        try makeImages(manifestURL: URL(fileURLWithPath: arguments[0]).standardizedFileURL, validateOnly: false)
    } else {
        throw MarketingError(message: "Usage: swift tools/marketing-compose.swift [--validate] MANIFEST.json | --self-test")
    }
} catch {
    FileHandle.standardError.write(Data("Marketing composition stopped: \(error.localizedDescription)\n".utf8))
    exit(1)
}
