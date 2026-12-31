import XCTest
@testable import HunterCore

final class CombatFeedbackTests: XCTestCase {
    private func event(_ kind: String) -> HaesolHit {
        HaesolHit(id: 1, kind: kind, from: .zero, to: .zero, radius: 1, damage: 0, remaining: 1, lifetime: 1)
    }
    func testBossSoundsCoverArsenalAndRespectTiming() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        var sounds = Set<Data>()
        for id in 0...111 where HaesolBossArsenal.loadout(speciesID: id) != nil {
            for ultimate in [false,true] {
                var hit = event("bossImpact")
                hit.bossStrike = HaesolBossStrike(speciesID: id, beat: 1, ultimate: ultimate, innerRadius: 0)
                let key = "HSBoss\(id)" + (ultimate ? "U" : "N")
                XCTAssertEqual(HaesolCombatAudio.cues([hit,hit,hit]), [key])
                let data = try Data(contentsOf: resources.appendingPathComponent(key + ".wav"))
                XCTAssertGreaterThan(data.count, 4_000)
                XCTAssertTrue(sounds.insert(data).inserted)
            }
        }
        XCTAssertEqual(sounds.count, 44)
        XCTAssertTrue(HaesolCombatAudio.cues([event("bossTell"), event("bossArrival")]).isEmpty)
    }

    func testHitPriorityAndSun() {
        let hit = event("hit")
        var focused = hit
        focused.focusedHit = true
        XCTAssertEqual(HaesolCombatAudio.cues([hit,focused]), ["HSCrit"])
        XCTAssertEqual(HaesolCombatAudio.cues([hit,event("sun")]), ["HSSunrise"])
        XCTAssertEqual(HaesolCombatAudio.cues([event("sunBeam")]), ["HSSunCharge"])
        XCTAssertEqual(HaesolCombatAudio.cues(Array(repeating: event("kill"),count: 12)), ["HSHorde"])
        for (index, group) in ["Fang","Steel","Frost","Dust","Void","Ember"].enumerated() {
            var fall = event("kill")
            fall.struckSpecies = index * 16
            XCTAssertEqual(HaesolCombatAudio.cues([fall]), ["HSFall" + group])
        }
    }

    func testHeartbeatUsesPlayTime() {
        var feedback = HaesolCombatAudio()
        XCTAssertFalse(feedback.heartbeat(at: 1, hp: 24, maximum: 100))
        XCTAssertTrue(feedback.heartbeat(at: 2, hp: 23, maximum: 100))
        XCTAssertFalse(feedback.heartbeat(at: 2, hp: 15, maximum: 100))
        XCTAssertFalse(feedback.heartbeat(at: 5.4, hp: 15, maximum: 100))
        XCTAssertTrue(feedback.heartbeat(at: 5.5, hp: 15, maximum: 100))
        XCTAssertFalse(feedback.heartbeat(at: 12, hp: 0, maximum: 100))
    }
}
