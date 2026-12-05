import Foundation
import XCTest
@testable import HunterCore

final class HaesolDebutTests: XCTestCase {
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64 = 881
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    func testFirstVisitPageResumesAndPreviousInstallationKeepsItsOwnRoute() throws {
        var archive = HaesolArchive()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var disk = HaesolRepository(directory: directory)
        XCTAssertEqual(try disk.load().pendingProloguePage, 0)
        for page in HaesolPrologue.pages.indices {
            try disk.store(archive)
            XCTAssertEqual(try disk.load().pendingProloguePage, page)
            XCTAssertTrue(archive.advancePrologue())
        }
        XCTAssertNil(archive.prologuePage)
        XCTAssertFalse(archive.advancePrologue())
        try disk.store(archive)
        XCTAssertNil(try disk.load().pendingProloguePage)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(archive)) as? [String: Any])
        old.removeValue(forKey: "prologuePage")
        let restored = try JSONDecoder().decode(HaesolArchive.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(restored.pendingProloguePage)
        archive.prologuePage = 1
        archive.briefingStage = 1
        XCTAssertNil(archive.pendingProloguePage)
        var random = Seeded()
        XCTAssertTrue(archive.beginBattle(using: &random))
        XCTAssertNil(archive.pendingProloguePage)
        XCTAssertTrue(archive.settleBattle(won: false))
        XCTAssertNil(archive.pendingProloguePage)
        XCTAssertEqual(archive.receipt?.defeated, false)
    }

    func testRandomStartUsesEveryOwnedTechniqueAndRestoresInFlightChoices() throws {
        var random = Seeded()
        var academy = HaesolArchive()
        for stage in HaesolCampaign.stages {
            if stage.isSpecial {
                let prev = HaesolCampaign.stages[stage.id - 2]
                while !academy.profile.canEnter(stage, difficulty: 0) {
                    _ = try XCTUnwrap(academy.profile.settle(runID: UUID(), stage: prev, difficulty: 0,
                                                             victory: true, elapsed: prev.duration))
                }
            }
            if [1, 7, 13, 25, 36].contains(stage.id) {
                let owned = Set(academy.profile.skills)
                var starters = Set<String>()
                for _ in 0..<128 {
                    var run = academy
                    run.briefingStage = stage.id
                    run.loadout = ["draw"]
                    run.startingSkill = "draw"
                    XCTAssertTrue(run.beginBattle(using: &random))
                    let battle = try XCTUnwrap(run.battle)
                    let state = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(battle)) as? [String: Any])
                    XCTAssertEqual(Set(try XCTUnwrap(state["pool"] as? [String])), owned)
                    XCTAssertEqual(battle.skills.count, 1)
                    XCTAssertEqual(battle.hasFlame, stage.id > 6)
                    let first = try XCTUnwrap(battle.skills.keys.first)
                    starters.insert(first)
                    XCTAssertFalse(run.beginBattle(using: &random))
                    let restored = try JSONDecoder().decode(HaesolArchive.self, from: JSONEncoder().encode(run))
                    XCTAssertEqual(restored.battle?.skills, battle.skills)
                    XCTAssertEqual(restored.battle?.cards, battle.cards)
                    XCTAssertEqual(restored.runID, run.runID)
                }
                XCTAssertEqual(starters, owned)
            }
            _ = try XCTUnwrap(academy.profile.settle(runID: UUID(), stage: stage, difficulty: 0,
                                                     victory: true, elapsed: stage.duration))
            for option in academy.profile.trainingOptions where HaesolBattle.skillIDs.contains(option.id) {
                _ = academy.profile.train(option.id)
            }
        }
    }

    func testAgeAndResultChooseVictoryRetreatOrDefeatIllustration() {
        let all = HaesolCampaign.stages
        let art = Set(all.flatMap { [$0.returnIllustration(won: true), $0.returnIllustration(won: false)] })
        XCTAssertEqual(art, Set([22, 25, 28].flatMap { ["HSReturn\($0)Win", "HSReturn\($0)Loss"] }))
        for stage in all {
            XCTAssertEqual(stage.returnIllustration(won: false), "HSReturn\(stage.age)Loss")
            XCTAssertEqual(stage.returnIllustration(won: false, defeated: false), "HSReturn\(stage.age)Loss")
            XCTAssertEqual(stage.returnIllustration(won: false, defeated: true), "HSReturn\(stage.age)Defeat")
            XCTAssertEqual(stage.returnIllustration(won: true, defeated: false), "HSReturn\(stage.age)Win")
        }
        XCTAssertEqual(Set(HaesolBattle.skillIDs.filter { HaesolCampaign.skillUnlockHint($0) == nil }),
                       Set(HaesolProfile().skills))
    }

    func testLegacyBattleResumesItsPendingCardsAndOriginalStarter() throws {
        var archive = HaesolArchive()
        archive.runID = UUID()
        let original = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["orbit", "knife"],
                                    startingSkill: "knife", training: 0, seed: 173)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        // 예전 버전에서 20레벨에 경험치를 채우고 카드를 기다리던 판.
        payload.removeValue(forKey: "crowdExperienceCurve")
        payload["battleLevel"] = 20
        payload["xp"] = 22
        var run = try JSONDecoder().decode(HaesolBattle.self, from: JSONSerialization.data(withJSONObject: payload))
        _ = run.advance(seconds: 0.1, moveX: 0, moveY: 0)
        XCTAssertFalse(run.cards.isEmpty)
        XCTAssertEqual(run.nextXP, 22)
        XCTAssertGreaterThan(HaesolBattle.experienceCost(at: 20), run.nextXP)
        archive.battle = run
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(archive)) as? [String: Any])
        old.removeValue(forKey: "prologuePage")
        var resumed = try JSONDecoder().decode(HaesolArchive.self, from: JSONSerialization.data(withJSONObject: old))
        var rng = Seeded()
        XCTAssertFalse(resumed.beginBattle(using: &rng))
        XCTAssertEqual(resumed.battle?.skills, ["knife": 1])
        XCTAssertEqual(resumed.battle?.cards, run.cards)
        let skillOffers = run.cards.map(\.id).filter(HaesolBattle.skillIDs.contains)
        XCTAssertTrue(Set(skillOffers).isSubset(of: ["orbit", "knife"]))
        let next = try XCTUnwrap(run.cards.first { $0.id == "knife" })
        resumed.battle?.choose(next.id)
        XCTAssertEqual(resumed.battle?.battleLevel, 21)
        XCTAssertEqual(resumed.battle?.xp, 0)
        XCTAssertEqual(resumed.battle?.skills, ["knife": 2])
        XCTAssertNil(resumed.pendingProloguePage)
    }
}
