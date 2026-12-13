import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct BotGridTests {
    @Test func oneThroughFourRacersKeepDistinctBodiesAndCharactersOnRematch() throws {
        let player = PlayerInfo(id: UUID(), name: "Human", deviceRole: .iPad)
        for difficulty in [AIDifficulty.easy, .medium, .hard] {
            let leader = AIRoster.bot(for: difficulty)
            for count in 0...3 {
                let config = MatchConfig(mode: .onePlayer, aiDifficulty: difficulty, opponentCount: count)
                // A player's car and driver can come from different rivals. Use new
                // save IDs and different paint to exercise mesh-based matching.
                for car in AIRoster.bots {
                    for profile in AIRoster.bots {
                        var mine = CarDesign.presets[0]
                        mine.modelOverride = car.modelName
                        mine.driver = profile.driver
                        mine.driver?.id = UUID()
                        mine.driver?.hair = .bald
                        func start() -> [(UUID, CarDesign)] {
                            RaceCoordinator.raceEntries(players: [player], designs: [(player.id, mine)],
                                                        config: config).entries
                        }
                        let grid = start()
                        let bots = grid.dropFirst().map(\.1)
                        #expect(grid.count == count + 1)
                        #expect(grid.first?.1 == mine)
                        #expect(grid.dropFirst().map(\.0) == Array(AIRoster.playerIDs.prefix(count)))
                        #expect(Set(grid.map { $0.1.modelName }).count == grid.count)
                        #expect(Set(grid.compactMap { $0.1.driver?.rosterName }).count == grid.count)
                        #expect(Set(bots.map(\.chassis)).count == count)
                        #expect(Set(bots.compactMap { $0.driver?.id }).count == count)
                        #expect(Set(bots.compactMap(AIRoster.voiceKey)).count == count)
                        if count > 0 { #expect(bots.first?.id == leader.id) }
                        #expect(grid.map(\.1) == start().map(\.1))
                        for bot in bots {
                            let stock = try #require(AIRoster.bots.first { $0.id == bot.id })
                            #expect(bot.chassis == stock.chassis && bot.tires == stock.tires)
                            #expect(bot.name == stock.name && bot.driver?.name == stock.name)
                        }
                    }
                }
            }
        }
    }

    @Test func legacyDefaultsAndControllerlessEntriesAreReserved() {
        let kid = PlayerInfo(id: UUID(), name: "Kid", deviceRole: .iPad)
        var legacy = CarDesign.presets[0]
        legacy.driver = nil
        legacy.modelOverride = nil
        legacy.chassis = .superlightDrift
        var guest = CarDesign.presets[1]
        guest.modelOverride = "race"
        guest.driver = AIRoster.bots[1].driver
        let grid = RaceCoordinator.raceEntries(players: [kid], designs: [(nil, legacy), (nil, guest)],
            config: MatchConfig(mode: .onePlayer, aiDifficulty: .medium, opponentCount: 3)).entries
        #expect(grid.prefix(2).map(\.1) == [legacy, guest])
        #expect(grid.count == 4)
        #expect(Set(grid.map { $0.1.modelName }).count == 4)
        #expect(Set(grid.map { ($0.1.driver ?? DriverProfile.presets[0]).rosterName }).count == 4)
    }

    @Test func raceFactoryBuildsDifferentSilhouettesWithVisibleSeatedDrivers() async throws {
        let lineup = AIRoster.lineup(for: .easy, count: 3, avoiding: [])
        var silhouettes = Set<SIMD3<Int>>()
        var rigs = Set<String>()
        for (slot, bot) in lineup.enumerated() {
            let profile = try #require(bot.driver)
            rigs.insert(profile.modelName(pose: .drive))
            let entity = try await CarFactory.makeCar(design: bot, playerID: AIRoster.playerIDs[slot],
                                                      lane: [.zero, [0, 0, 1]], lives: 5)
            #expect(entity.components[CarComponent.self]?.design == bot)
            try #require(entity.children.count == 2)
            let shell = entity.children[0].visualBounds(relativeTo: entity)
            let driver = entity.children[1].visualBounds(relativeTo: entity)
            #expect(driver.max.y > shell.max.y + 0.01)
            let mm = shell.extents * 1000
            silhouettes.insert([Int(mm.x.rounded()), Int(mm.y.rounded()), Int(mm.z.rounded())])
        }
        #expect(silhouettes.count == 3)
        #expect(rigs.count == 3)
    }
}
