import XCTest
@testable import HunterCore

final class HaesolInvasionTests: XCTestCase {
  func testEverySpeciesHasAReachableTileAndMovement() {
    var ids = Set<Int>(), names = Set<String>(), gaits = Set<Int>()
    for stage in 1...36 {
      for kind in ["wolf", "scout", "mage", "guard", "elite", "midboss", "boss"] {
        if (stage < 5 && kind == "mage") || (stage < 3 && kind == "guard") { continue }
        for roll in 0..<4 {
          for wave in 1...(kind == "elite" || stage % 6 == 0 ? 2 : 1) {
            let species = HaesolSpecies.select(stage: stage, kind: kind, roll: roll, wave: wave)
            ids.insert(species.sheet * 16 + species.tile)
            names.insert(species.name)
            gaits.insert(species.gait.rawValue)
            XCTAssertGreaterThan(species.pace, 0)
            XCTAssertGreaterThan(species.vitality, 0)
          }
        }
      }
    }
    XCTAssertEqual(ids, Set(0..<112))
    XCTAssertEqual(names.count, 112)
    XCTAssertEqual(gaits.count, 5)
    XCTAssertEqual(Set(HaesolFieldSupply.Kind.allCases.map(\.tile)), Set(0..<12))
  }

  func testMovingMeshesHaveNoFoldedTriangles() {
    for gait in HaesolGait.allCases {
      let poses = (0..<12).map { gait.vertices(frame: $0) }
      XCTAssertEqual(Set(poses).count, 12)
      for v in poses {
        XCTAssertEqual(v.count, 54)
        for j in 0..<5 {
          for i in 0..<8 {
            let k = j * 9 + i
            for (a, b, c) in [(k,k+1,k+9),(k+10,k+9,k+1),(k,k+1,k+10),(k,k+10,k+9)] {
              let u = v[b] - v[a], w = v[c] - v[a]
              XCTAssertGreaterThan(u.x * w.y - u.y * w.x, 0, "\(gait) \(k)")
            }
          }
        }
      }
    }
  }

  func testPauseAndSavePreserveFormationAndGrowth() throws {
    var battle = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw","orbit","knife"],
                               startingSkill: "draw", training: 0, seed: 39)
    for _ in 0..<200 {
      if let card = battle.cards.first { battle.choose(card.id) }
      battle.advance(seconds: 0.2, moveX: 0.25, moveY: 0)
    }
    battle.setPaused(true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let saved = try encoder.encode(battle)
    var copy = try JSONDecoder().decode(HaesolBattle.self, from: saved)
    copy.advance(seconds: 0.2, moveX: 1, moveY: 1)
    XCTAssertEqual(try encoder.encode(copy), saved)
    XCTAssertTrue(copy.enemies.allSatisfy { $0.species != nil })
    XCTAssertGreaterThan(copy.battleLevel, 1)
    XCTAssertEqual(copy.skillCap, 6)
    XCTAssertEqual(copy.passiveCap, 3)
    copy.setPaused(false)
    if let card = copy.cards.first { copy.choose(card.id) }
    copy.advance(seconds: 0.2, moveX: 0, moveY: -1)
    XCTAssertGreaterThan(copy.elapsed, battle.elapsed)
  }
}
