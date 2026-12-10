import XCTest
@testable import HunterCore

final class HaesolAudioCueTests: XCTestCase {
    func testStoryOnlyPlaysTheMatchingSpokenRecording() {
        let voices = HaesolStoryVoices(clips: [.init(key: "haesol_h01", text: "안 돼.", role: "haesol")])
        XCTAssertEqual(voices.recording(for: .init(speaker: "해솔", text: "안 돼.")), "haesol_h01")
        XCTAssertNil(voices.recording(for: .init(speaker: "전사", text: "안 돼.")))
        for text in ["어? 무슨 소리야?", "이런!", "와, 살았다"] {
            XCTAssertNil(voices.recording(for: .init(speaker: "해솔", text: text)))
        }
    }

    func testBundledVoiceAndScoreFilesExist() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        for name in ["HSHit", "HSCrit", "HSArmor", "HSSlash", "HSSunrise"] {
            let data = try Data(contentsOf: resources.appendingPathComponent(name + ".wav"))
            XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF", name)
        }
        let catalog = try JSONDecoder().decode(HaesolStoryVoices.self, from: Data(contentsOf: resources.appendingPathComponent("character-audio.json")))
        let spoken = catalog.clips.filter { $0.role == "haesol" }
        XCTAssertFalse(spoken.isEmpty)
        for clip in spoken {
            let url = resources.appendingPathComponent("CharacterAudio").appendingPathComponent(clip.key + ".wav")
            let data = try Data(contentsOf: url)
            XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF", clip.key)
            XCTAssertGreaterThan(data.count, 4_000, clip.key)
        }
        for score: HaesolScore in [.camp, .story, .tension, .patrol, .rank] {
            let data = try Data(contentsOf: resources.appendingPathComponent(score.rawValue + ".m4a"))
            XCTAssertEqual(String(decoding: data.dropFirst(4).prefix(4), as: UTF8.self), "ftyp", score.rawValue)
        }
    }
}
