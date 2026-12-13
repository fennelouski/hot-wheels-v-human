//
//  AIBoostPolicy.swift
//  Hot Wheels v Human
//
//  The Hot Wheels opponent's brain (PRD §6.4). Boost-decision quality is
//  what difficulty LOOKS like:
//    easy   = random timing
//    medium = boosts on straights
//    hard   = boosts out of curves, never before a loop it could get flung off
//
//  What difficulty actually DECIDES is `pace`: the bot rolls once per race
//  for whether it may win (`RaceTuning.aiWinChance`), then rubber-bands its
//  speed to hover just behind — or just ahead of — the kid's car. Races stay
//  close to the last corner and the kid wins the share he asked for.
//
//  Pure functions; RaceSession feeds it piece context each tick.
//

import Foundation

nonisolated enum AIBoostPolicy {

    /// Should the AI fire its (already full) boost right now?
    /// - Parameters:
    ///   - previous: piece the car just left (nil at the start gate)
    ///   - current: piece the car is on
    ///   - upcoming: pieces ahead, nearest first
    ///   - dt: seconds since the last evaluation (scales easy's randomness)
    static func shouldBoost(difficulty: AIDifficulty,
                            previous: PieceType?,
                            current: PieceType?,
                            upcoming: [PieceType],
                            dt: Float,
                            rng: inout some RandomNumberGenerator) -> Bool {
        switch difficulty {
        case .easy:
            return Float.random(in: 0..<1, using: &rng) < RaceTuning.aiEasyBoostChancePerSecond * dt
        case .medium:
            return current == .straight
        case .hard:
            // Never boost into (or on) a loop — the impulse flings light cars.
            let ahead = upcoming.prefix(RaceTuning.aiLoopLookaheadPieces)
            guard current?.isLoop != true, !ahead.contains(where: \.isLoop) else { return false }
            // Optimal: punch it coming out of a corner onto open track.
            let curves: Set<PieceType> = [.curve90L, .curve90R, .curveLarge]
            guard let previous, curves.contains(previous),
                  let current, !curves.contains(current) else { return false }
            return true
        }
    }

    /// Rubber band: the bot's cruise-speed multiplier right now.
    /// - Parameters:
    ///   - gap: the kid's progress minus the bot's, in fractions of the
    ///     lane. Positive = the bot is behind.
    ///   - botMayWin: this race's roll (`RaceTuning.aiWinChance`).
    ///
    /// The bot steers its gap toward `aiTrailMargin` behind the kid, or
    /// `aiLeadMargin` ahead on a race it's allowed to win — so whoever
    /// crosses first is the roll, not the stat table, and it's always
    /// close. Clamped so a losing bot still drives and a winning one can't
    /// run away.
    static func pace(gap: Float, botMayWin: Bool) -> Float {
        let want = botMayWin ? -RaceTuning.aiLeadMargin : RaceTuning.aiTrailMargin
        let pace = 1 + (gap - want) * RaceTuning.aiRubberBandGain
        return min(max(pace, RaceTuning.aiPaceRange.lowerBound),
                   RaceTuning.aiPaceRange.upperBound)
    }
}

/// Pre-built rivals for 1P mode. Use open cars with one explicit driver each.
/// Same physics tables as everyone else — no stat bonuses; what the bot
/// gets instead is the rubber band above (`pace`).
nonisolated enum AIRoster {
    /// Stable identity for the AI racer on the wire and in results.
    static let playerID = UUID(uuidString: "A1000000-0000-0000-0000-000000000001")!

    static let playerIDs = [playerID,
        UUID(uuidString: "A1000000-0000-0000-0000-000000000002")!,
        UUID(uuidString: "A1000000-0000-0000-0000-000000000003")!]

    static let bots: [CarDesign] = [
        CarDesign(id: UUID(uuidString: "B0700000-0000-0000-0000-000000000001")!,
                  name: "Oobi-Bot", chassis: .balancedFormula, tires: .standard,
                  paint: PaintSpec(colorHex: "#22CC88", finish: .metallic),
                  modelOverride: "race",
                  partColors: [CarPaintSlot.wheels: "#14354F"],
                  livery: LiverySpec(pattern: .racingStripes, colorHex: "#FFE984", scale: 1),
                  driver: DriverProfile(id: UUID(uuidString: "D0700000-0000-0000-0000-000000000001")!,
                                        name: "Oobi-Bot",
                                        helmetColorHex: "#FDD551", suitColorHex: "#22CC88",
                                        skinToneHex: "#AB6849", hair: .character,
                                        pantsColorHex: "#173655", glasses: .round,
                                        bodyType: .woman, characterVariant: "b")),
        CarDesign(id: UUID(uuidString: "B0700000-0000-0000-0000-000000000002")!,
                  name: "Zapp", chassis: .superlightDrift, tires: .slickRacing,
                  paint: PaintSpec(colorHex: "#CC22CC", finish: .metallic),
                  modelOverride: "vehicle-speedster",
                  partColors: [CarPaintSlot.wheels: "#281C46"],
                  livery: LiverySpec(pattern: .lightningBolt, colorHex: "#83F5FF", scale: 1),
                  driver: DriverProfile(id: UUID(uuidString: "D0700000-0000-0000-0000-000000000002")!,
                                        name: "Zapp",
                                        helmetColorHex: "#00D4F8", suitColorHex: "#CC22CC",
                                        skinToneHex: "#FFD094", hair: .character,
                                        hairColorHex: "#FFB523", eyeColorHex: "#2F1B51",
                                        pantsColorHex: "#3A164D",
                                        glasses: .sunglasses, bodyType: .man, characterVariant: "d")),
        CarDesign(id: UUID(uuidString: "B0700000-0000-0000-0000-000000000003")!,
                  name: "Crusher", chassis: .heavyMuscle, tires: .grippyOffroad,
                  paint: PaintSpec(colorHex: "#CC4422", finish: .metallic),
                  modelOverride: "vehicle-suv",
                  partColors: [CarPaintSlot.wheels: "#221D2B"],
                  livery: LiverySpec(pattern: .zigzag, colorHex: "#FFC43F", scale: 1),
                  driver: DriverProfile(id: UUID(uuidString: "D0700000-0000-0000-0000-000000000003")!,
                                        name: "Crusher",
                                        helmetColorHex: "#F85C23", suitColorHex: "#CC4422",
                                        skinToneHex: "#DB9063", hair: .character,
                                        pantsColorHex: "#222337", hat: .headphones, hatColorHex: "#FFB321",
                                        bodyType: .man, characterVariant: "b")),
    ]

    static func bot(for difficulty: AIDifficulty) -> CarDesign {
        switch difficulty {
        case .easy: bots[0]
        case .medium: bots[1]
        case .hard: bots[2]
        }
    }

    /// Keep the difficulty leader and wire slots stable. Reserve every opponent's
    /// look before resolving conflicts so a replacement never displaces a teammate.
    /// Compare rendered assets, not IDs: a custom save can reuse any preset mesh.
    static func lineup(for difficulty: AIDifficulty, count: Int, avoiding cars: [CarDesign]) -> [CarDesign] {
        let first = bot(for: difficulty)
        let selected = ([first] + bots.filter { $0.id != first.id }).prefix(max(0, count))
        let takenCars = Set(cars.map(\.modelName))
        let takenDrivers = Set(cars.map { ($0.driver ?? DriverProfile.presets[0]).rosterName })
        var models = takenCars.union(selected.map(\.modelName))
        var drivers = takenDrivers.union(selected.compactMap { $0.driver?.rosterName })

        return selected.map { original in
            var rival = original
            if takenCars.contains(original.modelName) {
                // Four open bodies for a four-seat grid. A duplicate always
                // leaves at least one of these available.
                let spares = bots.map(\.modelName) + ["tractor"]
                if let spare = spares.first(where: { !models.contains($0) }) {
                    rival.modelOverride = spare
                    models.insert(spare)
                }
            }
            if var driver = original.driver, takenDrivers.contains(driver.rosterName) {
                for variant in (driver.bodyType ?? .man).variants {
                    driver.characterVariant = variant
                    if drivers.insert(driver.rosterName).inserted {
                        rival.driver = driver
                        break
                    }
                }
            }
            return rival
        }
    }

    /// Catchphrase file key (`voice_<key>_<moment>.wav`, SFX-SPEC table).
    static func voiceKey(for design: CarDesign) -> String? {
        switch design.id {
        case bots[0].id: "oobi"
        case bots[1].id: "zapp"
        case bots[2].id: "crusher"
        default: nil
        }
    }
}
