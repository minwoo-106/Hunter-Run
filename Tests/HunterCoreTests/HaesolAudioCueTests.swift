import XCTest
@testable import HunterCore

final class HaesolAudioCueTests: XCTestCase {
    func testAllSkillsAndAwakeningsHaveDistinctPlayableSounds() throws {
        let cases = [
            ("draw","draw","echo","draw"), ("orbit","orbit","ripple","ripple"),
            ("knife","knife","pursuit","splitKnife"), ("knife","knife","thread","knife"),
            ("stake","lionCharge","triangle","lionFlank"), ("stake","lionCharge","chain","lionRoar"),
            ("crescent","crescent","crosswind","crosswind"), ("crescent","crescent","moonpierce","worldRoll"),
            ("smash","smash","quake","quake"), ("lure","lure","snare","lure"),
            ("sunpin","sunpin","starfall","sunpin"), ("guardblade","guardblade","mirror","guardblade"),
            ("scabbard","scabbard","breakout","breakout"), ("sunset","solarDrop","corona","solarDrop")
        ]
        var names = Set<String>()
        XCTAssertEqual(Set(cases.map { $0.0 }), Set(HaesolBattle.skillIDs))
        XCTAssertEqual(cases.count, HaesolBattle.awakeningGuide.count)
        for (skill, normal, form, upgraded) in cases {
            let base = HaesolSkillAudio.cues(kinds: [normal], forms: [:], flame: true)
            let awake = HaesolSkillAudio.cues(kinds: [upgraded], forms: [skill:form], flame: true)
            XCTAssertEqual(base, ["HSCast" + skill.capitalized])
            XCTAssertEqual(awake, ["HSForm" + form.capitalized])
            names.formUnion(base + awake)
            if ["echo","ripple","thread","pursuit"].contains(form) {
                let steel = HaesolSkillAudio.cues(kinds: [normal], forms: [skill:form], flame: false)
                XCTAssertEqual(steel, ["HSFormSteel" + form.capitalized])
                names.formUnion(steel)
            }
        }
        XCTAssertEqual(names.count, 29)
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        for key in names {
            let data = try Data(contentsOf: dir.appendingPathComponent(key + ".wav"))
            XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF", key)
            XCTAssertGreaterThan(data.count, 8000, key)
        }
    }

    func testSecondaryHitsDoNotRetriggerAndConcurrentSkillsAreIndependent() {
        let tails: Set<String> = ["echo","threadBurn","thread","wispBolt","sunLance","quakeBed","sunset","hit","kill","knifeImpact","snare"]
        XCTAssertTrue(HaesolSkillAudio.cues(kinds: ["sunset"], forms: ["sunset":"corona"], flame: true).isEmpty)
        XCTAssertTrue(HaesolSkillAudio.cues(kinds: tails, forms: [:], flame: true).isEmpty)
        let cast = HaesolSkillAudio.cues(kinds: tails.union(["draw","splitKnife","knife"]),
                                        forms: ["draw":"echo","knife":"pursuit"], flame: true)
        XCTAssertEqual(cast.sorted(), ["HSFormEcho","HSFormPursuit"])
        let steel = HaesolSkillAudio.cues(kinds: ["orbit","draw","knife"], forms: [:], flame: false)
        XCTAssertEqual(steel.sorted(), ["HSKnife","HSOrbit","HSSlash"])
        XCTAssertGreaterThan(HaesolSkillAudio.burstInterval("HSFormCorona") ?? 0, 11 * 0.064)
        XCTAssertGreaterThan(HaesolSkillAudio.burstInterval("HSCastSunset") ?? 0, 5 * 0.14)
    }

    func testTwinRoarCoversStaggeredLionEntrancesButNotTheNextCast() throws {
        let gap = try XCTUnwrap(HaesolSkillAudio.burstInterval("HSFormTriangle"))
        XCTAssertGreaterThan(gap, hypot(490.0, 232.0) / 900)
        XCTAssertLessThan(gap, 2.6 / (1.0 + 5 * 0.075 + 1.1))
        XCTAssertNil(HaesolSkillAudio.burstInterval("HSFormChain"))
    }

    func testStoryOnlyPlaysTheMatchingSpokenRecording() {
        let voices = HaesolStoryVoices(clips: [.init(key: "haesol_h01", text: "안 돼.", role: "haesol")])
        XCTAssertEqual(voices.recording(for: .init(speaker: "해솔", text: "안 돼.")), "haesol_h01")
        XCTAssertNil(voices.recording(for: .init(speaker: "전사", text: "안 돼.")))
        for text in ["어? 무슨 소리야?", "이런!", "와, 살았다"] {
            XCTAssertNil(voices.recording(for: .init(speaker: "해솔", text: text)))
        }
    }

    func testAllStagesHaveDistrictTrialAndBossScores() {
        let districts: [HaesolScore] = [.patrol, .depot, .viaduct, .harbor, .plaza, .citadel]
        XCTAssertEqual(HaesolCampaign.stages.count, 36)
        for stage in HaesolCampaign.stages {
            let expected: HaesolScore = stage.id % 6 == 0 ? .rank : districts[(stage.id - 1) / 6]
            XCTAssertEqual(HaesolScore.battle(stage, bossActive: false), expected)
            XCTAssertEqual(HaesolScore.battle(stage, bossActive: true), .boss)
        }
    }

    func testBundledVoiceAndScoreFilesExist() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        for name in ["HSHit", "HSCrit", "HSArmor", "HSSlash", "HSSunrise", "HSBossAlert"] {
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
        for score in HaesolScore.allCases {
            let data = try Data(contentsOf: resources.appendingPathComponent(score.rawValue + ".m4a"))
            XCTAssertEqual(String(decoding: data.dropFirst(4).prefix(4), as: UTF8.self), "ftyp", score.rawValue)
        }
    }
}
