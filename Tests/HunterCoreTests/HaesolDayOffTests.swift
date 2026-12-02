import XCTest
@testable import HunterCore

final class HaesolDayOffTests: XCTestCase {
    func testEachAgeHasDistinctIllustratedScenesAndTheKitchenBonusUnlocksAt22() {
        let stories = HaesolDayOff.all
        XCTAssertEqual(stories.map(\.unlockStage), [2, 4, 7, 9, 11, 14, 16, 18, 20, 22, 23, 26, 28, 30, 32, 34])
        XCTAssertEqual(Set(stories.map(\.title)).count, 16)
        for age in [22, 25, 28] {
            let period = stories.filter { $0.stage.age == age }
            let illustrations = ["Alarm", "Snack", "Beach", "Sauna", "Hobby"] + (age == 25 ? ["Kitchen"] : [])
            XCTAssertEqual(Set(period.map(\.illustration)), Set(illustrations.map { "HSLife\(age)" + $0 }))
            for story in period {
                XCTAssertGreaterThanOrEqual(story.lines.count, 13)
                XCTAssertTrue(story.lines.contains { $0.speaker == "해솔" })
                XCTAssertTrue(story.lines.contains { $0.speaker != "해솔" })
            }
        }
        let lines = stories.flatMap(\.lines)
        let otherLines = HaesolCampaign.stages.flatMap { $0.intro + $0.outro } + HaesolBondStory.all.flatMap(\.lines)
        XCTAssertEqual(Set(lines.map(\.text)).count, lines.count)
        XCTAssertTrue(Set(lines.map(\.text)).isDisjoint(with: Set(otherLines.map(\.text))))
        XCTAssertTrue(lines.contains { $0.text.contains("{operatorName}") })
    }

    func testUnlockComesFromPriorClearsAndNeedsNoNewSaveData() throws {
        let stories = HaesolDayOff.all
        var profile = HaesolProfile()
        for stage in HaesolCampaign.stages {
            func unlocked(_ p: HaesolProfile) -> [Int] { stories.filter { $0.available(in: p) }.map(\.id) }
            XCTAssertEqual(unlocked(profile), stories.map(\.id).filter { $0 < stage.id })
            if stage.isSpecial {
                let previous = HaesolCampaign.stages[stage.id - 2]
                while !profile.canEnter(stage, difficulty: 0) {
                    _ = try XCTUnwrap(profile.settle(runID: UUID(), stage: previous, difficulty: 0,
                                                     victory: true, elapsed: previous.duration))
                }
            }
            if stage.id == 2 {
                _ = try XCTUnwrap(profile.settle(runID: UUID(), stage: stage, difficulty: 0, victory: false, elapsed: 40))
                XCTAssertTrue(unlocked(profile).isEmpty)
            }
            _ = try XCTUnwrap(profile.settle(runID: UUID(), stage: stage, difficulty: 0, victory: true, elapsed: stage.duration))
            let restored = try JSONDecoder().decode(HaesolProfile.self, from: JSONEncoder().encode(profile))
            XCTAssertEqual(unlocked(restored), stories.map(\.id).filter { $0 <= stage.id })
        }
    }

    func testFirstFlameIsEarnedInTheSixthGatesReturnScene() throws {
        let stage = HaesolCampaign.stages[5]
        XCTAssertEqual(stage.duration, 900)
        XCTAssertTrue(stage.fieldRadio(at: stage.duration - 30)?.text.contains("아이") == true)
        let rescue = try XCTUnwrap(stage.outro.firstIndex { $0.text.contains("아이부터 보내") })
        let spark = try XCTUnwrap(stage.outro.firstIndex { $0.text.contains("검을 뽑았다") && $0.text.contains("불씨") })
        let name = try XCTUnwrap(stage.outro.firstIndex { $0.text.contains("불씨 발도") })
        XCTAssertLessThan(rescue, spark)
        XCTAssertLessThan(spark, name)
        XCTAssertTrue(stage.outro[spark].text.contains("도겸의 손"))
    }
}
