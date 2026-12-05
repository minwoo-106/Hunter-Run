import XCTest
@testable import HunterCore

final class HaesolAudioCueTests: XCTestCase {
    func testSunriseCallsItsNameOnCastEvenDuringAnotherVoice() {
        var voices = HaesolCombatVoices()
        XCTAssertEqual(voices.next(events: ["draw"], at: 3), .attack)
        XCTAssertEqual(voices.next(events: ["hurt", "sunBeam"], at: 3.1), .ultimate)
        XCTAssertNil(voices.next(events: ["hurt", "sun"], at: 3.56))
        XCTAssertNil(voices.next(events: ["sun"], at: 6))
    }

    func testRealDamageAndAttacksHaveSeparateCooldowns() {
        var voices = HaesolCombatVoices()
        XCTAssertNil(voices.next(events: ["hit", "kill", "salvage"], at: 3))
        XCTAssertEqual(voices.next(events: ["draw", "hurt"], at: 4), .hurt)
        XCTAssertNil(voices.next(events: ["hurt", "draw"], at: 5))
        XCTAssertEqual(voices.next(events: ["draw"], at: 6), .attack)
        XCTAssertNil(voices.next(events: ["draw"], at: 15))
        XCTAssertEqual(voices.next(events: ["hurt"], at: 16), .grit)
        XCTAssertEqual(voices.next(events: ["knife"], at: 19), .go)
    }

    func testOnlyHaesolReactsOnHerLines() {
        let stage = HaesolStaging(leftArt: "HSStandHaesol22Surprise", rightArt: nil, speakerSide: 1)
        XCTAssertEqual(HaesolVoiceCue.reaction(to: .init(speaker: "해솔", text: "이게 뭐예요?"), staging: stage), .wonder)
        XCTAssertNil(HaesolVoiceCue.reaction(to: .init(speaker: "전사", text: "어?"), staging: stage))
        XCTAssertNil(HaesolVoiceCue.reaction(to: .init(speaker: "해솔", text: "여기 있어?"), staging: nil))
    }

    func testBundledVoiceAndScoreFilesExist() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        for cue in HaesolVoiceCue.allCases {
            let url = resources.appendingPathComponent(cue.rawValue + ".wav")
            let data = try Data(contentsOf: url)
            XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF", cue.rawValue)
            XCTAssertGreaterThan(data.count, 4_000)
        }
        for score: HaesolScore in [.camp, .story, .tension, .patrol, .rank] {
            let data = try Data(contentsOf: resources.appendingPathComponent(score.rawValue + ".m4a"))
            XCTAssertEqual(String(decoding: data.dropFirst(4).prefix(4), as: UTF8.self), "ftyp", score.rawValue)
        }
    }
}
