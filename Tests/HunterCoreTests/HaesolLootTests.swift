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

  func testMagnetOverlappingUpperBodyCollectedOnlyOnceAtWaveBoundary() throws {
    var run = try preparedRun { fields, point in
      fields["elapsed"] = 64.99
      fields["supplyWave"] = 0
      fields["fieldSupply"] = ["kind":"magnet", "position":["x":point.x+8,"y":point.y-63]]
    }
    run.advance(seconds: 1.0/30, moveX: 1, moveY: 0)
    XCTAssertEqual(run.recentPrize, .magnet)
    XCTAssertEqual(run.fieldSupply?.kind, .chest)
    XCTAssertEqual(run.runReport?.pickups, 1)
    XCTAssertTrue(HaesolBattle.touchesPickup(.init(x:45,y:-35), from:.zero,to:.init(x:90,y:0)))
    XCTAssertFalse(HaesolBattle.touchesPickup(.init(x:68,y:0), from:.zero,to:.zero))
    run.advance(seconds: 1.0/30, moveX: 0, moveY: 0)
    XCTAssertEqual(run.runReport?.pickups, 1)
  }

  func testFieldStationsAreReachableAndKeepTheirSingleUseAcrossResume() throws {
    for stage in 1...36 {
      let map = HaesolBattle(stageID:stage,difficulty:0,availableSkills:["draw"],startingSkill:"draw",training:0,seed:11)
      let stations = try XCTUnwrap(map.stations)
      XCTAssertEqual(Set(stations.map(\.kind)).count, 3)
      XCTAssertGreaterThan(map.worldWidth, 3400)
      for site in stations {
        XCTAssertFalse(map.terrain.contains { $0.contains(site.point,margin:42) })
      }
    }
    var run = try preparedRun { fields, point in
      fields["stations"] = [["kind":HaesolFieldStation.Kind.firstAid.rawValue,
                             "point":["x":point.x,"y":point.y],"spent":false]]
      fields["hp"] = 35
    }
    run.advance(seconds:1.0/30,moveX:0,moveY:0)
    XCTAssertEqual(run.hp, 35 + run.maxHP*0.25)
    XCTAssertEqual(run.stations?.first?.spent, true)
    let resumed = try JSONDecoder().decode(HaesolBattle.self,from:JSONEncoder().encode(run))
    run = resumed
    run.advance(seconds:1.0/30,moveX:0,moveY:0)
    XCTAssertEqual(run.runReport?.pickups, 1)
    let old = try preparedRun { fields, _ in
      fields.removeValue(forKey:"stations")
      fields["worldWidth"] = 2420
      fields["worldHeight"] = 1560
    }
    XCTAssertNil(old.stations)
    XCTAssertEqual(old.worldWidth, 2420)
    XCTAssertEqual(old.worldHeight, 1560)
  }

  func testFieldTrapsAreClearOnEveryMapAndSpentStateSurvivesPauseAndReload() throws {
    for stage in 1...36 {
      let map = HaesolBattle(stageID:stage,difficulty:0,availableSkills:["draw"],startingSkill:"draw",training:0,seed:8)
      let fieldDevices = try XCTUnwrap(map.fieldDevices)
      XCTAssertEqual(Set(fieldDevices.map(\.kind)), Set(HaesolFieldTrap.Kind.allCases))
      for trap in fieldDevices {
        XCTAssertFalse(map.terrain.contains { $0.contains(trap.point,margin:42) })
        XCTAssertFalse(map.stations!.contains { $0.point.distance(to:trap.point) < 90 })
      }
    }
    for kind in HaesolFieldTrap.Kind.allCases {
      var b = try preparedRun { fields, p in
        fields["fieldDevices"] = [["kind":kind.rawValue, "point":["x":p.x, "y":p.y]]]
      }
      b.advance(seconds:1.0/30,moveX:0,moveY:0)
      let expiration = try XCTUnwrap(b.fieldDevices?.first?.endsAt)
      XCTAssertEqual(expiration - b.elapsed, kind.duration, accuracy:0.001)
      b.setPaused(true)
      b.advance(seconds:4,moveX:0,moveY:0)
      XCTAssertEqual(expiration - b.elapsed, kind.duration, accuracy:0.001)
      b = try JSONDecoder().decode(HaesolBattle.self,from:JSONEncoder().encode(b))
      b.setPaused(false)
      while b.elapsed < expiration + 0.2 { b.advance(seconds:0.15,moveX:0,moveY:0) }
      XCTAssertEqual(b.fieldDevices?.first?.endsAt, expiration)
    }
    let old = try preparedRun { fields, _ in fields.removeValue(forKey:"fieldDevices") }
    XCTAssertNil(old.fieldDevices)
  }

  func testFieldTrapsChangePursuitOnlyInRangeAndOnlyForOrdinaryEnemies() throws {
    func travel(_ trap: HaesolFieldTrap.Kind?, offset: Double, enemy: String, endsAt:Double = 6) throws -> Double {
      var b = try preparedRun { fields, p in
        fields["player"] = ["x":p.x - 450,"y":p.y]
        fields["fieldDevices"] = trap.map { [["kind":$0.rawValue,"point":["x":p.x + offset,"y":p.y],"endsAt":endsAt]] } ?? []
        fields["enemies"] = [["id":99,"kind":enemy,"position":["x":p.x,"y":p.y],
          "hp":1500,"maxHP":1500,"radius":10,"attackAt":3000,"chargeUntil":0,
          "stunnedUntil":0,"mark":0,"phase":0,"embedded":0,"markAngle":0]]
      }
      let x = try XCTUnwrap(b.enemies.first?.position.x)
      b.advance(seconds:1.0/30,moveX:0,moveY:0)
      return try XCTUnwrap(b.enemies.first?.position.x) - x
    }
    let normal = try travel(nil,offset:100,enemy:"wolf")
    XCTAssertLessThan(normal,0)
    XCTAssertGreaterThan(try travel(.beacon,offset:100,enemy:"wolf"),0)
    XCTAssertEqual(try travel(.frost,offset:100,enemy:"wolf"),normal/2,accuracy:0.001)
    for kind in HaesolFieldTrap.Kind.allCases {
      XCTAssertEqual(try travel(kind,offset:kind.radius+1,enemy:"wolf"),normal,accuracy:0.001)
      XCTAssertEqual(try travel(kind,offset:100,enemy:"wolf",endsAt:0),normal,accuracy:0.001)
      for enemy in ["elite","midboss","boss"] {
        XCTAssertEqual(try travel(kind,offset:100,enemy:enemy), try travel(nil,offset:100,enemy:enemy),accuracy:0.001)
      }
    }
  }

  func testDeviceArtUsesGameplayRadiusAndRestoresTheSameFrame() throws {
    for kind in HaesolFieldTrap.Kind.allCases {
      let cell = kind == .beacon ? 2 : 3
      var run = try preparedRun { fields,p in
        fields["fieldDevices"] = [["kind":kind.rawValue, "point":["x":p.x, "y":p.y]]]
      }
      let waiting = try XCTUnwrap(HaesolFieldVisual.sample(run,reduced:true).first { $0.cell == cell })
      XCTAssertLessThan(waiting.width,kind.radius)
      for _ in 0..<18 { run.advance(seconds:1.0/30,moveX:0,moveY:0) }
      let full = HaesolFieldVisual.sample(run,reduced:false)
      let zone = try XCTUnwrap(full.first { $0.cell == cell && $0.width == kind.radius*2 })
      XCTAssertFalse(zone.foreground)
      XCTAssertEqual(zone.height,zone.width)
      XCTAssertLessThan(HaesolFieldVisual.sample(run,reduced:true).count,full.count)
      let restore = try JSONDecoder().decode(HaesolBattle.self,from:JSONEncoder().encode(run))
      XCTAssertEqual(HaesolFieldVisual.sample(restore,reduced:false),full)
      XCTAssertTrue(HaesolFieldVisual.sample(run,reduced:false,visible:CGRect(x:-2000,y:-2000,width:20,height:20)).isEmpty)
      for _ in 0..<Int(kind.duration*30+2) { run.advance(seconds:1.0/30,moveX:0,moveY:0) }
      XCTAssertFalse(HaesolFieldVisual.sample(run,reduced:false).contains { $0.width == kind.radius*2 })
    }
  }

  func testTouchingRiftCancelsReinforcementsAndIgnoringItSpawnsOneRemainingWave() throws {
    for entered in [true,false] {
      var run = try preparedRun { fields, point in
        var tactics = fields["tactics"] as! [String:Any]
        tactics["landmark"] = ["kind":"rift","point":["x":point.x+(entered ? 0 : 220),"y":point.y],
                               "expires":0.3,"ambushRemainder":4,"ambushKind":"wolf"]
        fields["tactics"] = tactics
      }
      XCTAssertTrue(HaesolFieldVisual.sample(run,reduced:true).contains { $0.cell == 4 })
      for _ in 0..<14 { run.advance(seconds: 1.0/30,moveX:0,moveY:0) }
      XCTAssertNil(run.tactics?.landmark)
      XCTAssertEqual(run.shielded, entered)
      XCTAssertEqual(run.enemies.count, entered ? 0 : 4)
      XCTAssertEqual(run.effects.contains { $0.kind == "riftSeal" },entered)
      XCTAssertEqual(HaesolFieldVisual.sample(run,reduced:true).contains { $0.cell == 7 && $0.foreground },entered)
    }
  }
}
