import XCTest
@testable import HunterCore

final class HaesolStagingTests: XCTestCase {
    func testEveryLineHasAnAuthoredExpressionAndTheCorrectActor() {
        let speakers = ["전사":"Warrior", "궁수":"Archer", "마법사":"Mage", "성직자":"Cleric",
                        "접수원":"Registrar", "관리인":"Caretaker", "심사관":"Examiner",
                        "통신원":"Operator", "견습 통신원":"Operator"]
        for stage in HaesolCampaign.stages {
            let tracks = HaesolStage.expressionTracks[stage.id - 1]
            for after in [false, true] {
                let lines = after ? stage.outro : stage.intro
                let cues = (after ? tracks.1 : tracks.0).split(separator: " ")
                XCTAssertEqual(lines.count, cues.count, "제\(stage.id)작전")
                for (index, line) in lines.enumerated() {
                    let shot = stage.staging(after: after, at: index)
                    if shot.sceneArt == nil {
                        XCTAssertNotNil(shot.leftArt)
                        XCTAssertNotNil(shot.rightArt)
                    } else {
                        XCTAssertEqual(stage.id, 36)
                        XCTAssertTrue(after)
                        XCTAssertNil(shot.leftArt)
                        XCTAssertNil(shot.rightArt)
                    }
                    if let role = speakers[line.speaker] {
                        XCTAssertEqual(shot.speakerSide, 2)
                        if shot.sceneArt == nil { XCTAssertTrue(shot.rightArt?.hasPrefix("HSStand" + role) == true) }
                    } else if line.speaker == "해솔" {
                        XCTAssertEqual(shot.speakerSide, 1)
                        XCTAssertTrue(shot.leftArt?.hasPrefix("HSStandHaesol\(stage.age)") == true)
                    } else {
                        XCTAssertTrue(["기록", "협회"].contains(line.speaker))
                        XCTAssertEqual(shot.speakerSide, 0)
                    }
                }
                XCTAssertTrue(cues.allSatisfy { $0.count == 2 && $0.allSatisfy("nsfw".contains) })
                XCTAssertNil(stage.staging(after: after, at: lines.count).leftArt)
            }
        }
    }

    func testFourCompanionsCrossBeforeAllFiveAreCorruptedTogether() throws {
        let final = try XCTUnwrap(HaesolCampaign.stages.last)
        let crossing = try XCTUnwrap(final.outro.firstIndex { $0.speaker == "마법사" && $0.text.contains("넷 다 건넜어요") })
        let beat = try XCTUnwrap(final.outro.firstIndex { $0.text.contains("한꺼번에 빨려 들어갔다") })
        XCTAssertLessThan(crossing, beat)
        XCTAssertTrue(final.outro[beat].text.contains("네 동료의 살갗"))
        for i in final.outro.indices {
            let shot = final.staging(after: true, at: i)
            XCTAssertEqual(shot.sceneArt, i >= beat ? "HSCorruptionFinale" : nil)
            if i >= beat {
                XCTAssertNil(shot.leftArt)
                XCTAssertNil(shot.rightArt)
            }
        }
        let operatorCue = try XCTUnwrap(final.outro.firstIndex { $0.speaker == "통신원" })
        XCTAssertEqual(final.staging(after: true, at: operatorCue).speakerSide, 2)
        XCTAssertTrue(final.outro.last?.text.contains("통로 통과 네 명 확인") == true)
        XCTAssertTrue(final.outro.last?.text.contains("다섯 명 모두 귀환 미확인") == true)
    }
    func testLegacyEndingCardAndLastRadioMessageResumeAtSameStoryBeat() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var repository = HaesolRepository(directory: directory)
        let final = try XCTUnwrap(HaesolCampaign.stages.last)
        var archive = HaesolArchive()
        archive.dialogueEdition = nil
        archive.showingAfterword = true
        archive.receipt = HaesolReceipt(stageID: 36, difficulty: 0, won: true, first: true,
                                        xp: 171, coins: 75, kills: 100, seconds: 900, previousLevel: 43)
        for (old, expected) in [(6, final.outro.count), (5, final.outro.count - 1), (4, 7)] {
            archive.line = old
            try repository.store(archive)
            let migrated = try repository.load()
            XCTAssertEqual(migrated.line, expected)
            XCTAssertEqual(migrated.receipt?.coins, 75)
            try repository.store(migrated)
            XCTAssertEqual(try repository.load().line, expected)
        }
    }

    func testOperatorKeepsTheMainProfileNameAcrossAgesAndReplays() throws {
        let first = try XCTUnwrap(HaesolCampaign.stages.first)
        let last = try XCTUnwrap(HaesolCampaign.stages.last)
        let young = try XCTUnwrap(first.outro.first { $0.speaker == "견습 통신원" })
        let adult = try XCTUnwrap(last.outro.first { $0.speaker == "통신원" })
        let record = try XCTUnwrap(last.outro.first { $0.text.contains("{operatorName:topic}") })
        var profile = Profile()
        for (name, introduction, subject) in [("민아","민아예요","민아는"), ("하린","하린이에요","하린은")] {
            var journey = JourneyState()
            journey.operatorName = name
            profile.journey = journey
            XCTAssertEqual(young.displaySpeaker(operatorName: name), name + " · 견습 통신원")
            XCTAssertEqual(adult.displaySpeaker(operatorName: name), name + " · 통신원")
            XCTAssertTrue(Names.render(young.text, profile: profile).contains(introduction))
            XCTAssertTrue(Names.render(record.text, profile: profile).contains(subject))
            XCTAssertEqual(record.displaySpeaker(operatorName: name), "기록")
            XCTAssertEqual(first.staging(after: true, at: 3).rightArt, "HSStandOperatorSurprise")
        }
        profile.journey = nil
        XCTAssertTrue(Names.render(young.text, profile: profile).contains("서윤이에요"))
    }

}
