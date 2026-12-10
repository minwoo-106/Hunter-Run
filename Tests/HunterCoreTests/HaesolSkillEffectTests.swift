import XCTest
@testable import HunterCore

final class HaesolSkillEffectTests: XCTestCase {
  func testAllFourRanksFollowActualSkillAndExcludeUnrelatedEffects() throws {
    for skill in HaesolBattle.skillIDs {
      for rank in 1...4 {
        let presentation = try XCTUnwrap(HaesolSkillEffect(event: skill, skills: [skill: rank], awakenings: [:]))
        XCTAssertEqual(presentation.skill, skill)
        XCTAssertEqual(presentation.rank, rank)
        XCTAssertNil(presentation.awakening)
      }
    }
    for event in ["sun", "sunBeam", "shot", "mark", "level", "allyArrow", "kill", "afterimage"] {
      XCTAssertNil(HaesolSkillEffect(event: event, skills: ["draw": 4], awakenings: ["draw": "echo"]))
    }
  }

  func testEveryAwakeningUsesItsOwnWeaponsRankForAllEmittedAttackKinds() throws {
    // 일부 각성은 기존 궤적의 추가 타격 또는 범위 변형으로 발생한다.
    let sameKind = ["moonpierce": "crescent", "mirror": "guardblade", "starfall": "sunpin", "corona": "sunset"]
    let secondary = ["scabbard": ["breakout"], "draw": ["echo"], "orbit":["ripple"], "knife":["thread","pursuit"],
                     "stake":["triangle","chain"], "crescent":["crosswind"], "smash":["quake"],
                     "lure":["snare"]]
    var checked = Set<String>()
    for (skill, candidates) in secondary {
      for form in candidates {
        let fx = try XCTUnwrap(HaesolSkillEffect(event: form, skills: [skill: 4, "unrelated": 1], awakenings: [skill: form]))
        XCTAssertEqual(fx.skill, skill)
        XCTAssertEqual(fx.rank, 4)
        XCTAssertEqual(fx.awakening, form)
        checked.insert(skill + ":" + HaesolBattle.skillName(form))
      }
    }
    for (form, skill) in sameKind {
      let fx = try XCTUnwrap(HaesolSkillEffect(event: skill, skills: [skill: 4], awakenings: [skill: form]))
      XCTAssertEqual(fx.skill, skill)
      XCTAssertEqual(fx.awakening, form)
      checked.insert(skill + ":" + HaesolBattle.skillName(form))
    }
    XCTAssertEqual(checked, Set(HaesolBattle.awakeningGuide.map { $0.skill + ":" + $0.title }))
    XCTAssertEqual(HaesolSkillEffect(event: "lureBurst", skills: ["lure": 2], awakenings: [:])?.rank, 2)
  }
}
