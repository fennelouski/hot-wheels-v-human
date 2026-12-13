//
//  ArenaAudio.swift
//  Hot Wheels v Human
//
//  Race soundtrack: spatial engine loops on the cars (per-chassis sample,
//  playback rate = f(speed)), one-shot stingers on race moments, AI
//  catchphrases, music with countdown/finish ducking. Driven per frame
//  from ArenaView's scene subscription, ReactionFeed-style (stat diffs).
//

import Foundation
import RealityKit

@MainActor
final class ArenaAudio {

    private var lastPhase: RacePhase = .lobby
    private var lastCountdownValue: Int?
    private struct Prev {
        var crashes = 0
        var boostMeter: Float = 0
        var boosting = false
        var finished = false
        var out = false
    }
    private var prev: [UUID: Prev] = [:]
    private var engines: [UUID: AudioPlaybackController] = [:]
    private var engineResources: [String: AudioFileResource] = [:]
    private var tapeSnapped = false
    /// Whose cockpit the camera (and so the listener) is sitting in, if any.
    private var inCar: UUID?
    private var appliedGain: [UUID: Double] = [:]

    /// - Parameter driverCarID: the car the driver camera rides in, or nil in
    ///   chase cam. Its engine mixes down — see `RaceTuning.engineGainInCar`.
    func tick(session: RaceSession, station: RadioStation = .chiptune,
              radioOn: Bool = true, driverCarID: UUID? = nil) {
        guard !HWTestSession.isActive else { return }
        inCar = driverCarID
        let phase = session.phase
        if phase != lastPhase {
            switch phase {
            case .countdown:
                prev.removeAll()   // rematch: stale meters must not misfire boosts
                SoundBank.shared.stopDriverVoices()
                SoundBank.shared.duckMusic(seconds: RaceStartMix.duckDuration)
                lastCountdownValue = nil
            case .racing:
                if let cue = RaceStartMix.launchCue(from: lastPhase) {
                    SoundBank.shared.play(cue)
                    if radioOn { SoundBank.shared.playMusic(station.track) }
                    startEngines(session: session)
                }
                lastCountdownValue = nil
            case .results:
                SoundBank.shared.duckMusic(seconds: 4)
                SoundBank.shared.play("finish_fanfare")
                SoundBank.shared.play("crowd_kids_cheer")
                stopEngines()
                announceResults(session: session)
            default:
                break
            }
            lastPhase = phase
        }

        // Take only the current visible number. A dropped frame must not
        // replay older beeps in a burst, or compress all four at launch.
        if phase == .countdown, let cue = RaceStartMix.countdownCue(
            number: session.countdownValue, previous: lastCountdownValue) {
            SoundBank.shared.play(cue)
            lastCountdownValue = session.countdownValue
        }

        for racer in session.racers {
            var last = prev[racer.id] ?? Prev()
            if racer.crashes > last.crashes {
                SoundBank.shared.play("car_crash_metal")
                if racer.isAI {
                    SoundBank.shared.play("crowd_gasp")
                } else if RaceStartMix.allowsBoostVoice(phase: phase, elapsed: session.raceClock) {
                    SoundBank.shared.playDriverVoice("driver_dizzy")
                }
            }
            if racer.isOut && !last.out {
                SoundBank.shared.play("off_track_alarm")
                engines[racer.id]?.stop()
            }
            if racer.boosting && !last.boosting {
                SoundBank.shared.play("speed_boost_fire")
                if RaceStartMix.allowsBoostVoice(phase: phase, elapsed: session.raceClock) {
                    SoundBank.shared.playDriverVoice(AIRoster.voiceKey(for: racer.design)
                        .map { "voice_\($0)_boost" } ?? "driver_woohoo")
                }
            } else if last.boostMeter < 1 && racer.boostMeter >= 1 && !racer.isAI
                        && RaceStartMix.allowsBoostVoice(phase: phase, elapsed: session.raceClock) {
                SoundBank.shared.play("boost_ready_chime")
            }
            if racer.finishTime != nil && !last.finished {
                engines[racer.id]?.stop()
                if !tapeSnapped {
                    tapeSnapped = true
                    SoundBank.shared.play("finish_tape_snap")
                }
            }

            // Sitting in this one? Pull its engine down out of the way.
            // Re-checked every frame because the camera toggle flips mid-race.
            let gain = engineGain(for: racer.id)
            if let engine = engines[racer.id], appliedGain[racer.id] != gain {
                engine.gain = gain
                appliedGain[racer.id] = gain
            }

            // Engine pitch follows speed (clamped range per Audio/README).
            if let engine = engines[racer.id],
               let chassisTop = RaceTuning.maxSpeed[racer.design.chassis] {
                let unit = Double(min(max(racer.speed / chassisTop, 0), 1))
                let range = RaceTuning.enginePitchRange
                engine.speed = range.lowerBound + (range.upperBound - range.lowerBound) * unit
            }

            last.crashes = racer.crashes
            last.boostMeter = racer.boostMeter
            last.boosting = racer.boosting
            last.finished = racer.finishTime != nil
            last.out = racer.isOut
            prev[racer.id] = last
        }
    }

    /// AI won → its win line + a kind kazoo for the human; AI lost → its
    /// gracious lose line. Humans-only races just keep the fanfare.
    private func announceResults(session: RaceSession) {
        let winner = session.racers
            .filter { $0.finishTime != nil }
            .min { $0.finishTime! < $1.finishTime! }
        guard let ai = session.racers.first(where: { $0.isAI }),
              let key = AIRoster.voiceKey(for: ai.design) else { return }
        if winner?.id == ai.id {
            SoundBank.shared.playDriverVoice("voice_\(key)_win")
            SoundBank.shared.play("nice_try_kazoo")
        } else {
            SoundBank.shared.playDriverVoice("voice_\(key)_lose")
        }
    }

    private func startEngines(session: RaceSession) {
        tapeSnapped = false
        Task { @MainActor in
            for racer in session.racers {
                guard let car = racer.entity, engines[racer.id] == nil,
                      let sample = RaceTuning.engineLoopName[racer.design.chassis] else { continue }
                if engineResources[sample] == nil {
                    engineResources[sample] = try? await AudioFileResource(
                        named: sample + ".wav",
                        configuration: .init(shouldLoop: true))
                }
                guard let resource = engineResources[sample] else { continue }
                car.spatialAudio = SpatialAudioComponent(gain: RaceTuning.engineGain)
                let controller = car.prepareAudio(resource)
                controller.gain = engineGain(for: racer.id)
                appliedGain[racer.id] = controller.gain
                controller.play()
                engines[racer.id] = controller
            }
        }
    }

    private func engineGain(for racer: UUID) -> Double {
        racer == inCar ? RaceTuning.engineGainInCar : RaceTuning.engineGain
    }

    private func stopEngines() {
        for controller in engines.values { controller.stop() }
        engines.removeAll()
        appliedGain.removeAll()
    }
}


/// Shared timing policy for the arena renderer and native regression tests.
enum RaceStartMix {
    static let duckDuration: TimeInterval = 4
    static let boostVoiceDelay: TimeInterval = 1.25

    static func countdownCue(number: Int, previous: Int?) -> String? {
        guard previous != number else { return nil }
        switch number {
        case 3: return "launch_cue_three"
        case 2: return "launch_cue_two"
        case 1: return "launch_cue_one"
        default: return nil
        }
    }

    static func launchCue(from previous: RacePhase) -> String? {
        previous == .paused || previous == .racing ? nil : "launch_cue_go"
    }

    static func allowsBoostVoice(phase: RacePhase, elapsed: TimeInterval) -> Bool {
        phase == .racing && elapsed >= boostVoiceDelay
    }
}
