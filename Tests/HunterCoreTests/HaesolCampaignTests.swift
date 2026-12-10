import XCTest
@testable import HunterCore

final class HaesolCampaignTests: XCTestCase {
    func testStageRadioUsesDistinctCallsAndRepliesThroughTheCampaign() throws {
        var heard = Set<String>()
        for stage in HaesolCampaign.stages {
            for time in [45.0, 51.0, stage.duration - 110] {
                if stage.id == 36 && time == stage.duration - 110 {
                    XCTAssertNil(stage.fieldRadio(at: time))
                    continue
                }
                let line = try XCTUnwrap(stage.fieldRadio(at: time))
                XCTAssertFalse(line.text.isEmpty)
                XCTAssertTrue(heard.insert(line.text).inserted, "중복 무전 · \(stage.id)번 작전")
                XCTAssertEqual(stage.fieldRadio(at: time + 4.9), line)
                XCTAssertNil(stage.fieldRadio(at: time + 5))
            }
        }
    }

    func testFieldRadioUsesBattleTimeAndOnlyIntroducedCharacters() {
        for stage in HaesolCampaign.stages {
            XCTAssertNil(stage.fieldRadio(at: 0))
            XCTAssertNil(stage.fieldRadio(at: stage.duration))
            XCTAssertEqual(stage.fieldRadio(at: 45)?.speaker, stage.companion ?? "협회")
            XCTAssertEqual(stage.fieldRadio(at: 51)?.speaker, "해솔")
            XCTAssertNil(stage.fieldRadio(at: 60))
        }
        XCTAssertEqual(HaesolCampaign.stages[23].fieldRadio(at: 675)?.speaker, "해솔")
        XCTAssertEqual(HaesolCampaign.stages[35].fieldRadio(at: 675)?.speaker, "마법사")
    }
    private func award(_ stage: HaesolStage, difficulty: Int = 0, profile: inout HaesolProfile) throws -> HaesolReward {
        try XCTUnwrap(profile.settle(runID: UUID(), stage: stage, difficulty: difficulty, victory: true, elapsed: stage.duration))
    }

    func testEveryOperationHasStoryAndCorrectTiming() {
        let stages = HaesolCampaign.stages
        XCTAssertEqual(stages.map(\.id), Array(1...36))
        XCTAssertEqual(Set(stages.map(\.title)).count, 36)
        XCTAssertEqual(Set(stages.map(\.memory)).count, 36)
        XCTAssertEqual(stages.filter(\.isSpecial).count, 6)
        for stage in stages {
            XCTAssertEqual(stage.duration, stage.isSpecial ? 900 : 600)
            XCTAssertEqual(stage.age, stage.id <= 12 ? 22 : stage.id <= 24 ? 25 : 28)
            XCTAssertGreaterThanOrEqual(stage.intro.count, 3)
            XCTAssertGreaterThanOrEqual(stage.outro.count, 3)
            XCTAssertTrue((stage.intro + stage.outro).allSatisfy { !$0.speaker.isEmpty && !$0.text.isEmpty })
        }
        XCTAssertTrue(stages[34].outro.contains { $0.text.contains("1위") })
        XCTAssertTrue(stages[35].outro.contains { $0.speaker == "기록" && $0.text.contains("검붉은 기운") && $0.text.contains("다섯 사람") })
        XCTAssertTrue(stages[35].outro.last?.text.contains("귀환 미확인") == true)
    }

    func testVictoryAndPartialDefeatSettleExactlyOnceAcrossSaveLoad() throws {
        var profile = HaesolProfile()
        let opening = HaesolCampaign.stages[0]
        let id = UUID()
        XCTAssertNil(profile.settle(runID: id, stage: opening, difficulty: 1, victory: true, elapsed: 600))
        XCTAssertNil(profile.settle(runID: id, stage: opening, difficulty: 0, victory: true, elapsed: 599))
        XCTAssertNil(profile.settle(runID: id, stage: opening, difficulty: 0, victory: false, elapsed: .infinity))
        XCTAssertNil(profile.settle(runID: id, stage: opening, difficulty: 0, victory: false, elapsed: -0.01))
        let defeat = try XCTUnwrap(profile.settle(runID: id, stage: opening, difficulty: 0, victory: false, elapsed: 420))
        XCTAssertGreaterThan(defeat.experience, 0)
        XCTAssertGreaterThan(defeat.coins, 0)
        XCTAssertFalse(defeat.firstClear)
        XCTAssertTrue(profile.cleared.isEmpty)
        profile = try JSONDecoder().decode(HaesolProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertNil(profile.settle(runID: id, stage: opening, difficulty: 0, victory: true, elapsed: 600))
        let first = try award(opening, profile: &profile)
        let repeatReward = try award(opening, profile: &profile)
        XCTAssertTrue(first.firstClear)
        XCTAssertFalse(repeatReward.firstClear)
        XCTAssertGreaterThan(first.experience, repeatReward.experience)
        XCTAssertEqual(profile.experience, first.experience + repeatReward.experience + defeat.experience)
        XCTAssertFalse(profile.canEnter(opening, difficulty: 2))
    }

    func testTrainingCannotBeMaxedByFarmingOpeningGate() throws {
        var p = HaesolProfile()
        let first = HaesolCampaign.stages[0]
        for _ in 0..<30 {
            _ = try XCTUnwrap(p.settle(runID: UUID(), stage: first, difficulty: 0, victory: true, elapsed: first.duration))
        }
        XCTAssertTrue(p.train("power"))
        XCTAssertFalse(p.train("power"))
        for s in HaesolCampaign.stages[1..<6] {
            _ = try XCTUnwrap(p.settle(runID: UUID(), stage: s, difficulty: 0, victory: true, elapsed: s.duration))
        }
        let before = p.coins
        XCTAssertTrue(p.train("power"))
        XCTAssertEqual(before - p.coins, 220)
        XCTAssertFalse(p.train("power"))
        let restored = try JSONDecoder().decode(HaesolProfile.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(restored.powerRank, 2)
    }

    func testReplayEconomyAndTrainingReachEndingWithoutDeadEnds() throws {
        var profile = HaesolProfile()
        XCTAssertEqual(profile.skills, ["draw", "orbit", "knife", "scabbard"])
        XCTAssertFalse(profile.train("power"))
        XCTAssertFalse(profile.train("stake"))
        var replays = 0
        for stage in HaesolCampaign.stages {
            if stage.isSpecial {
                let earlier = HaesolCampaign.stages[stage.id - 2]
                var chapterReplays = 0
                while !profile.canEnter(stage, difficulty: 0), chapterReplays < 20 {
                    _ = try award(earlier, difficulty: 1, profile: &profile)
                    chapterReplays += 1
                }
                XCTAssertGreaterThan(chapterReplays, 0)
                XCTAssertLessThan(chapterReplays, 20)
                replays += chapterReplays
            }
            XCTAssertTrue(profile.canEnter(stage, difficulty: 0))
            _ = try award(stage, profile: &profile)
            if stage.id == 1 {
                XCTAssertTrue(profile.train("power"))
                XCTAssertEqual(profile.powerRank, 1)
                XCTAssertFalse(profile.train("speed"))
            }
            for option in profile.trainingOptions where profile.coins >= option.cost {
                XCTAssertTrue(profile.train(option.id))
            }
            if stage.id == 6 { XCTAssertTrue(profile.skills.contains("stake")) }
            if stage.id == 12 { XCTAssertTrue(profile.skills.contains("crescent")) }
            XCTAssertEqual(profile.hasSunrise, stage.id >= 24)
        }
        XCTAssertTrue((24...36).contains(replays))
        XCTAssertEqual(profile.cleared.count, 36)
        XCTAssertEqual(Set(profile.skills).count, 11)
        XCTAssertEqual(profile.powerRank, 3)
        XCTAssertEqual(profile.speedRank, 3)
        let beginning = HaesolCampaign.stages[0]
        let challenge = try award(beginning, difficulty: 2, profile: &profile)
        let again = try award(beginning, difficulty: 2, profile: &profile)
        XCTAssertFalse(challenge.firstClear)
        XCTAssertGreaterThan(challenge.coins, again.coins)
        XCTAssertEqual(profile.challengeClears, [1])
    }
}
