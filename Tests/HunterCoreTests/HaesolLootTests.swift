import Foundation
import XCTest
@testable import HunterCore

final class HaesolLootTests: XCTestCase {
  private func preparedRun(_ edit: (inout [String: Any], HaesolPoint) -> Void) throws -> HaesolBattle {
    let run = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw"], startingSkill: "draw",
                           training: 0, seed: 11)
    var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as? [String: Any])
    fields["nextSpawn"] = 3000
    fields["terrain"] = []
    edit(&fields, run.player)
    return try JSONDecoder().decode(HaesolBattle.self, from: JSONSerialization.data(withJSONObject: fields))
  }

  func testLegacyCrystalAndNewCoinHaveSeparatePickupDistancesAndRecoverAcrossSave() throws {
    var run = try preparedRun { fields, point in
      let pos = ["x": point.x + 88, "y": point.y]
      fields["drops"] = [["id": 500, "position": pos, "value": 1],
                         ["id": 501, "position": pos, "value": 0, "coins": 18]]
    }
    for _ in 0..<12 { run.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    XCTAssertEqual(run.xp, 1)
    XCTAssertEqual(run.drops.map(\.id), [501])
    XCTAssertEqual(run.salvageCollected, 0)
    for _ in 0..<20 { run.advance(seconds: 1.0 / 30, moveX: 1, moveY: 0) }
    XCTAssertEqual(run.salvageCollected, 18)
    XCTAssertTrue(run.drops.isEmpty)
    XCTAssertEqual(run.xp, 1)
    var archive = HaesolArchive()
    let id = UUID()
    archive.runID = id
    archive.battle = run
    archive = try JSONDecoder().decode(HaesolArchive.self, from: JSONEncoder().encode(archive))
    XCTAssertTrue(archive.settleBattle(won: false))
    XCTAssertFalse(archive.settleBattle(won: false))
    XCTAssertEqual(archive.receipt?.fieldCoins, 18)
    XCTAssertEqual(archive.profile.coins, 18)
    XCTAssertTrue(archive.profile.train("power"))
    XCTAssertEqual(archive.profile.powerRank, 1)
    XCTAssertEqual(archive.profile.coins, 0)
    XCTAssertTrue(archive.prepareRetry())
    XCTAssertFalse(archive.prepareRetry())
    XCTAssertEqual(archive.briefingStage, 1)
    XCTAssertNil(archive.profile.settle(runID: id, stage: HaesolCampaign.stages[0], difficulty: 0,
                                        victory: false, elapsed: run.elapsed, fieldCoins: 18))
  }

  func testKillDropsCoinOnGroundAndCappedPilesPreserveUnclaimedValue() throws {
    for full in [false, true] {
      var run = try preparedRun { fields, point in
        fields["enemies"] = [["id": 501, "kind": "wolf", "position": ["x": point.x + 115, "y": point.y],
          "hp": 1, "maxHP": 1, "radius": 14, "attackAt": 2000, "chargeUntil": 0, "stunnedUntil": 2000,
          "mark": 0, "markAngle": 0, "phase": 0, "embedded": 0]]
        if full {
          fields["drops"] = (0..<90).map { ["id": 700+$0, "position": ["x": point.x + 190, "y": point.y], "value": 1] }
        }
      }
      run.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
      XCTAssertEqual(run.kills, 1)
      XCTAssertEqual(run.drops.reduce(0) { $0 + $1.currencyValue }, 3)
      XCTAssertEqual(run.drops.reduce(0) { $0 + $1.value }, full ? 91 : 1)
      XCTAssertLessThanOrEqual(run.drops.count, 90)
      var archive = HaesolArchive()
      archive.battle = run
      archive.runID = UUID()
      XCTAssertTrue(archive.settleBattle(won: false))
      XCTAssertEqual(archive.receipt?.fieldCoins, 0)
    }
  }

  func testOldReportOpensWithNoFieldCoinsAndKeepsReward() throws {
    let data = Data(#"{"stageID":1,"difficulty":0,"won":false,"first":false,"xp":7,"coins":4,"kills":12,"seconds":32,"previousLevel":1}"#.utf8)
    let report = try JSONDecoder().decode(HaesolReceipt.self, from: data)
    XCTAssertEqual(report.fieldCoins, 0)
    XCTAssertEqual(report.coins, 4)
  }

  func testTimedFieldSuppliesRequireContactAndPersistAcrossResume() throws {
    func resume(_ battle: HaesolBattle) throws -> HaesolBattle {
      try JSONDecoder().decode(HaesolBattle.self, from: JSONEncoder().encode(battle))
    }
    var run = try preparedRun { fields, point in
      fields["elapsed"] = 19.9
      fields["hp"] = 50
      fields["drops"] = [["id": 800, "position": ["x": point.x - 700, "y": point.y], "value": 2],
                         ["id": 801, "position": ["x": point.x - 700, "y": point.y], "value": 0, "coins": 3]]
    }
    run.advance(seconds: 0.2, moveX: 0, moveY: 0)
    let magnet = try XCTUnwrap(run.fieldSupply)
    XCTAssertEqual(magnet.kind, .magnet)
    XCTAssertGreaterThan(magnet.position.distance(to: run.player), 30)
    XCTAssertEqual(run.xp, 0)
    run = try resume(run)
    for _ in 0..<15 { run.advance(seconds: 1.0 / 30, moveX: 1, moveY: 0) }
    XCTAssertNil(run.fieldSupply)
    XCTAssertTrue(run.effects.contains { $0.kind == "fieldMagnet" })
    run = try resume(run)
    for _ in 0..<30 { run.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    XCTAssertEqual(run.xp, 2)
    XCTAssertEqual(run.drops.map(\.id), [801])
    XCTAssertEqual(run.salvageCollected, 0)
    while run.elapsed < 65.1 { run.advance(seconds: 0.25, moveX: 0, moveY: 0) }
    XCTAssertEqual(run.fieldSupply?.kind, .chest)
    XCTAssertEqual(run.hp, 50)
    for _ in 0..<15 { run.advance(seconds: 1.0 / 30, moveX: 1, moveY: 0) }
    XCTAssertTrue(run.effects.contains { $0.kind == "fieldChest" })
    run = try resume(run)
    run.advance(seconds: 0.25, moveX: 0, moveY: 0)
    XCTAssertNil(run.fieldSupply)
    XCTAssertEqual(run.salvageCollected, 6)
    XCTAssertEqual(run.hp, 65)
  }
}
