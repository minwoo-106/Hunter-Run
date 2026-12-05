import XCTest
@testable import HunterCore

final class HaesolAudioCueTests: XCTestCase {
    func testOnlyHaesolReactsOnHerLines() {
        let stage = HaesolStaging(leftArt: "HSStandHaesol22Surprise", rightArt: nil, speakerSide: 1)
        XCTAssertEqual(HaesolVoiceCue.reaction(to: .init(speaker: "해솔", text: "이게 뭐예요?"), staging: stage), .wonder)
        XCTAssertNil(HaesolVoiceCue.reaction(to: .init(speaker: "전사", text: "어?"), staging: stage))
        XCTAssertNil(HaesolVoiceCue.reaction(to: .init(speaker: "해솔", text: "여기 있어?"), staging: nil))
    }

    func testBundledVoiceAndScoreFilesExist() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        XCTAssertEqual(Set(HaesolVoiceCue.allCases.map(\.rawValue)), ["HSVoiceWonder", "HSVoiceOops", "HSVoiceLaugh"])
        for name in ["HSHit", "HSCrit", "HSArmor", "HSSlash", "HSSunrise"] {
            let data = try Data(contentsOf: resources.appendingPathComponent(name + ".wav"))
            XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF", name)
        }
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
