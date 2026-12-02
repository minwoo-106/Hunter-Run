import XCTest
@testable import HunterCore

final class HaesolBondStoryTests: XCTestCase {
    func testEachStoryUnlocksFromItsExistingClearWithoutStartingAnotherRun() throws {
        let stories = HaesolBondStory.all
        XCTAssertEqual(stories.map(\.unlockStage), [3, 9, 15, 21, 27, 33])
        var profile = HaesolProfile()
        XCTAssertTrue(stories.allSatisfy { !$0.available(in: profile) })
        for stage in HaesolCampaign.stages {
            if stage.isSpecial {
                let previous = HaesolCampaign.stages[stage.id - 2]
                while !profile.canEnter(stage, difficulty: 0) {
                    _ = try XCTUnwrap(profile.settle(runID: UUID(), stage: previous, difficulty: 0,
                                                     victory: true, elapsed: previous.duration))
                }
            }
            _ = try XCTUnwrap(profile.settle(runID: UUID(), stage: stage, difficulty: 0,
                                             victory: true, elapsed: stage.duration))
            let restored = try JSONDecoder().decode(HaesolProfile.self, from: JSONEncoder().encode(profile))
            XCTAssertEqual(stories.filter { $0.available(in: restored) }.map(\.id),
                           [3,9,15,21,27,33].filter { $0 <= stage.id })
        }
    }

    func testAdditionalScenesHaveDistinctLinesWithIndependentPoses() {
        let mainText = Set(HaesolCampaign.stages.flatMap { ($0.intro + $0.outro).map(\.text) })
        let allLines = HaesolBondStory.all.flatMap(\.lines)
        XCTAssertEqual(Set(allLines.map(\.text)).count, allLines.count)
        XCTAssertTrue(mainText.isDisjoint(with: Set(allLines.map(\.text))))
        for story in HaesolBondStory.all {
            XCTAssertTrue((12...18).contains(story.lines.count))
            var left = Set<String>(), right = Set<String>()
            for (index, line) in story.lines.enumerated() {
                let positions = story.staging(at: index)
                XCTAssertEqual(positions.speakerSide, line.speaker == "해솔" ? 1 : 2)
                XCTAssertTrue(positions.leftArt?.hasPrefix("HSStandHaesol\(story.stage.age)") == true)
                XCTAssertNotNil(positions.rightArt)
                XCTAssertNil(positions.sceneArt)
                left.insert(positions.leftArt ?? "")
                right.insert(positions.rightArt ?? "")
                if line.speaker == "통신원" {
                    XCTAssertEqual(line.displaySpeaker(operatorName: "가람"), "가람 · 통신원")
                }
            }
            XCTAssertGreaterThanOrEqual(left.count, 3)
            XCTAssertGreaterThanOrEqual(right.count, 3)
            XCTAssertNil(story.staging(at: -1).leftArt)
            XCTAssertNil(story.staging(at: story.lines.count).rightArt)
        }
        XCTAssertTrue(allLines.contains { $0.text.contains("{operatorName}") })
    }
}
