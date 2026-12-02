import XCTest
@testable import HunterCore

final class HaesolCardPresentationTests: XCTestCase {
    private func starter() -> HaesolBattle {
        HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw", "orbit", "knife"],
                     startingSkill: "draw", training: 0, seed: 39)
    }

    func testNormalOptionsUseCurrentRankAndKeepEngineChoices() throws {
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(starter())) as? [String: Any])
        data["xp"] = 3
        var battle = try JSONDecoder().decode(HaesolBattle.self, from: JSONSerialization.data(withJSONObject: data))
        battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
        let draw = try XCTUnwrap(battle.cards.first { $0.id == "draw" })
        let face = HaesolCardPresentation(draw, in: battle)
        XCTAssertEqual(face.kind, .upgrade)
        XCTAssertEqual(face.level, "1 → 2단계")
        XCTAssertEqual(face.name, "발도")
        XCTAssertEqual(face.artwork, "HSCardSteelStrike")
        XCTAssertEqual(face.detail, draw.detail)
        let whileChoosing = battle.elapsed
        battle.advance(seconds: 0.2, moveX: 1, moveY: 0)
        XCTAssertEqual(battle.elapsed, whileChoosing)
        battle.choose(draw.id)
        XCTAssertEqual(battle.skills["draw"], 2)
        XCTAssertTrue(battle.cards.isEmpty)
    }

    func testNewSkillsSynergyAndNonSkillRewardsAreDistinct() {
        let battle = starter()
        func face(_ id: String, _ title: String, _ detail: String) -> HaesolCardPresentation {
            HaesolCardPresentation(.init(id: id, title: title, detail: detail), in: battle)
        }
        XCTAssertEqual(face("knife", "비도 1단계", "").artwork, "HSCardKnife")
        let orbit = face("orbit", "회전검 1단계", "")
        XCTAssertEqual(orbit.kind, .newSkill)
        XCTAssertEqual(orbit.level, "1단계")
        XCTAssertEqual(orbit.artwork, "HSCardSteelStrike")
        let passive = face("afterimage", "잔상 보법 1단계", "이전 검로에 잔상을 남깁니다. · 발도 → 되베기")
        XCTAssertEqual(passive.detail, "이전 검로에 잔상을 남깁니다.")
        XCTAssertEqual(passive.connection, "발도 → 되베기")
        XCTAssertEqual(passive.kind, .newPassive)
        let recipe = face("awaken.echo", "되베기", "각성 · 잔상이 같은 선을 거꾸로 다시 벱니다.")
        XCTAssertEqual(recipe.kind, .awakening)
        XCTAssertEqual(recipe.name, "되베기")
        XCTAssertEqual(recipe.connection, "발도 + 잔상 보법")
        XCTAssertEqual(recipe.detail, "지나간 검로를 거슬러 한 번 더 벱니다.")
        XCTAssertEqual(face("hold", "각성석 보관", "").kind, .hold)
        XCTAssertEqual(face("recover", "현장 처치", "").kind, .heal)
        XCTAssertEqual(face("fortify", "호흡 정돈", "").kind, .bolster)
    }
}
