import XCTest

@testable import HunterCore

final class HaesolBattleTests: XCTestCase {
  private func game(_ stage: Int = 1, starter: String = "draw", seed: UInt64 = 192) -> HaesolBattle
  {
    HaesolBattle(
      stageID: stage, difficulty: 0, availableSkills: HaesolBattle.skillIDs, startingSkill: starter,
      training: 2, seed: seed)
  }

  // 실제 Codable 저장 형식으로 임박한 교전과 선택을 재생한다. 앱 코드에 테스트용 전투 우회 로직은 두지 않는다.
  private func fixture(_ base: HaesolBattle, _ change: (inout [String: Any]) -> Void) throws
    -> HaesolBattle
  {
    var object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
    change(&object)
    return try JSONDecoder().decode(
      HaesolBattle.self, from: JSONSerialization.data(withJSONObject: object))
  }
  private func encoded(_ b: HaesolBattle) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(b)
  }
  private func enemy(_ id: Int, _ kind: String, _ p: HaesolPoint, hp: Double) -> [String: Any] {
    [
      "id": id, "kind": kind, "position": ["x": p.x, "y": p.y], "hp": hp, "maxHP": hp,
      "radius": 14.0,
      "attackAt": 2000.0, "chargeUntil": 0, "stunnedUntil": 0, "mark": 0, "phase": 0, "embedded": 0,
      "markAngle": 0,
    ]
  }
  private func mageFixture(count: Int = 1, stage: Int = 5) throws -> HaesolBattle {
    let base = game(stage), p = base.player
    return try fixture(base) { state in
      state["enemies"] = (0..<count).map { i -> [String:Any] in
        var e = enemy(800+i,"mage",p.offset(-180,Double(i)*4),hp:100)
        e["attackAt"] = 0
        return e
      }
      state["skills"] = [String:Int]()
      state["terrain"] = []; state["stations"] = []; state["fieldDevices"] = []
      state["nextSpawn"] = 2000; state["nextAlly"] = 2000
    }
  }

  func testHostileShotCanBeDodgedAfterReleaseAndPersistsMidFlight() throws {
    var run = try mageFixture()
    let initialHP = run.hp
    for _ in 0..<25 { run.advance(seconds:1.0/30,moveX:0,moveY:0) }
    let shot = try XCTUnwrap(run.effects.first { $0.kind == "hostileBolt" })
    XCTAssertEqual(shot.lifetime,180.0/265,accuracy:0.001)
    XCTAssertEqual(run.hp,initialHP)
    run.setPaused(true)
    let paused = try encoded(run)
    run.advance(seconds:0.23,moveX:1,moveY:1)
    XCTAssertEqual(try encoded(run),paused)
    var dodge = try JSONDecoder().decode(HaesolBattle.self,from:paused)
    dodge.setPaused(false); run.setPaused(false)
    for _ in 0..<27 {
      dodge.advance(seconds:1.0/30,moveX:0,moveY:1)
      run.advance(seconds:1.0/30,moveX:0,moveY:0)
    }
    XCTAssertEqual(dodge.hp,initialHP)
    XCTAssertLessThan(run.hp,initialHP)
    XCTAssertFalse(run.effects.contains { $0.kind == "hostileBolt" })
    let postHit = run.hp
    run.advance(seconds:0.2,moveX:0,moveY:0)
    XCTAssertEqual(postHit,run.hp)
  }

  func testHostileShotRespectsWallParryCapacityAndVisualBudget() throws {
    var run = try mageFixture(count:5)
    for _ in 0..<25 { run.advance(seconds:1.0/30,moveX:0,moveY:0) }
    let ids = run.effects.filter { $0.kind == "hostileBolt" }.map(\.id)
    XCTAssertEqual(ids.count,3)
    let p = run.player
    var crowded = try fixture(run) { fields in
      let marks = (0..<160).map { i in
        ["id":7000+i,"kind":"hit","from":["x":p.x,"y":p.y],"to":["x":p.x,"y":p.y],
         "radius":10,"damage":0,"remaining":1,"lifetime":1] as [String:Any]
      }
      fields["effects"] = (fields["effects"] as! [[String:Any]]) + marks
    }
    crowded.advance(seconds:1.0/30,moveX:0,moveY:0)
    XCTAssertEqual(crowded.effects.filter { $0.kind == "hostileBolt" }.map(\.id),ids)
    var blocked = try fixture(run) { fields in
      fields["terrain"] = [["id":100,"kind":"wall","center":["x":p.x-80,"y":p.y],"width":18,"height":100,"closed":true,"warning":false,"nextChange":100]]
    }
    var reflected = try fixture(run) { fields in
      fields["effects"] = (fields["effects"] as! [[String:Any]]).filter { ($0["id"] as? Int) == ids[0] }
      fields["skills"] = ["guardblade":2]; fields["awakenings"] = ["guardblade":"mirror"]
      fields["nextSkill"] = ["guardblade":2000]
    }
    var returns = 0
    for _ in 0..<32 {
      blocked.advance(seconds:1.0/30,moveX:0,moveY:0)
      returns += reflected.advance(seconds:1.0/30,moveX:0,moveY:0).filter { $0.kind == "prismReturn" }.count
    }
    XCTAssertEqual(blocked.hp,run.hp)
    XCTAssertFalse(blocked.effects.contains { $0.kind == "hostileBolt" })
    XCTAssertEqual(reflected.hp,run.hp)
    XCTAssertEqual(returns,1)
  }

  func testPackCommitsToParallelLanesThenRegroups() throws {
    func pack(_ stage: Int) throws -> HaesolBattle {
      let base = game(stage), p = base.player
      return try fixture(base) { state in
        state["elapsed"] = 75; state["nextPackRush"] = 75; state["nextSpawn"] = 2000; state["nextAlly"] = 2000
        state["enemies"] = [-39.0,0,39].enumerated().map { i, y in enemy(800+i,"wolf",p.offset(-185,y),hp:100) }
        state["skills"] = [String:Int](); state["terrain"] = []; state["fieldDevices"] = []; state["stations"] = []
      }
    }
    var first = try pack(1)
    first.advance(seconds:1.0/30,moveX:0,moveY:0)
    XCTAssertTrue(first.enemies.allSatisfy { $0.packRush == nil })
    var run = try pack(2)
    let p = run.player, starts = run.enemies.map(\.position), initialHP = run.hp
    run.advance(seconds:1.0/30,moveX:0,moveY:0)
    let goals = run.enemies.compactMap { $0.packRush?.target }
    XCTAssertEqual(goals.count,3)
    let offsets = zip(goals,starts).map { $0.0.offset(-$0.1.x,-$0.1.y) }
    XCTAssertTrue(offsets.allSatisfy { $0.distance(to:offsets[0]) < 0.001 })
    for _ in 0..<20 { run.advance(seconds:1.0/30,moveX:0,moveY:1) }
    XCTAssertEqual(run.enemies.map(\.position),starts)
    run = try JSONDecoder().decode(HaesolBattle.self,from:encoded(run))
    XCTAssertEqual(run.enemies.compactMap { $0.packRush?.target },goals)
    for _ in 0..<48 { run.advance(seconds:1.0/30,moveX:0,moveY:1) }
    XCTAssertEqual(run.hp,initialHP)
    XCTAssertTrue(run.enemies.allSatisfy { $0.packRush == nil && $0.stunnedUntil > run.elapsed && $0.position.x > p.x })
  }

  func testSolarReachAtContactAndAtMaximumDistance() throws {
    func run(_ skill:String, _ form:String?, _ level:Int, _ offsets:[(Double,Double)]) throws -> (HaesolBattle,[HaesolHit]) {
      let base = game(35,starter:skill)
      var b = try fixture(base) { state in
        state["terrain"] = []; state["nextSpawn"] = 500; state["nextAlly"] = 500
        state["skills"] = [skill:level]
        if let form { state["awakenings"] = [skill:form] }
        state["enemies"] = offsets.enumerated().map { i,xy in
          var e = enemy(400+i,"guard",base.player.offset(xy.0,xy.1),hp:1000)
          e["stunnedUntil"] = 100; e["radius"] = 10
          return e
        }
      }
      var events = [HaesolHit]()
      for _ in 0..<21 { events += b.advance(seconds:1.0/30,moveX:0,moveY:0) }
      return (b,events)
    }
    let (jet,casts) = try run("crescent","crosswind",6,[(0,0),(0,600),(800,0),(-600,0),(100,0)])
    let stream = try XCTUnwrap(casts.first{$0.kind == "crosswind"})
    XCTAssertEqual(stream.from.distance(to:stream.to),365,accuracy:0.001)
    XCTAssertTrue(jet.enemies.filter{(401...403).contains($0.id)}.allSatisfy{$0.hp == 1000})
    XCTAssertLessThan(try XCTUnwrap(jet.enemies.first{$0.id == 404}).hp,1000)
    XCTAssertFalse(HaesolFlameStream.touches(jet.enemies[1],from:jet.player,to:jet.player,age:1))
    let (lens,marks) = try run("sunpin","starfall",6,[(65,0),(65,115),(65,145)])
    XCTAssertEqual(marks.first{$0.kind == "sunpin"}?.radius,130)
    XCTAssertLessThan(try XCTUnwrap(lens.enemies.first{$0.id == 401}).hp,1000)
    XCTAssertEqual(lens.enemies.first{$0.id == 402}?.hp,1000)
    let (_,miss) = try run("crescent",nil,1,[(260,0)])
    XCTAssertFalse(miss.contains{$0.kind == "crescent"})
    let (contact,_) = try run("crescent",nil,1,[(257,0)])
    XCTAssertLessThan(try XCTUnwrap(contact.enemies.first).hp,1000)
    XCTAssertEqual(HaesolBattle.orbitRadius(6,flame:true),135)
    XCTAssertEqual(HaesolBattle.orbitRadius(6,flame:false),108)
  }

  func testSingleAwakeningCanWaitAndIngredientIsRecognizable() throws {
    var run = try fixture(game(7, starter:"knife")) {
      $0["skills"] = ["knife":6]; $0["passives"] = ["focus":1]; $0["stones"] = 1
    }
    run.advance(seconds:0.05,moveX:0,moveY:0)
    XCTAssertEqual(run.cards.map(\.id), ["awaken.pursuit","hold"])
    run.choose("hold")
    run.advance(seconds:0.05,moveX:0,moveY:0)
    XCTAssertEqual(run.stones,1)
    XCTAssertTrue(run.cards.isEmpty)
    let silk = HaesolCardPresentation(.init(id:"silk",title:"마력 실",detail:"속박 연장"),in:run)
    XCTAssertTrue(silk.isIngredient)
    XCTAssertTrue(silk.connection?.contains("불실 매듭") == true)
    run = try fixture(run) { $0["battleLevel"] = 2; $0["passives"] = ["focus":1,"silk":1] }
    run.advance(seconds:0.05,moveX:0,moveY:0)
    run.choose("awaken.thread")
    XCTAssertEqual(run.awakenings["knife"], "thread")
    XCTAssertEqual(run.stones,0)
  }

  func testReachMatchesSkillCard() throws {
    for (skill,level,distance,hit) in [("draw",6,180.0,true),("orbit",1,100.0,false),("orbit",1,80.0,true)] {
      let base = game(7,starter:skill)
      var run = try fixture(base) {
        $0["skills"] = [skill:level]
        $0["enemies"] = [enemy(800,"wolf",base.player.offset(distance,0),hp:1000)]
        $0["nextSpawn"] = 100
      }
      run.advance(seconds:0.05,moveX:0,moveY:0)
      XCTAssertEqual(run.effects.contains { $0.kind == skill }, hit, skill)
      XCTAssertEqual(try XCTUnwrap(run.enemies.first { $0.id == 800 }).hp < 1000,hit,skill)
    }
  }

  func testVictorySurvivesFailedCommitAndRetreat() throws {
    var archive = HaesolArchive()
    archive.battle = try fixture(game()) { $0["elapsed"] = 600.0; $0["outcome"] = "won"; $0["paused"] = true }
    archive.runID = UUID()
    var failed = archive
    XCTAssertTrue(failed.settleBattle(won:true))
    var blocked = HaesolRepository(directory:URL(fileURLWithPath:#filePath))
    XCTAssertThrowsError(try blocked.store(failed))
    XCTAssertTrue(archive.settleBattle(won:false))
    XCTAssertEqual(archive.receipt?.won,true)
    XCTAssertTrue(archive.profile.cleared.contains(1))
    XCTAssertEqual(archive.profile.experience,125)
    XCTAssertFalse(archive.settleBattle(won:false))
    XCTAssertTrue(archive.prepareRetry())
    var random = SystemRandomNumberGenerator()
    XCTAssertTrue(archive.beginBattle(using:&random))
    XCTAssertEqual(archive.battle?.stageID,1)
    XCTAssertEqual(archive.battle?.elapsed,0)
  }

  func testGrowthHintUsesReplayPayout() throws {
    var profile = HaesolProfile()
    for stage in HaesolCampaign.stages.prefix(5) {
      XCTAssertNotNil(profile.settle(runID:UUID(),stage:stage,difficulty:0,victory:true,elapsed:600))
    }
    let hint = try XCTUnwrap(profile.requirement(for:HaesolCampaign.stages[5],difficulty:0))
    XCTAssertTrue(hint.contains("110") && hint.contains("117") && hint.contains("1회"))
    let reward = profile.settle(runID:UUID(),stage:HaesolCampaign.stages[4],difficulty:1,victory:true,elapsed:600,fieldCoins:10)
    XCTAssertEqual(reward?.experience,117)
    XCTAssertEqual(reward?.coins,49)
    XCTAssertTrue(profile.canEnter(HaesolCampaign.stages[5],difficulty:0))
  }

  func testTacticalChoicesAndNoLostAwakening() throws {
    var b = try fixture(game(7)) { state in state["xp"] = 50 }
    b.advance(seconds:0.1,moveX:0,moveY:0)
    XCTAssertEqual(b.rerollsLeft,2)
    XCTAssertEqual(game(6).rerollsLeft,3)
    for left in [1,0] {
      let old = Set(b.cards.map(\.id))
      b.reroll()
      XCTAssertNotEqual(Set(b.cards.map(\.id)),old)
      XCTAssertEqual(b.rerollsLeft,left)
      XCTAssertEqual(b.xp,50)
    }
    let cards = b.cards
    b.reroll()
    XCTAssertEqual(b.cards,cards)
    XCTAssertEqual(b.upgradePreview("orbit"),"기본 위력 22.5 · 반경 77")
    var full = try fixture(game(7)) {
      $0["skills"] = ["draw":6,"knife":6,"smash":6,"orbit":6]
      $0["passives"] = ["focus":3,"afterimage":3,"resonance":3,"silk":3]
      $0["xp"] = 15
    }
    full.advance(seconds:0.05,moveX:0,moveY:0)
    XCTAssertTrue(full.canAutoGrow)
    full.setAutoGrowth(true)
    XCTAssertEqual(full.battleLevel,2)
    full.advance(seconds:0.05,moveX:0,moveY:0)
    XCTAssertTrue(full.cards.isEmpty)
    XCTAssertGreaterThan(full.battleLevel,2)
    var awakened = try fixture(full) { $0["stones"] = 1 }
    awakened.advance(seconds:0.05,moveX:0,moveY:0)
    XCTAssertTrue(awakened.cards.contains { $0.id == "awaken.echo" })
    XCTAssertFalse(awakened.canReroll)
    XCTAssertFalse(awakened.canAutoGrow)
    let lastSlot = try fixture(game(7)) { $0["passives"] = ["silk":1,"resonance":1,"brace":1] }
    XCTAssertNotNil(lastSlot.slotWarning("focus"))
    XCTAssertNil(lastSlot.slotWarning("afterimage"))
  }

  func testDamageIsCappedAtRemainingHealthAndStageRecordsSurvive() throws {
    let base = game()
    var b = try fixture(base) {
      $0["nextSpawn"] = 2000
      $0["enemies"] = [enemy(800,"wolf",base.player.offset(90,0),hp:1)]
    }
    b.advance(seconds:0.1,moveX:0,moveY:0)
    XCTAssertEqual(b.runReport?.dealt["발도"],1)
    var save = HaesolArchive()
    save.battle = b
    save.runID = UUID()
    XCTAssertTrue(save.settleBattle(won:false))
    XCTAssertFalse(save.settleBattle(won:false))
    save = try JSONDecoder().decode(HaesolArchive.self,from:JSONEncoder().encode(save))
    XCTAssertEqual(save.record(1,0)?.damage,1)
    XCTAssertNil(save.record(1,1))
    XCTAssertNil(save.record(1,0)?.leastTakenOnWin)
    XCTAssertTrue(save.prepareRetry())
    save.briefingStage = nil
    save.battle = game()
    save.runID = UUID()
    XCTAssertTrue(save.settleBattle(won:false))
    XCTAssertEqual(save.receipt?.previous?.total,1)
    XCTAssertEqual(save.record(1,0)?.prior?.total,1)
    XCTAssertEqual(save.record(1,0)?.damage,1)
  }

  func testCurseExpiresOnceAndFinalSweepCollectsLoot() throws {
    let base = game()
    var run = try fixture(base) { state in
      state["nextSpawn"] = 1000
      var tactics = state["tactics"] as! [String:Any]
      tactics["landmark"] = ["kind":"curse","expires":40,"point":["x":base.player.x,"y":base.player.y]]
      state["tactics"] = tactics
    }
    run.advance(seconds:0.1,moveX:0,moveY:0)
    XCTAssertEqual(run.cards.map(\.id),["curse.skip","curse.open"])
    var skip = run
    skip.choose("curse.skip")
    XCTAssertFalse(skip.cursed)
    XCTAssertEqual(run.cards.map { HaesolCardPresentation($0,in:run).kind }, [.skip,.risk])
    run.choose("curse.open")
    XCTAssertTrue(run.cursed)
    run.setPaused(true)
    run.advance(seconds:0.25,moveX:0,moveY:0)
    XCTAssertTrue(run.cursed)
    run.setPaused(false)
    for _ in 0..<125 { run.advance(seconds:0.25,moveX:0,moveY:0) }
    XCTAssertFalse(run.cursed)
    XCTAssertEqual(run.stones,1)
    XCTAssertEqual(run.salvageCollected,12)
    var end = try fixture(base) {
      $0["elapsed"] = 599.97
      $0["nextSpawn"] = 2000
      $0["targetDefeated"] = true
      $0["drops"] = [["id":500,"position":["x":30,"y":30],"value":5,"coins":9]]
    }
    XCTAssertTrue(end.collapsing)
    end.advance(seconds:0.1,moveX:0,moveY:0)
    XCTAssertEqual(end.outcome,"won")
    XCTAssertEqual(end.salvageCollected,9)
    XCTAssertEqual(end.xp,5)
    XCTAssertTrue(end.drops.isEmpty)
  }

  func testRecoveryBossHealthAndTrainingBarrier() throws {
    try checkRecoveryAndBoss(continued: false)
    try checkRecoveryAndBoss(continued: true)
    try checkTrainingBarrier()
  }

  private func checkRecoveryAndBoss(continued: Bool) throws {
    for (stage, old, current) in [(1,6.0,4.0),(6,4.0,3.5),(7,3.0,2.75),(24,3.0,2.75),(25,2.5,2.25),(36,2.5,2.25)] {
      let amount = continued ? old : current
      var b = try fixture(game(stage)) {
        if continued { $0.removeValue(forKey: "combatRevision") }
        $0["hp"] = 40.0
        $0["xp"] = 3
        $0["nextSpawn"] = 2000
      }
      b.advance(seconds:0.1,moveX:0,moveY:0)
      let card = try XCTUnwrap(b.cards.first { HaesolBattle.skillIDs.contains($0.id) || HaesolBattle.passiveIDs.contains($0.id) })
      b.choose(card.id)
      XCTAssertEqual(b.hp,40 + amount,accuracy:0.001)
    }
    for (stage,old,current) in [(1,2179.0,6864.0),(6,6804.0,16670.0),(13,6818.0,14660.0),
                                (25,9472.0,20365.0),(35,9907.0,21302.0),(36,16713.0,40947.0)] {
      let expected = continued ? old : current
      let base = game(stage)
      var b = try fixture(base) { s in
        if continued { s.removeValue(forKey: "combatRevision") }
        s["elapsed"] = base.duration - 60
        s["eliteCount"] = 6
        var wave = s["invasion"] as! [String:Any]
        wave["midbossCount"] = 2
        s["invasion"] = wave
        s["nextSkill"] = ["draw":2000]
      }
      b.advance(seconds:0.05,moveX:0,moveY:0)
      let boss = try XCTUnwrap(b.enemies.first { $0.kind == "boss" })
      XCTAssertEqual(boss.maxHP,expected,accuracy:1.1)
      XCTAssertEqual(try XCTUnwrap(boss.pulseAt),base.duration - 60 + (continued ? 5 : 2.5),accuracy:0.06)
    }
  }

  func testPressureAndBraceStayWithSavedBattle() throws {
    for continued in [true, false] {
      for (time, multiplier) in [(0.0,1.06),(300.0,1.17),(540.0,1.28)] {
        let battle = try fixture(game()) { state in
          if continued { state.removeValue(forKey: "combatRevision") }
          state["elapsed"] = time
          state["passives"] = ["brace": 2]
        }
        let resumed = try JSONDecoder().decode(HaesolBattle.self, from: encoded(battle))
        XCTAssertEqual(resumed.damageReduction, continued ? 0.24 : 0.18, accuracy: 0.001)
        XCTAssertEqual(resumed.enemyHealthFactor("scout"), continued ? 1 : multiplier, accuracy: 0.001)
        XCTAssertEqual(resumed.enemyHealthFactor("elite"), continued ? 1 : 1.8)
        XCTAssertEqual(resumed.enemyHealthFactor("midboss"), continued ? 1 : 2.8)
      }
    }
  }

  private func checkTrainingBarrier() throws {
    for (stage,power,speed,barrier) in [(12,0,0,0),(13,0,0,24),(13,2,2,0),(25,0,0,36),(25,1,0,28),(25,0,1,32),(36,3,3,0)] {
      let base = game(stage)
      var b = try fixture(base) {
        $0["training"] = power
        $0["speedTraining"] = speed
        $0["nextSpawn"] = 2000
        $0["nextAlly"] = 2000
        $0["enemies"] = [enemy(800,"boss",base.player.offset(95,0),hp:500)]
      }
      b.advance(seconds:0.05,moveX:0,moveY:0)
      XCTAssertEqual(b.bossBarrier,barrier)
      let dealt = 500 - (try XCTUnwrap(b.enemies.first)).hp
      XCTAssertEqual(dealt,(17 + b.strikeBonus) * Double(100-barrier)/100,accuracy:0.001)
    }
  }

  private func bossEncounter(stage:Int, kind:String, distance:Double, attackAt:Double) throws -> HaesolBattle {
    let base = game(stage)
    var foe = enemy(880,kind,base.player.offset(-distance,0),hp:10000)
    foe["speciesID"] = HaesolSpecies.select(stage:stage,kind:kind,roll:0,wave:1).index
    foe["radius"] = kind == "boss" ? 34 : 29
    foe["attackAt"] = attackAt
    foe["pulseAt"] = 5
    return try fixture(base) { state in
      state["enemies"] = [foe]; state["skills"] = [String:Int]()
      state["stations"] = []; state["fieldDevices"] = []; state["terrain"] = []
      state["nextSpawn"] = 2000; state["nextAlly"] = 2000
    }
  }

  func testBossApproachesDifferAndCommittedRushCanBeSidestepped() throws {
    var flank = try bossEncounter(stage:1,kind:"boss",distance:145,attackAt:0.6)
    let initial = flank.enemies[0].position
    for _ in 0..<2 { flank.advance(seconds:0.25,moveX:0,moveY:0) }
    XCTAssertGreaterThan(abs(flank.enemies[0].position.y-initial.y),23)
    flank.advance(seconds:0.25,moveX:0,moveY:0)
    let target = try XCTUnwrap(flank.enemies[0].warningTarget)
    var still = flank
    flank.advance(seconds:0.25,moveX:0,moveY:1)
    XCTAssertEqual(flank.enemies[0].warningTarget,target)
    for _ in 0..<9 {
      still.advance(seconds:0.25,moveX:0,moveY:0)
      flank.advance(seconds:0.25,moveX:0,moveY:1)
    }
    XCTAssertLessThan(still.hp,still.maxHP)
    XCTAssertEqual(flank.hp,flank.maxHP)
  }

  func testBreakerCommitsToItsGroundAndLeavesRecoveryWindow() throws {
    var run = try bossEncounter(stage:1,kind:"midboss",distance:90,attackAt:0)
    run.advance(seconds:0.1,moveX:0,moveY:0)
    let center = run.enemies[0].position
    let warning = try XCTUnwrap(run.effects.first { $0.kind == "dangerZone" })
    XCTAssertEqual(warning.to,center)
    var still = run
    for _ in 0..<7 {
      run.advance(seconds:0.25,moveX:1,moveY:0)
      still.advance(seconds:0.25,moveX:0,moveY:0)
    }
    XCTAssertEqual(run.enemies[0].position,center)
    XCTAssertEqual(still.maxHP-still.hp,14,accuracy:0.001)
    XCTAssertEqual(run.hp,run.maxHP)
  }

  func testCasterRetreatsThenLocksAnEvadeableFanAcrossResume() throws {
    var run = try bossEncounter(stage:4,kind:"boss",distance:110,attackAt:0.6)
    let origin = run.enemies[0].position
    for _ in 0..<3 { run.advance(seconds:0.25,moveX:0,moveY:0) }
    let caster = run.enemies[0]
    XCTAssertLessThan(caster.position.x,origin.x-20)
    XCTAssertEqual(caster.bossCastTarget,run.player)
    XCTAssertNil(HaesolRushWarning(enemy:caster,time:run.elapsed,reduced:false))
    XCTAssertFalse(HaesolCombatVisual.enemyCues(caster,time:run.elapsed,reduced:false).isEmpty)
    run.setPaused(true)
    run = try JSONDecoder().decode(HaesolBattle.self,from:encoded(run))
    run.advance(seconds:0.25,moveX:1,moveY:0)
    XCTAssertEqual(run.enemies[0].bossCastTarget,caster.bossCastTarget)
    run.setPaused(false)
    var still = run
    for _ in 0..<4 {
      run.advance(seconds:0.25,moveX:0,moveY:1)
      still.advance(seconds:0.25,moveX:0,moveY:0)
    }
    let shots = run.effects.filter { $0.kind == "hostileBolt" }
    XCTAssertEqual(shots.count,3)
    XCTAssertEqual(Set(shots.map { $0.to.y }).count,3)
    for _ in 0..<6 {
      run.advance(seconds:0.25,moveX:0,moveY:1)
      still.advance(seconds:0.25,moveX:0,moveY:0)
    }
    XCTAssertEqual(run.hp,run.maxHP)
    XCTAssertLessThan(still.hp,still.maxHP)
  }

  func testLateBossWarningsLockPositionsAndCancelOnDeath() throws {
    func encounter(_ stage: Int, weak: Bool) throws -> HaesolBattle {
      let base = game(stage)
      var foe = enemy(880,"boss",base.player.offset(-320,0),hp:10000)
      foe["pulseAt"] = 0.01
      if weak { foe["hp"] = 4100 }
      var b = try fixture(base) {
        $0["nextSpawn"] = 2000
        $0["enemies"] = [foe]
        $0["nextSkill"] = ["draw":2000]
      }
      b.advance(seconds:0.06,moveX:0,moveY:0)
      return b
    }
    for stage in [18,19,24,25,31] {
      var b = try encounter(stage,weak:true)
      let zones = b.effects.filter { $0.kind == "dangerZone" }
      XCTAssertEqual(zones.count,stage < 19 ? 1 : 3)
      if stage >= 19 {
        let p = try XCTUnwrap(zones.last).to
        XCTAssertEqual(abs(p.x-b.player.x),stage >= 31 ? 122 : 0,accuracy:0.001)
      }
      let origin = b.player
      b.setPaused(true)
      b = try JSONDecoder().decode(HaesolBattle.self,from:encoded(b))
      b.advance(seconds:0.25,moveX:1,moveY:1)
      XCTAssertEqual(b.player,origin)
      b.setPaused(false)
      for _ in 0..<4 { b.advance(seconds:0.25,moveX:stage < 31 ? 1:0,moveY:stage < 31 ? 0:1) }
      XCTAssertEqual(b.effects.first { $0.kind == "dangerZone" }?.to,origin)
      b.advance(seconds:0.25,moveX:0,moveY:0)
      XCTAssertEqual(b.hp,b.maxHP)
      XCTAssertEqual(b.effects.filter { $0.kind == "dangerZone" }.count,stage >= 25 ? 1:0)
    }
    var still = try encounter(35,weak:true)
    for _ in 0..<5 { still.advance(seconds:0.25,moveX:0,moveY:0) }
    XCTAssertEqual(still.maxHP-still.hp,14,accuracy:0.001)
    let base = try encounter(35,weak:true)
    var b = try fixture(base) {
      $0["nextSkill"] = ["draw":0]
      $0["enemies"] = [enemy(880,"boss",base.player.offset(80,0),hp:1)]
    }
    for _ in 0..<12 { b.advance(seconds:0.25,moveX:0,moveY:0) }
    XCTAssertTrue(b.isFinalTargetDefeated)
    XCTAssertFalse(b.effects.contains { $0.kind == "dangerZone" || $0.kind == "eruption" })
    XCTAssertEqual(b.hp,b.maxHP)
  }

  private func signatureEncounter(species:Int, kind:String = "boss", ultimate:Bool = false) throws -> HaesolBattle {
    let base = game()
    var foe = enemy(880,kind,base.player.offset(-120,0),hp:10000)
    foe["speciesID"] = species; foe["pulseAt"] = 0; foe["bossNextUltimate"] = ultimate
    return try fixture(base) { state in
      state["enemies"] = [foe]; state["skills"] = [String:Int]()
      state["stations"] = []; state["fieldDevices"] = []; state["terrain"] = []
      state["nextSpawn"] = 2000; state["nextAlly"] = 2000
    }
  }

  func testEverySpawnableBossPlaysItsOwnTelegraphsBeforeEveryImpact() throws {
    var roster: [Int:String] = [:]
    for stage in 1...36 {
      for kind in ["midboss","boss"] {
        for wave in 1...2 { roster[HaesolSpecies.select(stage:stage,kind:kind,roll:0,wave:wave).index] = kind }
      }
    }
    XCTAssertEqual(roster.count,22)
    for (species,kind) in roster {
      let kit = try XCTUnwrap(HaesolBossArsenal.loadout(speciesID:species))
      for ultimate in [false,true] {
        var b = try signatureEncounter(species:species,kind:kind,ultimate:ultimate)
        let technique = ultimate ? kit.ultimate : kit.normal
        let zones = technique.blasts(origin:b.enemies[0].position,target:b.player)
        var warned = [Int:Double](), hit = Set<Int>(), eventIDs = Set<Int>()
        for _ in 0..<100 {
          b.advance(seconds:1.0/30,moveX:0,moveY:0)
          for visual in b.effects where visual.bossSpeciesID == species && eventIDs.insert(visual.id).inserted {
            XCTAssertEqual(visual.bossUltimate,ultimate)
            let beat = try XCTUnwrap(visual.bossBeat)
            XCTAssertEqual(visual.to,zones[beat].center)
            XCTAssertEqual(visual.radius,zones[beat].radius)
            XCTAssertEqual(visual.bossInnerRadius,zones[beat].innerRadius)
            if visual.kind == "bossTell" {
              XCTAssertNil(warned.updateValue(b.elapsed,forKey:beat))
              XCTAssertEqual(b.announcement,(ultimate ? "필살기 · " : "보스 기술 · ") + technique.name)
            } else {
              XCTAssertEqual(visual.kind,"bossImpact")
              let start = try XCTUnwrap(warned[beat])
              XCTAssertGreaterThanOrEqual(b.elapsed-start,technique.windup-1.0/30-1e-7)
              XCTAssertTrue(hit.insert(beat).inserted)
            }
          }
        }
        XCTAssertEqual(hit,Set(zones.indices),technique.name)
        XCTAssertEqual(b.enemies[0].bossNextUltimate,!ultimate)
      }
    }
  }

  func testBossRingCenterIsSafeAndDelayedHitsSurvivePauseButCancelOnKill() throws {
    var start = try signatureEncounter(species:47,ultimate:true)
    start.advance(seconds:0.1,moveX:0,moveY:0)
    let tell = try XCTUnwrap(start.effects.first { $0.kind == "bossTell" })
    XCTAssertEqual(tell.to,start.player)
    XCTAssertGreaterThan(try XCTUnwrap(tell.bossInnerRadius),0)
    var rim = try fixture(start) { state in
      let radius = (tell.radius + (tell.bossInnerRadius ?? 0))/2
      state["player"] = ["x":tell.to.x+radius,"y":tell.to.y]
    }
    start.setPaused(true)
    var safe = try JSONDecoder().decode(HaesolBattle.self,from:encoded(start))
    safe.advance(seconds:0.25,moveX:1,moveY:0)
    XCTAssertEqual(safe.elapsed,start.elapsed)
    safe.setPaused(false)
    for _ in 0..<6 {
      safe.advance(seconds:0.25,moveX:0,moveY:0)
      rim.advance(seconds:0.25,moveX:0,moveY:0)
    }
    XCTAssertEqual(safe.hp,safe.maxHP)
    XCTAssertLessThan(rim.hp,rim.maxHP)
    var finish = try fixture(start) { state in
      state["paused"] = false
      var foes = state["enemies"] as! [[String:Any]]
      foes[0]["hp"] = 1; foes[0]["position"] = ["x":tell.to.x+45,"y":tell.to.y]
      state["enemies"] = foes; state["skills"] = ["draw":1]; state["nextSkill"] = ["draw":0]
    }
    for _ in 0..<14 {
      finish.advance(seconds:0.25,moveX:0,moveY:0)
      XCTAssertFalse(finish.effects.contains { $0.bossSpeciesID == 47 })
    }
    XCTAssertTrue(finish.isFinalTargetDefeated)
    XCTAssertEqual(finish.hp,finish.maxHP)
  }
  func testTimedOfficersAndExclusiveDrops() throws {
    for (stage, second, kind) in [(1,90,"elite"), (1,270,"midboss"), (1,540,"boss"),
                                   (6,585,"midboss"), (6,840,"boss")] {
      var b = try fixture(game(stage)) { state in
        state["elapsed"] = second
        state["nextSpawn"] = second
        state["nextSkill"] = ["draw": 2000]
        state["eliteCount"] = second == 90 ? 0 : 4
        var wave = state["invasion"] as! [String: Any]
        wave["midbossCount"] = second <= 270 ? 0 : 1
        state["invasion"] = wave
      }
      b.advance(seconds: 0.1, moveX: 0, moveY: 0)
      let officer = try XCTUnwrap(b.enemies.first { $0.kind == kind })
      XCTAssertNotNil(officer.species)
      let resumed = try JSONDecoder().decode(HaesolBattle.self, from: encoded(b))
      XCTAssertEqual(resumed.enemies.filter { $0.kind == kind }.count, 1)
      XCTAssertEqual(resumed.enemies.first { $0.kind == kind }?.speciesID, officer.speciesID)
    }
    let base = game()
    for (kind, prior) in [("elite",0), ("elite",1), ("midboss",2), ("wolf",0)] {
      var battle = try fixture(base) { state in
        state["nextSpawn"] = 2000
        state["eliteKills"] = prior
        state["enemies"] = [enemy(900,kind,base.player.offset(100,0),hp:1)]
      }
      battle.advance(seconds: 1.0/30, moveX: 0, moveY: 0)
      XCTAssertEqual(battle.kills, 1)
      let loot = battle.prizes.map(\.kind)
      XCTAssertEqual(loot.contains(.stone), kind == "elite" && prior > 0)
      XCTAssertEqual(loot.contains(.vault), kind == "midboss")
      XCTAssertEqual(loot.contains(.fury) || loot.contains(.revive), kind == "elite")
      for _ in 0..<18 { battle.advance(seconds: 1.0/30, moveX: 0, moveY: 0) }
      XCTAssertTrue(battle.prizes.isEmpty)
      XCTAssertEqual(battle.stones, prior > 0 ? 1 : 0)
      if kind == "midboss" { XCTAssertGreaterThanOrEqual(battle.salvageCollected, 10) }
    }
  }

  func testPassingHordeTurnsTowardHunterWhileOneFlankKeepsItsLane() throws {
    let base = game(18), hunter = base.player
    var battle = try fixture(base) { state in
      state["elapsed"] = 720
      for key in ["nextFront", "nextCrossing", "nextSpawn", "nextAlly"] { state[key] = 2000 }
      state["terrain"] = []
      state["nextSkill"] = ["draw": 2000]
      // 해솔이 통과 대열의 오른쪽에서 왼쪽으로 빠진 직후를 재현한다.
      state["enemies"] = (0..<12).map { index -> [String: Any] in
        let p = hunter.offset(150 + Double(index % 3) * 8, Double(index - 6) * 9)
        var foe = enemy(600 + index, "wolf", p, hp: 500)
        foe["crossingExit"] = ["x": p.x + 380, "y": p.y + 20]
        foe["crossingDeadline"] = 732
        return foe
      }
    }
    let initial = Dictionary(uniqueKeysWithValues: battle.enemies.map { ($0.id, $0.position.distance(to: hunter)) })
    for _ in 0..<36 { battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    let closed = battle.enemies.filter { initial[$0.id]! - $0.position.distance(to: hunter) > 60 }
    let flanking = battle.enemies.filter { $0.position.x - hunter.x > 215 }
    XCTAssertGreaterThanOrEqual(closed.count, 8, "해솔이 지나간 뒤에도 대다수가 예전 출구만 좇는다")
    XCTAssertGreaterThanOrEqual(flanking.count, 2, "일부는 옆을 가로질러 회피할 틈을 만든다")
  }

  func testFireKnotBindsNearbyEnemiesAndRestoresFourBurnTicksWithoutStacking() throws {
    let base = game(18, starter: "knife"), p = base.player
    var b = try fixture(base) { state in
      state["terrain"] = []; state["nextSpawn"] = 2000; state["nextAlly"] = 2000
      state["nextSkill"] = ["knife": 2000]
      let offsets = [(110,0),(160,58),(70,-68),(115,75),(445,0)]
      state["enemies"] = offsets.enumerated().map { index, xy in
        enemy(700 + index, "wolf", p.offset(Double(xy.0), Double(xy.1)), hp: 500)
      }
      state["delayed"] = [0.015, 0.21].map { due -> [String:Any] in
        ["kind":"knifeImpact","start":["x":p.x,"y":p.y],"end":["x":p.x+110,"y":p.y],
         "due":due,"damage":10,"radius":14,"targetID":700,"knifeForm":"thread"]
      }
    }
    let first = b.advance(seconds: 1.0/30, moveX: 0, moveY: 0)
    let bound = Set(first.filter { $0.kind == "thread" }.compactMap(\.targetID))
    XCTAssertEqual(bound, Set(700...703))
    let feet = Dictionary(uniqueKeysWithValues: b.enemies.map { ($0.id,$0.position) })
    var burns = [Int:Int]()
    for tick in 0..<36 {
      if tick == 12 {
        b.setPaused(true)
        let frozen = try encoded(b)
        XCTAssertTrue(b.advance(seconds: 0.2, moveX: 0, moveY: 0).isEmpty)
        XCTAssertEqual(try encoded(b), frozen)
        b = try JSONDecoder().decode(HaesolBattle.self, from: frozen)
        b.setPaused(false)
      }
      let events = b.advance(seconds: 1.0/30, moveX: 0, moveY: 0)
      XCTAssertFalse(events.contains { $0.kind == "thread" }, "포획 중 다시 맞아도 매듭을 중첩하지 않는다")
      for event in events where event.kind == "threadBurn" {
        burns[try XCTUnwrap(event.targetID), default: 0] += 1
      }
    }
    for foe in b.enemies where bound.contains(foe.id) {
      XCTAssertEqual(burns[foe.id], 4)
      XCTAssertEqual(foe.position, feet[foe.id])
      XCTAssertLessThan(foe.hp, 490)
    }
    XCTAssertNil(burns[704])
    XCTAssertEqual(b.enemies.first { $0.id == 704 }?.hp, 500)
  }

  func testFireballTravelsBeforeImpactAndFanChecksTargetsOnEachPulse() throws {
    let base = game(1, starter:"crescent")
    let p = base.player
    var battle = try fixture(base) { d in
      d["nextSpawn"] = 100; d["terrain"] = []; d["skills"] = ["crescent":4]
      d["awakenings"] = ["crescent":"crosswind"]
      d["enemies"] = [(140.0,0.0),(195.0,48.0),(-200.0,0.0)].enumerated().map { i,xy in
        var e = enemy(601+i,"guard",p.offset(xy.0,xy.1),hp:500)
        e["stunnedUntil"] = 100
        return e
      }
    }
    var impacts = [Int:Int]()
    for tick in 0..<31 {
      let events = battle.advance(seconds:1.0/30,moveX:0,moveY:0)
      if tick == 0 {
        XCTAssertTrue(events.contains { $0.kind == "crescent" })
        XCTAssertEqual(battle.enemies.map(\.hp),[500,500,500])
      }
      for hit in events where hit.kind == "hit" {
        if let target = hit.targetID { impacts[target, default:0] += 1 }
      }
      if tick == 3 { battle = try JSONDecoder().decode(HaesolBattle.self,from:encoded(battle)) }
    }
    XCTAssertEqual(impacts,[601:4,602:3])
    XCTAssertEqual(battle.enemies.last?.hp,500)
  }

  func testFirstStoryUnlockAndOldRunRestoreChooseActualSwordArt() throws {
    let firstSix = game(6)
    XCTAssertFalse(firstSix.hasFlame)
    XCTAssertTrue(game(7).hasFlame)
    var retry = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw"], startingSkill: "draw",
                             training: 0, seed: 1, hasFlame: true)
    let p = retry.player
    retry = try fixture(retry) { d in
      d["nextSpawn"] = 100
      d["enemies"] = [enemy(891, "wolf", p.offset(42,0), hp: 100)]
    }
    retry.advance(seconds: 0.1, moveX: 0, moveY: 0)
    XCTAssertEqual(retry.effects.first { $0.kind == "draw" }?.flame, true)
    var legacy = try fixture(retry) { d in
      d.removeValue(forKey: "learnedFlame")
      var effects = d["effects"] as! [[String: Any]]
      for i in effects.indices { effects[i].removeValue(forKey: "flame") }
      d["effects"] = effects
    }
    legacy.restoreFlame(unlocked: false)
    XCTAssertFalse(legacy.hasFlame)
    XCTAssertEqual(legacy.effects.first { $0.kind == "draw" }?.flame, false)
    var oldReplay = try fixture(retry) { $0.removeValue(forKey: "learnedFlame") }
    oldReplay.restoreFlame(unlocked: true)
    XCTAssertTrue(oldReplay.hasFlame)
    XCTAssertTrue(try JSONDecoder().decode(HaesolBattle.self, from: encoded(oldReplay)).hasFlame)
  }

  func testSustainedFlamethrowerReplacesTheOrbPushesTargetsAndLeavesFlanksClear() throws {
    let base = game(19, starter: "crescent"), p = base.player
    var battle = try fixture(base) { d in
      d["nextSpawn"] = 2000; d["nextAlly"] = 2000; d["terrain"] = []
      d["skills"] = ["crescent":4]; d["awakenings"] = ["crescent":"crosswind"]
      d["enemies"] = [(80.0, 0.0), (348, 92), (90, 75), (389, 0), (-160, 0)].enumerated().map { i, offset in
        var e = enemy(600+i, "guard", p.offset(offset.0,offset.1), hp: 800)
        e["stunnedUntil"] = 100; return e
      }
    }
    var distantHits: [Double] = []
    var wave: HaesolHit?
    var visited = Set<String>()
    for tick in 0..<35 {
      let events = battle.advance(seconds: 1.0/30, moveX: 0, moveY: 0)
      visited.formUnion(events.map(\.kind))
      if let e = events.first(where: { $0.kind == "crosswind" }) { wave = e }
      if events.contains(where: { $0.kind == "hit" && $0.targetID == 601 }) { distantHits.append(battle.elapsed) }
      if tick == 13 { battle = try JSONDecoder().decode(HaesolBattle.self, from: encoded(battle)) }
    }
    let e = try XCTUnwrap(wave)
    XCTAssertEqual(e.from.distance(to:e.to), HaesolFlameWave.reach, accuracy: 0.001)
    XCTAssertEqual(e.flame, true)
    XCTAssertFalse(visited.contains("crescent") || visited.contains("solarReturn"))
    XCTAssertGreaterThanOrEqual(distantHits.count, 2)
    XCTAssertGreaterThan(distantHits.first ?? 0, 0.28)
    XCTAssertGreaterThan(try XCTUnwrap(battle.enemies.first { $0.id == 600 }).position.x,p.x+95)
    for id in [602,603,604] { XCTAssertEqual(battle.enemies.first { $0.id == id }?.hp, 800) }
  }

  func testWispRanksPlaceActualSavedLuresAndDetonateAtEverySite() throws {
    let base = game(17,starter:"lure")
    for rank in 1...4 {
      var b = try fixture(base) { d in
        d["nextSpawn"] = 300; d["nextAlly"] = 300; d["terrain"] = []; d["skills"] = ["lure":rank]
      }
      let starts = b.advance(seconds:1.0/30,moveX:0,moveY:0).filter { $0.kind == "lure" }.map(\.to)
      XCTAssertEqual(starts.count,rank)
      b = try JSONDecoder().decode(HaesolBattle.self,from:encoded(b))
      for p in starts { XCTAssertEqual(b.lureTarget(for:p),p) }
      var bursts: [HaesolPoint] = []
      for _ in 0..<120 { bursts += b.advance(seconds:1.0/30,moveX:0,moveY:0).filter { $0.kind == "lureBurst" }.map(\.to) }
      XCTAssertEqual(bursts.count,starts.count)
      XCTAssertTrue(zip(bursts,starts).allSatisfy { $0.distance(to:$1)>5 })
      XCTAssertNil(b.lureTarget(for:base.player))
    }
  }

  func testFourWispSaveFinishesThenSummonsExactlyTenWithFastTraining() throws {
    var b=try fixture(game(19,starter:"lure")) {
      $0["skills"]=["lure":4];$0["terrain"]=[];$0["nextSpawn"]=100;$0["nextAlly"]=100
      $0["speedTraining"]=18
    }
    b.advance(seconds:1.0/30,moveX:0,moveY:0)
    XCTAssertEqual(b.effects.filter{$0.kind=="lure"}.count,4)
    b=try fixture(b) {
      $0["awakenings"]=["lure":"snare"];$0["nextSkill"]=["lure":0]
    }
    b.restoreFlame(unlocked:true)
    var seenTen=false, maxSeen=0
    for frame in 0..<241 {
      b.advance(seconds:1.0/30,moveX:0,moveY:0)
      let count=b.effects.filter{$0.kind=="lure"}.count
      maxSeen=max(maxSeen,count);if count==10 { seenTen=true }
      if frame==28 { b=try JSONDecoder().decode(HaesolBattle.self,from:encoded(b)) }
    }
    XCTAssertTrue(seenTen);XCTAssertEqual(maxSeen,10)
  }

  func testStreamKeepsWardAndHitLaneAtTheCastPositionWhileCasterMoves() throws {
    let base = game(19,starter:"crescent"), p = base.player
    var b = try fixture(base) { d in
      d["nextSpawn"] = 300; d["nextAlly"] = 300; d["terrain"] = []
      d["skills"] = ["crescent":4]; d["awakenings"] = ["crescent":"crosswind"]
      d["enemies"] = [(65.0,0.0),(160,119)].enumerated().map { i,offset in
        var foe = enemy(250+i,"guard",p.offset(offset.0,offset.1),hp:1000)
        foe["stunnedUntil"] = 100; return foe
      }
    }
    b.advance(seconds:1.0/30,moveX:0,moveY:0)
    let event = try XCTUnwrap(b.effects.first { $0.kind == "crosswind" })
    var visual = try XCTUnwrap(HaesolCombatVisual(event:event,technique:nil))
    let before = try XCTUnwrap(visual.sample(progress:0.51,reduced:false).first)
    for tick in 0..<23 {
      b.advance(seconds:1.0/30,moveX:0,moveY:1)
      if tick == 8 { XCTAssertEqual(b.enemies[1].hp,1000) }
      let moved = try XCTUnwrap(b.effects.first { $0.id == event.id })
      XCTAssertEqual(moved.from,p)
      XCTAssertEqual(moved.to.y,p.y,accuracy:0.0001)
      XCTAssertEqual(moved.to.x-moved.from.x,HaesolFlameStream.reach,accuracy:0.0001)
      visual.updatePath(from:moved.from,to:moved.to)
    }
    let after = try XCTUnwrap(visual.sample(progress:0.51,reduced:false).first)
    XCTAssertGreaterThan(b.player.y-p.y,60)
    XCTAssertEqual(after.y,before.y,accuracy:0.0001)
    XCTAssertEqual(after.sheet,30)
    XCTAssertEqual(b.enemies[1].hp,1000)
    XCTAssertEqual(b.enemies[1].position.x,p.x+160)
  }

  func testFreeFlyingWispsFireAtRangeBeforeTheirFinalBurstAndNetsCatchEnemies() throws {
    let base=game(17,starter:"lure"), p=base.player
    for net in [false,true] {
      var b=try fixture(base) { d in
        d["nextSpawn"]=300;d["nextAlly"]=300;d["terrain"]=[];d["skills"]=["lure":2]
        if net { d["awakenings"]=["lure":"snare"] }
        var e=enemy(480,"guard",p.offset(76,0),hp:2000);e["stunnedUntil"]=100;d["enemies"]=[e]
      }
      let spawned=b.advance(seconds:1.0/30,moveX:0,moveY:0).filter{$0.kind=="lure"}
      var shots=[HaesolHit](), impacts=[HaesolHit]()
      for frame in 0..<46 {
        let events=b.advance(seconds:1.0/30,moveX:0,moveY:0)
        shots += events.filter{$0.kind=="wispBolt"}
        impacts += events.filter{ $0.kind == (net ? "snare" : "wispImpact") }
        if frame==12 { b=try JSONDecoder().decode(HaesolBattle.self,from:encoded(b)) }
      }
      XCTAssertEqual(spawned.count,net ? 10 : 2);XCTAssertGreaterThanOrEqual(shots.count,2)
      if net { XCTAssertTrue(impacts.allSatisfy{$0.radius==108}) }
      XCTAssertTrue(shots.allSatisfy{$0.from.distance(to:$0.to)>0})
      XCTAssertFalse(impacts.isEmpty);XCTAssertLessThan(b.enemies[0].hp,2000)
      let moving=b.effects.filter{$0.kind=="lure"}
      XCTAssertTrue(moving.allSatisfy{$0.from != $0.to})
      XCTAssertTrue(zip(moving,spawned).allSatisfy{$0.to.distance(to:$1.to)>20})
    }
  }

  func testDrawMakesThreeOverlappingCutsAndMeteorsGrowAtEveryRank() throws {
    let base=game(19)
    var b=try fixture(base) { d in
      d["nextSpawn"]=300; d["terrain"]=[];d["skills"]=["draw":4];d["awakenings"]=["draw":"echo"]
      var e=enemy(680,"guard",base.player.offset(71,0),hp:2000);e["stunnedUntil"]=100;d["enemies"]=[e]
    }
    var slashes=[HaesolHit](), tripleFrames=0, hits=0
    for _ in 0..<16 {
      let events = b.advance(seconds:1.0/30,moveX:0,moveY:0)
      slashes += events.filter{$0.kind=="echo"}
      hits += events.filter{$0.kind=="hit" && $0.targetID==680}.count
      if b.effects.filter({$0.kind=="echo"}).count == 3 { tripleFrames += 1 }
    }
    XCTAssertEqual(slashes.count,3)
    XCTAssertGreaterThanOrEqual(tripleFrames,5)
    XCTAssertTrue(slashes.allSatisfy{$0.lifetime == 0.40})
    XCTAssertEqual(hits,4)
    let pivot = base.player.offset(71,0)
    XCTAssertTrue(slashes.allSatisfy{ pivot.distanceToLine($0.from,$0.to) < 0.001 })
    XCTAssertEqual(slashes.map { $0.radius }, [17,17,42.5])
    if slashes.count==3 {
      let angles=slashes.map{atan2($0.to.y-$0.from.y,$0.to.x-$0.from.x)}
      XCTAssertLessThan(angles[0],-0.70)
      XCTAssertGreaterThan(angles[1],0.70)
      XCTAssertGreaterThan(abs(angles[2]),3.0)
      XCTAssertGreaterThan(slashes[2].from.distance(to:slashes[2].to),slashes[1].from.distance(to:slashes[1].to)*1.18)
    }
    let early = game(1)
    var steel = try fixture(early) { d in
      d["nextSpawn"]=300; d["terrain"]=[]; d["skills"]=["draw":4]; d["awakenings"]=["draw":"echo"]
      var target=enemy(682,"guard",early.player.offset(71,0),hp:2000)
      target["stunnedUntil"]=100; d["enemies"]=[target]
    }
    var original=[HaesolHit]()
    for _ in 0..<16 { original += steel.advance(seconds:1.0/30,moveX:0,moveY:0) }
    let draw = try XCTUnwrap(original.first{$0.kind=="draw"})
    let retraces = original.filter{$0.kind=="echo"}
    XCTAssertEqual(retraces.count,1)
    XCTAssertEqual(retraces.first?.from,draw.to); XCTAssertEqual(retraces.first?.to,draw.from)
    XCTAssertEqual(retraces.first?.lifetime,0.24)
    var previousRadius=0.0
    for rank in 1...4 {
      var m=try fixture(base) { d in
        d["nextSpawn"]=300;d["terrain"]=[];d["skills"]=["sunset":rank]
        var e=enemy(681,"guard",base.player.offset(64,0),hp:2000);e["stunnedUntil"]=100;d["enemies"]=[e]
      }
      var warnings=[HaesolHit](), impacts=[HaesolHit]()
      for _ in 0..<35 {
        let issued=m.advance(seconds:1.0/30,moveX:0,moveY:0)
        warnings += issued.filter{$0.kind=="solarDrop"};impacts += issued.filter{$0.kind=="sunset"}
      }
      XCTAssertEqual(warnings.count,rank); XCTAssertEqual(impacts.map(\.to),warnings.map(\.to))
      let radius=try XCTUnwrap(impacts.first?.radius);XCTAssertGreaterThan(radius,previousRadius)
      previousRadius=radius
    }
  }

  func testRetiredFormsMigrateOnceAndKeepAlreadyOfferedAwakeningUsable() throws {
    let base = game(10)
    var active = try fixture(base) {
      $0["awakenings"] = ["draw":"duel","orbit":"twin"]
    }
    active.restoreFlame(unlocked:true); active.restoreFlame(unlocked:true)
    XCTAssertEqual(active.awakenings,["draw":"echo","orbit":"ripple"])
    XCTAssertEqual(HaesolBattle.awakeningGuide.count,14)
    var choice = try fixture(base) {
      $0.removeValue(forKey: "invasion")
      $0["skills"]=["orbit":4]; $0["passives"]=["afterimage":1]; $0["stones"]=1
      $0["cards"]=[["id":"awaken.twin","title":"쌍화륜","detail":"이전 선택"]]
    }
    choice.restoreFlame(unlocked:true)
    XCTAssertEqual(choice.cards.map(\.id),["awaken.ripple","hold"])
    choice = try JSONDecoder().decode(HaesolBattle.self,from:encoded(choice))
    choice.choose("awaken.ripple")
    XCTAssertEqual(choice.awakenings["orbit"],"ripple"); XCTAssertEqual(choice.stones,0)
    XCTAssertEqual(choice.passives,["afterimage":1])
  }

  func testSevenPiercingKnivesTakeDistinctLanesAndWorldOrbContinuesToBoundary() throws {
    for (skill,form,kind) in [("knife","pursuit","splitKnife"),("crescent","moonpierce","worldRoll")] {
      let base = game(19,starter:skill), p = base.player
      var b = try fixture(base) { d in
        d["terrain"]=[]; d["nextSpawn"]=100; d["nextAlly"]=100; d["skills"]=[skill:4]
        d["awakenings"]=[skill:form]
        d["enemies"]=[(100.0,0.0),(290,94),(510,0),(300,220)].enumerated().map { i,xy in
          var e=enemy(300+i,"guard",p.offset(xy.0,xy.1),hp:Double(3200-i*100))
          e["stunnedUntil"]=100; return e
        }
      }
      let shots = b.advance(seconds:1.0/30,moveX:0,moveY:0).filter{$0.kind==kind}
      XCTAssertEqual(shots.count,skill=="knife" ? 7 : 1)
      XCTAssertFalse(b.effects.contains { ["knife","crescent","solarReturn"].contains($0.kind) })
      if skill == "knife" {
        XCTAssertEqual(Set(shots.map{$0.to.y}).count,7)
      } else {
        XCTAssertEqual(shots.first?.to.x,b.worldWidth)
        XCTAssertEqual(shots.first?.from,p)
      }
      // 재시전을 막고 이 한 번의 물리 궤적만 관찰한다.
      b = try fixture(b) { $0["nextSkill"]=[skill:200] }
      for _ in 0..<43 { b.advance(seconds:1.0/30,moveX:0,moveY:0) }
      XCTAssertLessThan(b.enemies[0].hp,3200)
      XCTAssertEqual(b.enemies[1].hp < 3100,skill=="knife")
      XCTAssertEqual(b.enemies[2].hp < 3000,skill=="crescent")
      XCTAssertEqual(b.enemies[3].hp,2900)
    }
  }

  func testPermanentAuraFollowsTheHunterAndPaysOnlyForFeetInsideTheCircle() throws {
    let base=game(19,starter:"orbit"), start=base.player
    var b=try fixture(base){ state in
      state["terrain"]=[];state["nextAlly"]=100;state["nextSpawn"]=100;state["skills"]=["orbit":4]
      state["awakenings"]=["orbit":"ripple"]
    }
    let aura=try XCTUnwrap(b.advance(seconds:1.0/30,moveX:0,moveY:0).first{$0.kind=="ripple"})
    XCTAssertEqual(aura.radius,235)
    b=try fixture(b){ state in
      state["enemies"]=[-60.0,250,630].enumerated().map { i,y in
        var e=enemy(390+i,"guard",start.offset(0,y),hp:2000);e["stunnedUntil"]=100;return e
      }
    }
    var hits=[Int:[Double]](), previous=aura.remaining, loops=0
    for frame in 0..<124 {
      let fresh=b.advance(seconds:1.0/30,moveX:0,moveY:1)
      XCTAssertFalse(fresh.contains{$0.kind=="ripple" || $0.kind=="spiralBurn" || $0.kind=="orbit"})
      let live=try XCTUnwrap(b.effects.first{$0.id==aura.id})
      XCTAssertEqual(live.from,b.player);XCTAssertEqual(live.to,b.player)
      if live.remaining>previous { loops += 1 }; previous=live.remaining
      for effect in fresh where effect.kind=="hit" {
        let id=try XCTUnwrap(effect.targetID), victim=try XCTUnwrap(b.enemies.first{$0.id==id})
        XCTAssertLessThanOrEqual(victim.position.distance(to:b.player),aura.radius+victim.radius)
        hits[id,default:[]].append(b.elapsed)
      }
      if frame==23 {
        b.setPaused(true);let snapshot=try encoded(b)
        XCTAssertTrue(b.advance(seconds:0.2,moveX:0,moveY:1).isEmpty);XCTAssertEqual(snapshot,try encoded(b))
        b=try JSONDecoder().decode(HaesolBattle.self,from:snapshot);b.restoreFlame(unlocked:true);b.setPaused(false)
      }
    }
    XCTAssertEqual(loops,2);XCTAssertEqual(hits[390]?.count,1)
    XCTAssertGreaterThan(hits[391]?.count ?? 0,1);XCTAssertFalse((hits[392] ?? []).isEmpty)
  }

  func testExpandedAuraMigratesItsOwnRadiusWhilePausedAndBurnsOnlyInsideTheNewEdge() throws {
    let base = game(19,starter:"orbit"), p = base.player
    var current = try fixture(base) { state in
      state["skills"] = ["orbit":4]; state["awakenings"] = ["orbit":"ripple"]
      state["terrain"] = []; state["nextAlly"] = 100; state["nextSpawn"] = 100
      // 적의 몸 반경은 14. 첫 적은 새로 넓어진 띠, 둘째는 정확히 접촉, 셋째는 바로 바깥이다.
      state["enemies"] = [217.0,249.0,249.5].enumerated().map { i,x in
        var foe = enemy(720+i,"guard",p.offset(x,0),hp:2000)
        foe["stunnedUntil"] = 100; return foe
      }
    }
    for _ in 0..<9 { current.advance(seconds:1.0/30,moveX:0,moveY:0) }
    let aura = try XCTUnwrap(current.effects.first { $0.kind=="ripple" })
    current = try fixture(current) { state in
      var list = state["effects"] as! [[String:Any]]
      var steel = list[0]
      steel["id"]=904; steel["radius"]=172; steel["flame"]=false; steel["lifetime"]=0.4; steel["remaining"]=0.2
      list.append(steel); state["effects"] = list
    }
    current.restoreFlame(unlocked:true); current.setPaused(true)
    var legacy = try fixture(current) { state in
      var list=state["effects"] as! [[String:Any]]
      let index=list.firstIndex { ($0["id"] as? Int)==aura.id }!
      list[index]["radius"]=172; state["effects"]=list
    }
    legacy.restoreFlame(unlocked:true)
    XCTAssertEqual(legacy.effects.first{$0.id==aura.id}?.radius,235)
    XCTAssertEqual(legacy.effects.first{$0.id==904}?.radius,172)
    XCTAssertEqual(try encoded(legacy),try encoded(current))
    XCTAssertTrue(legacy.advance(seconds:0.2,moveX:1,moveY:0).isEmpty)
    legacy.setPaused(false);current.setPaused(false)
    var passes=[[Int]]()
    for (frames,dx) in [(13,0.0),(19,-1.0),(19,1.0),(10,0.0)] {
      var targets=[Int]()
      for _ in 0..<frames {
        targets += legacy.advance(seconds:1.0/30,moveX:dx,moveY:0).filter{$0.kind=="hit"}.compactMap(\.targetID)
        current.advance(seconds:1.0/30,moveX:dx,moveY:0)
      }
      passes.append(targets)
    }
    XCTAssertEqual(passes[0],[720,721])
    XCTAssertTrue(passes[1].isEmpty)
    XCTAssertTrue(passes[2].contains(720))
    XCTAssertFalse(passes.joined().contains(722))
    XCTAssertEqual(try encoded(legacy),try encoded(current))
  }

  func testMovingAuraStillTriggersEarnedAfterimageOnceForTheTravelledDistance() throws {
    let base=game(19,starter:"orbit")
    var b=try fixture(base){ state in
      state["skills"]=["orbit":4];state["awakenings"]=["orbit":"ripple"]
      state["passives"]=["afterimage":1];state["terrain"]=[];state["nextAlly"]=100;state["nextSpawn"]=100
      var foe=enemy(390,"guard",base.player.offset(180,0),hp:3000);foe["stunnedUntil"]=100;state["enemies"]=[foe]
    }
    var afterImages=0
    for _ in 0..<44 {
      afterImages += b.advance(seconds:1.0/30,moveX:1,moveY:0).filter{$0.kind=="afterimage"}.count
    }
    XCTAssertEqual(afterImages,1)
  }

  func testOldStationarySpiralAndItsDelayedDamageMigrateToOneFollowingAura() throws {
    let base=game(19,starter:"orbit"), point=["x":base.player.x,"y":base.player.y]
    var b=try fixture(base){ state in
      state["skills"]=["orbit":4];state["awakenings"]=["orbit":"ripple"];state["nextSkill"]=["orbit":900]
      state["effects"]=[["id":700,"kind":"ripple","from":point,"to":point,"radius":172,"lifetime":3,"remaining":2,"damage":0]]
      state["delayed"]=[["kind":"spiralStep","start":point,"end":point,"due":0.01,"damage":999,"radius":172]]
    }
    b.restoreFlame(unlocked:true);let events=b.advance(seconds:1.0/30,moveX:0,moveY:0)
    XCTAssertEqual(b.effects.filter{$0.kind=="ripple"}.count,1);XCTAssertFalse(b.effects.contains{$0.id==700})
    XCTAssertFalse(events.contains{$0.kind=="spiralBurn"})
  }

  func testLionPathsClashTimingAndRoarPushMatchTheirVictims() throws {
    let base=game(19,starter:"stake"), p=base.player
    for form in ["stake","chain"] {
      var b=try fixture(base) { state in
        state["terrain"]=[];state["nextSpawn"]=100;state["nextAlly"]=100;state["skills"]=["stake":4]
        if form != "stake" { state["awakenings"]=["stake":form] }
        state["enemies"]=[(98.0,0.0),(145,-6),(265,-19),(-130,0),(155,70)].enumerated().map { i,xy in
          var foe=enemy(420+i,"guard",p.offset(xy.0,xy.1),hp:1000)
          foe["stunnedUntil"]=100;return foe
        }
      }
      var log=[HaesolHit](), times=[Int:Double]()
      for frame in 0..<33 {
        let events=b.advance(seconds:1.0/30,moveX:0,moveY:0)
        if frame == 6 { b = try JSONDecoder().decode(HaesolBattle.self,from:encoded(b)) }
        log += events
        for event in events where event.kind=="hit" {
          let id=try XCTUnwrap(event.targetID);XCTAssertNil(times[id]);times[id]=b.elapsed
        }
      }
      XCTAssertNil(times[423])
      switch form {
      case "stake":
        XCTAssertEqual(log.filter{$0.kind=="lionCharge"}.count,1)
        XCTAssertLessThan(try XCTUnwrap(times[420]),try XCTUnwrap(times[421]))
        XCTAssertLessThan(try XCTUnwrap(times[421]),try XCTUnwrap(times[422]));XCTAssertNil(times[424])
      default:
        XCTAssertEqual(log.filter{$0.kind=="lionRoar"}.count,1)
        XCTAssertNotNil(times[424]);XCTAssertGreaterThan(try XCTUnwrap(times[420]),0.16)
        XCTAssertGreaterThan(b.enemies[0].position.x,p.x+130);XCTAssertEqual(b.enemies[3].position,p.offset(-130,0))
      }
    }
  }

  func testTwoLionBodiesCrossAtCastSiteAndKeepRunningAfterHunterLeaves() throws {
    let base=game(19,starter:"stake"), p=base.player
    func initial(_ center:HaesolPoint, corners:Bool) throws -> HaesolBattle {
      try fixture(base) { state in
        state["player"]=["x":center.x,"y":center.y];state["terrain"]=[];state["nextAlly"]=100;state["nextSpawn"]=100
        state["skills"]=["stake":4];state["awakenings"]=["stake":"triangle"]
        let offsets=corners ? [(0,0)] : [(-260,-123),(0,0),(-260,123),(260,-123),(260,123),(0,-170)]
        state["enemies"]=offsets.enumerated().map { i,xy in
          var foe=enemy(820+i,"guard",center.offset(Double(xy.0),Double(xy.1)),hp:2000)
          foe["stunnedUntil"]=100;return foe
        }
      }
    }
    for corner in [false,true] {
      let center=corner ? HaesolPoint(x:58,y:68) : p
      var original=try initial(center,corners:corner)
      original.restoreFlame(unlocked:true)
      var restored=original
      var animals=[HaesolHit](), hits=[Int:[Double]]()
      for frame in 0..<40 {
        let moveY=frame==0 ? 0.0 : 1.0
        let events=original.advance(seconds:1.0/30,moveX:0,moveY:moveY)
        if frame==4 || frame==17 || frame==24 {
          restored=try JSONDecoder().decode(HaesolBattle.self,from:encoded(restored))
          restored.restoreFlame(unlocked:true)
        }
        restored.advance(seconds:1.0/30,moveX:0,moveY:moveY)
        animals += events.filter{$0.kind=="lionFlank"}
        XCTAssertFalse(events.contains{$0.kind=="lionClash"})
        for event in events where event.kind=="hit" {
          hits[try XCTUnwrap(event.targetID),default:[]].append(original.elapsed)
        }
      }
      XCTAssertEqual(try encoded(original),try encoded(restored))
      XCTAssertEqual(animals.count,2);XCTAssertGreaterThan(original.player.distance(to:center),150)
      for lion in animals {
        XCTAssertEqual(center.distanceToLine(lion.from,lion.to),0,accuracy:0.00001)
        XCTAssertLessThan(lion.from.y,center.y);XCTAssertGreaterThan(lion.to.y,center.y)
        XCTAssertLessThan((lion.from.x-center.x)*(lion.to.x-center.x),0)
        XCTAssertEqual(lion.radius,90);XCTAssertEqual(lion.lifetime,lion.from.distance(to:lion.to)/900,accuracy:0.001)
        for end in [lion.from,lion.to] {
          XCTAssertTrue((0...base.worldWidth).contains(end.x));XCTAssertTrue((0...base.worldHeight).contains(end.y))
        }
      }
      let mid=try XCTUnwrap(hits[corner ? 820 : 821]);XCTAssertEqual(mid.count,2)
      XCTAssertLessThan(abs(try XCTUnwrap(mid.first)-XCTUnwrap(mid.last)),0.07)
      if !corner {
        for id in [820,822,823,824] { XCTAssertEqual(hits[id]?.count,1) }
        XCTAssertNil(hits[825])
        XCTAssertLessThan(try XCTUnwrap(hits[820]?.first),try XCTUnwrap(mid.first))
        XCTAssertGreaterThan(try XCTUnwrap(hits[822]?.first),try XCTUnwrap(mid.last))
      }
    }
  }

  func testRetiredFurnaceSaveKeepsPurchaseAndOffersButCannotDealGhostDamage() throws {
    let base=game(18,starter:"stake"), p=base.player, point=["x":base.player.x,"y":base.player.y]
    var b=try fixture(base) { state in
      state["terrain"]=[];state["nextAlly"]=100;state["nextSpawn"]=100;state["skills"]=["stake":4]
      state["awakenings"]=["stake":"chain"];state["nextSkill"]=["stake":100,"chain":9]
      state["cards"]=[["id":"awaken.triangle","title":"삼각 화로","detail":"열파"]]
      state["traps"]=[["position":point,"expires":9,"nextPulse":0.03]]
      state["effects"]=[["id":990,"kind":"furnaceBed","from":point,"to":point,"lifetime":1,"remaining":1,"radius":100,"damage":20]]
      state["delayed"]=["chain","heatRing"].map{["kind":$0,"start":point,"end":point,"due":0.02,"damage":99,"radius":100]}
      var foe=enemy(771,"guard",p.offset(60,0),hp:1000);foe["stunnedUntil"]=100;state["enemies"]=[foe]
    }
    b.restoreFlame(unlocked:true)
    XCTAssertEqual(b.skills["stake"],4);XCTAssertEqual(b.awakenings["stake"],"chain")
    XCTAssertEqual(b.cards.first?.id,"awaken.triangle");XCTAssertEqual(b.cards.first?.title,"쌍사자 협공")
    XCTAssertTrue(b.effects.isEmpty)
    b=try fixture(b){$0["cards"]=[]}
    b.advance(seconds:0.1,moveX:0,moveY:0);XCTAssertEqual(b.enemies.first?.hp,1000)
    let data=String(decoding:try encoded(b),as:UTF8.self)
    for old in ["heatRing","furnaceBed","traps"] { XCTAssertFalse(data.contains(old)) }
  }
  func testFireOrbTurnsWithoutAVisibleGapAndFindsTheMovingHunterOnReturn() throws {
    let base = game(9,starter:"crescent")
    var b = try fixture(base) { d in
      d["nextSpawn"] = 300; d["terrain"] = []
      var foe = enemy(123,"guard",base.player.offset(76,0),hp:2000)
      foe["stunnedUntil"] = 100; d["enemies"] = [foe]
    }
    var turn:HaesolPoint?, homing:[HaesolPoint] = []
    for _ in 0..<13 {
      b.advance(seconds:1.0/30,moveX:0,moveY:1)
      let orbs = b.effects.filter { $0.kind == "crescent" || $0.kind == "solarReturn" }
      XCTAssertEqual(orbs.count,1)
      let orb = try XCTUnwrap(orbs.first)
      if orb.kind == "crescent" { turn = orb.to }
      else {
        XCTAssertEqual(orb.from,turn)
        XCTAssertEqual(orb.to,b.player)
        homing.append(orb.to)
      }
    }
    XCTAssertGreaterThan(homing.count,2)
    XCTAssertGreaterThan(try XCTUnwrap(homing.last).y,try XCTUnwrap(homing.first).y+5)
  }

  func testFissuresContinueAlongOneAxisAndNeverDamageOneTargetTwice() throws {
    let base = game(12,starter:"smash"), p = base.player
    for awake in [false,true] {
      var b = try fixture(base) { d in
        d["nextSpawn"]=300; d["nextAlly"]=300; d["terrain"]=[]; d["skills"]=["smash":4]
        d["awakenings"]=awake ? ["smash":"quake"] : [:]
        d["enemies"]=[(45.0,0.0),(163,0),(324,6),(120,75)].enumerated().map { i,xy in
          var e = enemy(210+i,"guard",p.offset(xy.0,xy.1),hp:1000)
          e["stunnedUntil"]=100; return e
        }
      }
      var all=[HaesolHit]()
      for _ in 0..<30 { all += b.advance(seconds:1.0/30,moveX:0,moveY:0) }
      let parts = all.filter { $0.kind == (awake ? "quake" : "smash") }
      XCTAssertGreaterThan(parts.count,4)
      XCTAssertTrue(zip(parts,parts.dropFirst()).allSatisfy { $0.to == $1.from })
      XCTAssertTrue(parts.allSatisfy { $0.from.y == p.y && $0.to.y == p.y })
      for id in [210,211] { XCTAssertEqual(all.filter{$0.kind=="hit" && $0.targetID==id}.count,1) }
      XCTAssertEqual(b.enemies[2].hp < 1000,awake)
      XCTAssertEqual(b.enemies[3].hp < 1000,awake)
      if awake {
        let bed = try XCTUnwrap(all.first{$0.kind=="quakeBed"})
        XCTAssertEqual(bed.lifetime,2);XCTAssertEqual(bed.radius,68)
        b=try fixture(b){$0["nextSkill"]=["smash":100]}
        var hits=0
        for _ in 0..<75 {
          hits += b.advance(seconds:1.0/30,moveX:0,moveY:0).filter{$0.kind=="hit" && $0.targetID==213}.count
        }
        XCTAssertEqual(hits,5)
      }
    }
  }
  func testStarfallRainHitsFiveDistinctSitesAfterTheirWarnings() throws {
    let base = game(17,starter:"sunpin")
    var b = try fixture(base) { d in
      d["nextSpawn"] = 300; d["terrain"] = []; d["skills"] = ["sunpin":4]
      d["awakenings"] = ["sunpin":"starfall"]
      var foe = enemy(123,"guard",base.player.offset(75,0),hp:2000)
      foe["stunnedUntil"] = 100; d["enemies"] = [foe]
    }
    var warnings = [HaesolPoint](), impacts = [HaesolPoint](), hits = [Double]()
    for tick in 0..<49 {
      let events = b.advance(seconds:1.0/30,moveX:0,moveY:0)
      if tick == 15 { b = try JSONDecoder().decode(HaesolBattle.self,from:encoded(b)) }
      for e in events {
        if e.kind == "lanceFall" { XCTAssertEqual(e.from,e.to.offset(-18,-95)); warnings.append(e.to) }
        if e.kind == "sunLance" { XCTAssertTrue(warnings.contains(e.to)); impacts.append(e.to); hits.append(b.elapsed) }
      }
    }
    XCTAssertEqual(impacts.count,5)
    XCTAssertEqual(impacts,warnings)
    XCTAssertEqual(Set(impacts.map(\.x)).count,5)
    XCTAssertTrue(zip(hits,hits.dropFirst()).allSatisfy { $0.1-$0.0 > 0.05 })
    XCTAssertLessThan(try XCTUnwrap(b.enemies.first?.hp),2000)
  }

  func testSunsetAwakeningUsesTheAdvertisedGroundRadius() throws {
    let base = game(35, starter: "sunset"), p = base.player
    var battle = try fixture(base) { d in
      d["nextSpawn"] = 2000; d["nextAlly"] = 2000; d["terrain"] = []
      d["skills"] = ["sunset":4]; d["awakenings"] = ["sunset":"corona"]
      d["enemies"] = [30.0, 222, 235].enumerated().map { i, x in
        var e = enemy(400+i, "guard", p.offset(x,0), hp: 800); e["stunnedUntil"] = 100; return e
      }
    }
    var impacts=[HaesolHit]()
    for step in 0..<45 {
      if step==22 { battle=try JSONDecoder().decode(HaesolBattle.self,from:encoded(battle)) }
      impacts += battle.advance(seconds:1.0/30,moveX:0,moveY:0).filter { $0.kind == "sunset" }
    }
    XCTAssertEqual(impacts.count,12)
    XCTAssertEqual(Set(impacts.map{$0.to.x}).count,12)
    XCTAssertTrue(impacts.allSatisfy{$0.radius==112})
    for enemy in battle.enemies {
      let touched = impacts.contains { $0.to.distance(to:enemy.position) <= $0.radius+enemy.radius }
      XCTAssertEqual(enemy.hp < 800,touched)
    }
  }
  func testLensRanksAndSeededShowersReachDistinctSidesOfHunter() throws {
    let base=game(20,starter:"sunpin"), p=base.player
    func field(_ rank:Int, awakening:Bool, seed:UInt64=192) throws -> HaesolBattle {
      try fixture(game(20,starter:"sunpin",seed:seed)) { state in
        state["skills"]=["sunpin":rank];state["terrain"]=[];state["nextAlly"]=100;state["nextSpawn"]=100
        if awakening { state["awakenings"]=["sunpin":"starfall"] }
        state["enemies"]=(0..<12).map { i in
          let a=Double(i)*Double.pi/6, pos=p.offset(cos(a)*232,sin(a)*232)
          var foe=enemy(710+i,"guard",pos,hp:2000);foe["stunnedUntil"]=100;return foe
        }
      }
    }
    for rank in 1...4 {
      var b=try field(rank,awakening:false);var log=[HaesolHit]()
      for _ in 0..<22 { log += b.advance(seconds:1.0/30,moveX:0,moveY:0) }
      for kind in ["mark","sunpin"] {
        XCTAssertEqual(try XCTUnwrap(log.first{$0.kind==kind}).radius,Double(30+20*(rank-1)))
      }
    }
    func targets(_ seed:UInt64,restore:Bool) throws -> [HaesolPoint] {
      var b=try field(4,awakening:true,seed:seed), sites=[HaesolPoint]()
      for frame in 0..<48 {
        if restore && [0,18,31].contains(frame) { b=try JSONDecoder().decode(HaesolBattle.self,from:encoded(b)) }
        for hit in b.advance(seconds:1.0/30,moveX:0,moveY:0) where hit.kind=="sunLance" {
          XCTAssertEqual(hit.radius,171);XCTAssertTrue(b.enemies.contains{$0.position==hit.to});sites.append(hit.to)
        }
      }
      XCTAssertEqual(sites.count,5)
      XCTAssertEqual(Set(sites.map{Int(round(atan2($0.y-p.y,$0.x-p.x)*6 / .pi))}).count,5)
      return sites
    }
    let first=try targets(192,restore:false)
    XCTAssertEqual(first,try targets(192,restore:true))
    XCTAssertNotEqual(first,try targets(419,restore:false))
  }

  func testWideShowerDamagesAtItsOuterEdgeAndLimitsOverlappingGroundHits() throws {
    let base=game(20,starter:"sunpin"), p=base.player, site=["x":p.x,"y":p.y], source=["x":p.x-18,"y":p.y-95]
    var b=try fixture(base) { state in
      state["terrain"]=[];state["nextAlly"]=100;state["nextSpawn"]=100;state["nextSkill"]=["sunpin":100]
      state["enemies"]=[160.0,190].enumerated().map { i,x in
        var foe=enemy(310+i,"guard",p.offset(x,0),hp:1000);foe["stunnedUntil"]=100;return foe
      }
      state["delayed"]=(0..<5).map { i in
        ["kind":"sunLance","start":source,"end":site,"radius":171,"damage":10,"linkedID":731,"due":0.04+Double(i)*0.085] as [String:Any]
      }
    }
    var lights=0
    for frame in 0..<15 {
      if frame==5 { b=try JSONDecoder().decode(HaesolBattle.self,from:encoded(b)) }
      lights += b.advance(seconds:1.0/30,moveX:0,moveY:0).filter{$0.kind=="sunLance"}.count
    }
    XCTAssertEqual(lights,5);XCTAssertEqual(b.enemies[0].hp,980);XCTAssertEqual(b.enemies[1].hp,1000)
  }

  func testOneDistantBossHasFiniteDamageAcrossTwelveSavedMeteorImpacts() throws {
    let base=game(35,starter:"sunset"), p=base.player
    var b=try fixture(base) { state in
      state["terrain"]=[];state["nextAlly"]=100;state["nextSpawn"]=100
      state["skills"]=["sunset":4];state["awakenings"]=["sunset":"corona"]
      var foe=enemy(997,"boss",p.offset(475,0),hp:4000);foe["stunnedUntil"]=100;state["enemies"]=[foe]
    }
    var impacts=0,hits=0
    for frame in 0..<45 {
      if frame==25 { b=try JSONDecoder().decode(HaesolBattle.self,from:encoded(b)) }
      let ev=b.advance(seconds:1.0/30,moveX:0,moveY:0)
      impacts+=ev.filter{$0.kind=="sunset"}.count;hits+=ev.filter{$0.kind=="hit" && $0.targetID==997}.count
    }
    XCTAssertEqual(impacts,12);XCTAssertGreaterThan(hits,0);XCTAssertLessThanOrEqual(hits,4)
    XCTAssertLessThan(b.enemies[0].hp,4000)
  }

  func testGroundAndNetOverlapsPayOneTickPerVictimAndSavedEffectsSurviveCulling() throws {
    let base=game(19), p=base.player, point=["x":base.player.x,"y":base.player.y]
    for kind in ["snare","quakeBurn"] {
      var b=try fixture(base) { state in
        state["terrain"]=[];state["nextAlly"]=100;state["nextSpawn"]=100;state["nextSkill"]=["draw":100]
        var foe=enemy(998,"guard",p.offset(52,0),hp:1000);foe["stunnedUntil"]=100;state["enemies"]=[foe]
        let attack:[String:Any]=["kind":kind,"start":point,"end":point,"due":0.02,"damage":10,"radius":108,"flightStep":5]
        state["delayed"]=Array(repeating:attack,count:10)
        let kinds=["quakeBed","lure","ripple","lionFlank","solarDrop"] + Array(repeating:"resonance",count:145)
        state["effects"]=kinds.enumerated().map { i,k in
          ["id":i+1200,"kind":k,"from":point,"to":point,"lifetime":2,"remaining":2,"damage":0,"radius":108] as [String:Any]
        }
      }
      b.advance(seconds:0.07,moveX:0,moveY:0)
      XCTAssertEqual(b.enemies[0].hp,990)
      let kept=Set(b.effects.map(\.kind))
      XCTAssertTrue(Set(["quakeBed","lure","ripple","lionFlank","solarDrop"]).isSubset(of:kept))
    }
  }

  func testOrdinaryGatesChangeEnemyTypesAndApproachAtTheActualShutter() throws {
    func wave(_ stage: Int, _ second: Double) throws -> HaesolBattle {
      var battle = try fixture(game(stage)) {
        $0["elapsed"] = second
        $0["nextFront"] = 2000 // 셔터 편대만 관찰한다.
        $0["nextAlly"] = 2000
        $0["eliteCount"] = 2
      }
      battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
      return battle
    }

    let names = ["돌진 대열", "측면 포위", "혼성 공세", "추격 무리", "양면 사격"]
    let members = [["guard", "wolf"], ["scout", "wolf"], ["guard", "mage"], ["scout", "wolf"], ["mage", "mage"]]
    for (index, stage) in (13...17).enumerated() {
      let b = try wave(stage, 120)
      XCTAssertEqual(b.formationTitle, names[index])
      XCTAssertEqual(b.enemies.map(\.kind), members[index])
      let door = try XCTUnwrap(b.terrain.filter { $0.kind == "shutter" }.min {
        $0.center.distance(to: b.player) < $1.center.distance(to: b.player)
      })
      let axis = atan2(door.center.y - b.player.y, door.center.x - b.player.x)
      let angles = b.enemies.map { atan2($0.position.y - b.player.y, $0.position.x - b.player.x) - axis }
      guard angles.count == 2 else { continue }
      switch stage {
      case 13: XCTAssertTrue(angles.allSatisfy { cos($0) > 0.90 })
      case 14: XCTAssertLessThan(sin(angles[0]) * sin(angles[1]), -0.5)
      case 15: XCTAssertLessThan(cos(angles[0]) * cos(angles[1]), -0.85)
      case 16: XCTAssertTrue(angles.allSatisfy { cos($0) < -0.90 })
      default: XCTAssertLessThan(sin(angles[0]) * sin(angles[1]), -0.85)
      }
      XCTAssertNotEqual(try wave(stage, 340).formationTitle, b.formationTitle)
      XCTAssertNil(try wave(stage, 151).formationTitle)
    }
    XCTAssertNotEqual(try wave(19, 120).formationTitle, try wave(13, 120).formationTitle)
    for stage in [1, 6, 12, 18, 24, 30, 36] { XCTAssertNil(try wave(stage, 120).formationTitle) }
  }

  func testEscapedCompanionsStopGrantingTheirSupportAndRemainingAlliesStillAct() throws {
    let base = game(36)
    let types = ["allyShield", "allyArrow", "allyMage", "allyHeal"]
    for departed in 0..<4 {
      var dummy = enemy(400, "boss", base.player.offset(55, 0), hp: 40000)
      dummy["stunnedUntil"] = 2000
      var final = try fixture(base) {
        $0["elapsed"] = Double(225 * departed + 2)
        $0["nextSpawn"] = 2000
        $0["nextSkill"] = ["draw": 2000]
        $0["enemies"] = [dummy]
      }
      var emitted = Set<String>()
      for _ in 0..<180 {
        let events = final.advance(seconds: 0.25, moveX: 0, moveY: 0)
        emitted.formUnion(events.map(\.kind).filter(types.contains))
      }
      XCTAssertEqual(final.escortCount, departed)
      XCTAssertEqual(emitted, Set(types.dropFirst(departed)))
    }
    var ending = try fixture(base) { $0["elapsed"] = 899.99; $0["nextSpawn"] = 2000 }
    let lastTick = ending.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
    XCTAssertEqual(ending.escortCount, 4)
    XCTAssertFalse(lastTick.contains { types.contains($0.kind) })
    XCTAssertEqual(ending.outcome, "won")
  }

  func testPauseDoesNotConsumeTimeAndResumeAfterSaveReplaysSameFrames() throws {
    var a = game()
    for _ in 0..<80 { a.advance(seconds: 1.0 / 30, moveX: 0.4, moveY: 0.9) }
    a.setPaused(true)
    let saved = try encoded(a)
    a.advance(seconds: 3600, moveX: 1, moveY: 0)
    XCTAssertEqual(try encoded(a), saved)
    var b = try JSONDecoder().decode(HaesolBattle.self, from: saved)
    a.setPaused(false)
    b.setPaused(false)
    for _ in 0..<200 {
      a.advance(seconds: 1.0 / 60, moveX: -0.5, moveY: 0.25)
      b.advance(seconds: 1.0 / 60, moveX: -0.5, moveY: 0.25)
    }
    XCTAssertEqual(try encoded(a), try encoded(b))
  }
  func testRunPassivesChangeContactDamageAndPickupAndOnlyTrainingSurvivesRestart() throws {
    XCTAssertEqual(Set(HaesolBattle.skillIDs).count, 11)
    XCTAssertEqual(Set(HaesolBattle.passiveIDs).count, 6)
    let start = game(20)
    var b = try fixture(start) { fields in
      let p = start.player
      fields["nextSpawn"] = 500
      fields["passives"] = ["brace": 2, "magnet": 2]
      fields["powerBonus"] = 2
      fields["enemies"] = [enemy(500, "wolf", p, hp: 160)]
      fields["drops"] = [["id": 700, "position": ["x": p.x+120, "y": p.y], "value": 0, "coins": 1]]
    }
    XCTAssertEqual(b.strikeBonus, start.strikeBonus + 3)
    XCTAssertEqual(start.strikeBonus, 5.5)
    b.advance(seconds: 0.25, moveX: 0, moveY: 0)
    XCTAssertEqual(b.maxHP - b.hp, 7 * 1.10 * 0.82, accuracy: 0.001)
    for _ in 0..<3 { b.advance(seconds: 0.25, moveX: 0, moveY: 0) }
    XCTAssertEqual(b.salvageCollected, 1)
    XCTAssertEqual(start.reachBonus, 0)
    XCTAssertEqual(start.damageReduction, 0)
  }

  func testLateKillLeavesCollectibleExperienceNearbyWhenOldPilesFillMapBudget() throws {
    let start = game(20)
    let target = start.player.offset(75, 0)
    var b = try fixture(start) { fields in
      fields["elapsed"] = 480
      fields["nextFront"] = 510
      fields["nextSpawn"] = 510
      fields["enemies"] = [enemy(510, "wolf", target, hp: 1)]
      let far = ["x": start.player.x+500, "y": start.player.y]
      fields["drops"] = (0..<90).map { ["id": 700+$0, "position": far, "value": 1] }
    }
    b.advance(seconds: 1.0/30, moveX: 0, moveY: 0)
    XCTAssertEqual(b.kills, 1)
    XCTAssertLessThanOrEqual(b.drops.count, 90)
    XCTAssertEqual(b.drops.reduce(0) { $0 + $1.value }, 91)
    XCTAssertTrue(b.drops.contains { $0.value > 0 && $0.position.distance(to: target) < 15 })
    for _ in 0..<16 { b.advance(seconds: 1.0/30, moveX: 0, moveY: 0) }
    XCTAssertEqual(b.xp, 1)
  }

  func testCappedRealDeltaNormalizedMotionAndWorldBounds() throws {
    var a = game()
    let initial = a.player
    a.advance(seconds: 1000, moveX: 1, moveY: 1)
    XCTAssertLessThan(a.elapsed, 0.251)
    XCTAssertEqual(a.player.distance(to: initial), a.elapsed * 154, accuracy: 0.001)
    var edge = try fixture(a) { $0["player"] = ["x": 13, "y": 13] }
    edge.advance(seconds: 0.24, moveX: -1, moveY: -1)
    XCTAssertEqual(edge.player, HaesolPoint(x: 13, y: 13))
  }
  func testOffersThreeChoicesIncludingOwnedUpgradeAndAwakeningKeepsPassive() throws {
    var b = try fixture(game()) {
      $0["skills"] = ["draw": 5]
      $0["passives"] = ["afterimage": 1]
      $0["xp"] = 50
      $0["stones"] = 1
    }
    b.advance(seconds: 0.04, moveX: 0, moveY: 0)
    XCTAssertEqual(b.cards.count, 3)
    XCTAssertTrue(b.cards.contains { $0.id == "draw" })
    let frozen = b.elapsed
    b.advance(seconds: 0.2, moveX: 1, moveY: 0)
    XCTAssertEqual(b.elapsed, frozen)
    b.choose("garbage")
    XCTAssertEqual(b.skills["draw"], 5)
    b.choose("draw")
    b.choose("draw")
    XCTAssertEqual(b.skills["draw"], 6)
    b.advance(seconds: 0.04, moveX: 0, moveY: 0)
    XCTAssertTrue(b.cards.contains { $0.id == "awaken.echo" })
    b.choose("awaken.echo")
    XCTAssertEqual(b.awakenings["draw"], "echo")
    XCTAssertEqual(b.passives["afterimage"], 1)
    XCTAssertEqual(b.stones, 0)
    b.choose("awaken.echo")
    XCTAssertEqual(b.stones, 0)
  }
  func testHealingSunriseLockedBeforeStoryUnlockedOncePerRunAndExplodesAfterBeam() throws {
    var locked = game(23)
    XCTAssertFalse(locked.sunReady)
    XCTAssertTrue(locked.castSun().isEmpty)
    let stage24 = game(24)
    let earned = try fixture(stage24) { $0["elapsed"] = 675.0 }
    XCTAssertTrue(earned.sunReady)
    var replay = HaesolBattle(
      stageID: 1, difficulty: 0, availableSkills: ["draw"], startingSkill: "draw", training: 0,
      seed: 1, hasSun: true)
    let target = replay.player.offset(170, 0)
    replay = try fixture(replay) {
      $0["nextSpawn"] = 2000
      $0["nextSkill"] = ["draw": 2000]
      $0["enemies"] = [enemy(101, "wolf", target, hp: 40)]
    }
    XCTAssertEqual(replay.castSun(at: target).first?.kind, "sunBeam")
    XCTAssertTrue(replay.castSun(at: target).isEmpty)
    for _ in 0..<13 { replay.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    XCTAssertEqual(replay.kills, 0)
    replay.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
    XCTAssertEqual(replay.kills, 1)
    XCTAssertTrue(replay.effects.contains { $0.kind == "sun" })
    let restored = try JSONDecoder().decode(HaesolBattle.self, from: encoded(replay))
    XCTAssertFalse(restored.sunReady)
  }
  func testSunriseExpandedEdgeAndAfterglowSurviveAResumeWithoutExtraDamage() throws {
    let base = game(25)
    // 폭발 바깥의 대조군도 일반 정리 거리(800) 안에 두어 피해 여부를 추적한다.
    let target = base.player.offset(-410, 0)
    var battle = try fixture(base) {
      $0["nextSpawn"] = 2000
      $0["nextAlly"] = 2000
      $0["nextSkill"] = ["draw": 2000]
      $0["enemies"] = [620.0, 1148.0, 1148.5].enumerated().map { index, distance in
        var e = enemy(110 + index, "wolf", target.offset(distance, 0), hp: 1000)
        e["stunnedUntil"] = 2000.0
        return e
      }
    }
    let beam = try XCTUnwrap(battle.castSun(at: target).first)
    XCTAssertEqual(beam.radius, 1134)
    for _ in 0..<8 { battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    battle.setPaused(true)
    battle = try JSONDecoder().decode(HaesolBattle.self, from: encoded(battle))
    battle.advance(seconds: 1, moveX: 0, moveY: 0)
    XCTAssertEqual(battle.enemies.map(\.hp), [1000, 1000, 1000])
    battle.setPaused(false)
    for _ in 0..<6 { battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    let impact = try XCTUnwrap(battle.effects.first { $0.kind == "sun" })
    XCTAssertEqual(impact.radius, beam.radius)
    XCTAssertEqual(impact.lifetime, 2)
    let health = battle.enemies.map(\.hp)
    guard health.count == 3 else { return XCTFail("폭발 안팎 비교 대상이 사라졌습니다.") }
    XCTAssertLessThan(health[0], 1000)
    XCTAssertEqual(health[0], health[1])
    XCTAssertEqual(health[2], 1000)
    for _ in 0..<44 { battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    XCTAssertTrue(battle.effects.contains { $0.id == impact.id })
    XCTAssertEqual(battle.enemies.map(\.hp), health)
    for _ in 0..<20 { battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    XCTAssertFalse(battle.effects.contains { $0.id == impact.id })
    XCTAssertFalse(battle.sunReady)
  }
  func testIncomingSunriseResolvesDistantEnemiesBeforeOrdinaryCleanup() throws {
    let base = game(25)
    var battle = try fixture(base) {
      $0["nextSpawn"] = 2000
      $0["enemies"] = [920.0, 990.0, 1190.0].enumerated().map { index, distance in
        enemy(110 + index, "wolf", base.player.offset(distance, 0), hp: 10)
      }
    }
    _ = battle.castSun(at: base.player)
    battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
    XCTAssertEqual(battle.enemies.map(\.id), [110,111])
    for _ in 0..<16 { battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    XCTAssertEqual(battle.kills, 2)
    XCTAssertTrue(battle.enemies.isEmpty)
  }

  func testSunriseAutoAimCountsEnemiesInsideBlastEvenBeyondAimingReach() throws {
    let base = game(25)
    var battle = try fixture(base) { data in
      // 왼쪽 셋은 뭉쳐 있고, 오른쪽 넷 중 셋은 직접 조준 가능한 거리 밖에 있다.
      let offsets = [-370.0, -360, -350, 275, 1010, 1050, 1100]
      data["enemies"] = offsets.enumerated().map { index, x in
        enemy(index + 100, "wolf", base.player.offset(x, 0), hp: 50)
      }
    }
    let beam = try XCTUnwrap(battle.castSun().first)
    XCTAssertEqual(beam.to, base.player.offset(275, 0))
  }
  func testStageBossMusicOnlyAtLastMinuteAndAcrossPause() throws {
    for stage in [1, 6, 36] {
      let base = game(stage)
      var middle = try fixture(base) { $0["elapsed"] = 269.98 }
      middle.advance(seconds: 0.1, moveX: 0, moveY: 0)
      XCTAssertTrue(middle.enemies.contains { $0.kind == "midboss" })
      XCTAssertFalse(middle.stageBossActive)
      var run = try fixture(base) { $0["elapsed"] = base.duration - 60.02 }
      XCTAssertFalse(run.stageBossActive)
      run.advance(seconds: 0.1, moveX: 0, moveY: 0)
      XCTAssertTrue(run.stageBossActive)
      run.setPaused(true)
      var saved = try JSONDecoder().decode(HaesolBattle.self, from: encoded(run))
      saved.setPaused(false)
      XCTAssertTrue(saved.stageBossActive)
    }
  }
  func testEachStageEndsAtExactClockWithObjectiveAndEnemyOverkillSettledOnce() throws {
    for stage in 1...36 {
      let base = game(stage)
      let duration: Double = stage % 6 == 0 ? 900 : 600
      XCTAssertEqual(base.duration, duration)
      let victim = enemy(300, "boss", base.player.offset(30, 0), hp: 1)
      var b = try fixture(base) {
        $0["elapsed"] = duration - 0.07
        $0["nextSpawn"] = duration + 1
        $0["bossSpawned"] = true
        $0["enemies"] = [victim]
      }
      XCTAssertTrue(b.stageBossActive)
      b.advance(seconds: 0.22, moveX: 0, moveY: 0)
      // 보스 결정 획득과 레벨 선택이 마지막 프레임보다 먼저 일어나면 작전 시계도 함께 멈춘다.
      for _ in 0..<8 where b.outcome == "playing" {
        if let selection = b.cards.first { b.choose(selection.id) }
        b.advance(seconds: 0.1, moveX: 0, moveY: 0)
      }
      XCTAssertEqual(b.elapsed, duration)
      XCTAssertEqual(b.outcome, "won")
      XCTAssertFalse(b.stageBossActive)
      XCTAssertEqual(b.kills, 1)
      b.advance(seconds: 0.24, moveX: 1, moveY: 0)
      XCTAssertEqual(b.kills, 1)
    }
    var incomplete = try fixture(game(6)) {
      $0["elapsed"] = 899.98
      $0["nextSpawn"] = 910
    }
    incomplete.advance(seconds: 0.04, moveX: 0, moveY: 0)
    XCTAssertEqual(incomplete.outcome, "lost")
    var escort = try fixture(game(36)) {
      $0["elapsed"] = 899.98
      $0["nextSpawn"] = 910
    }
    escort.advance(seconds: 0.04, moveX: 0, moveY: 0)
    XCTAssertEqual(escort.escortCount, 4)
    XCTAssertEqual(escort.outcome, "won")
  }
  func testNewPatrolCanOfferScabbardOnTheFirstLevelUp() throws {
    for seed in 1...48 {
      let first = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: HaesolProfile().skills,
                               startingSkill: "draw", training: 0, seed: UInt64(seed))
      var battle = try fixture(first) {
        $0["xp"] = first.nextXP
        $0["nextSpawn"] = 2000
      }
      battle.advance(seconds: 1.0/30, moveX: 0, moveY: 0)
      if battle.cards.contains(where: { $0.id == "scabbard" }) {
        battle.choose("scabbard")
        XCTAssertEqual(battle.skills["scabbard"], 1)
        XCTAssertEqual(battle.battleLevel, 2)
        return
      }
    }
    XCTFail("첫 레벨업 후보에서 검기를 받을 수 있어야 합니다.")
  }

  func testSavedSwordWavePassiveOffersKeepTheirOriginalPairing() throws {
    var run = try fixture(game(1)) { state in
      state["skills"] = ["scabbard": 3, "orbit": 2]
      state["cards"] = [["id": "resonance", "title": "공명석 1단계", "detail": "파문 위력 · 검집 치기 → 팔방 격퇴"]]
    }
    run.restoreFlame(unlocked: false)
    XCTAssertEqual(run.cards.first?.detail, "파문 위력 · 검기 → 삼중 검파")
    XCTAssertEqual(run.skills["scabbard"], 3)
  }

  func testSwordWaveUsesLastFacingAndPiercesEachEnemyOnceDuringFlight() throws {
    let base = game(1, starter: "scabbard")
    var run = try fixture(base) { state in
      state["terrain"] = []
      state["nextSpawn"] = 2000
      state["nextSkill"] = ["scabbard": 0.16]
      state["enemies"] = [(0, -80), (0, -210), (0, 55), (85, -120), (0, -325)].enumerated().map { i, offset in
        var foe = enemy(400 + i, "wolf", base.player.offset(Double(offset.0), Double(offset.1)), hp: 400)
        foe["stunnedUntil"] = 100
        return foe
      }
    }
    // 위를 향한 뒤 조이스틱에서 손을 뗀다. 더 가까운 등 뒤의 적은 조준을 바꾸지 않는다.
    run.advance(seconds: 1.0/30, moveX: 0, moveY: -1)
    var hits: [HaesolHit] = []
    for _ in 0..<5 { hits += run.advance(seconds: 1.0/30, moveX: 0, moveY: 0) }
    let wave = try XCTUnwrap(hits.first { $0.kind == "scabbard" })
    XCTAssertEqual(wave.from.x, wave.to.x, accuracy: 0.001)
    XCTAssertEqual(wave.from.y - wave.to.y, 262, accuracy: 0.001)
    XCTAssertEqual(run.enemies.map(\.hp), Array(repeating: 400, count: 5))
    // 비행 도중 재개해도 다음 접촉과 중복 타격 방지가 보존된다.
    for _ in 0..<4 { hits += run.advance(seconds: 1.0/30, moveX: 0, moveY: 0) }
    XCTAssertLessThan(run.enemies[0].hp, 400)
    XCTAssertEqual(run.enemies[1].hp, 400)
    run = try JSONDecoder().decode(HaesolBattle.self, from: encoded(run))
    for _ in 0..<17 { hits += run.advance(seconds: 1.0/30, moveX: 0, moveY: 0) }
    let targets = hits.filter { $0.kind == "hit" }.compactMap(\.targetID)
    XCTAssertEqual(targets, [400, 401])
    let impacts = hits.filter { $0.swordWaveContact == true }
    XCTAssertEqual(impacts.compactMap(\.targetID), targets)
    for impact in impacts {
      let victim = try XCTUnwrap(run.enemies.first { $0.id == impact.targetID })
      XCTAssertEqual(impact.to, victim.position)
    }
    XCTAssertEqual(run.enemies[0].hp, run.enemies[1].hp)
    XCTAssertEqual(Array(run.enemies.suffix(3)).map(\.hp), [400, 400, 400])
    let art = try XCTUnwrap(HaesolCombatVisual(event: wave, technique: nil))
    let first = try XCTUnwrap(art.sample(progress: 0.25, reduced: true).first)
    let last = try XCTUnwrap(art.sample(progress: 0.75, reduced: true).first)
    XCTAssertEqual(first.y - last.y, 131, accuracy: 0.001)
  }

  func testAwakenedSwordWaveBranchesAndKeepsStartingHeadingInEmptyField() throws {
    let base = game(1, starter: "scabbard")
    var run = try fixture(base) { state in
      state["nextSpawn"] = 2000
      state["skills"] = ["scabbard": 6]
      state["awakenings"] = ["scabbard": "breakout"]
      state["enemies"] = []
    }
    let hits = run.advance(seconds: 1.0/30, moveX: 0, moveY: 0)
    let waves = hits.filter { $0.kind == "breakout" }
    XCTAssertEqual(waves.count, 3)
    let angles = waves.map { atan2($0.to.y - $0.from.y, $0.to.x - $0.from.x) * 180 / .pi }.sorted()
    for (angle, expected) in zip(angles, [-28.0, 0, 28]) { XCTAssertEqual(angle, expected, accuracy: 0.001) }
    XCTAssertTrue(waves.allSatisfy { abs($0.from.distance(to: $0.to) - 372) < 0.001 })
  }

  func testAllWeaponsExecuteInRealBattleAndPersist() throws {
    for skill in HaesolBattle.skillIDs {
      let base = game(25, starter: skill)
      var b = try fixture(base) {
        $0["nextSpawn"] = 2000
        $0["enemies"] = [enemy(500, "boss", base.player.offset(40, 0), hp: 400)]
      }
      var observed = Set<String>()
      for _ in 0..<150 {
        let hits = b.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
        observed.formUnion(hits.map(\.kind))
      }
      XCTAssertTrue(observed.contains(skill == "stake" ? "lionCharge" : skill), skill)
      XCTAssertNoThrow(try JSONDecoder().decode(HaesolBattle.self, from: encoded(b)))
    }
  }

  func testThrownKnifeLeavesHandAndDealsOneImpactAfterFlightIncludingRestore() throws {
    let base = game(9, starter: "knife")
    var strong = enemy(444,"guard",base.player.offset(245, 20),hp: 300)
    strong["stunnedUntil"] = 2000
    var b = try fixture(base) {
      $0["nextSpawn"] = 2000
      $0["enemies"] = [strong]
    }
    let launch = try XCTUnwrap(b.advance(seconds: 1.0/30,moveX: 0,moveY: 0).first { $0.kind == "knife" })
    XCTAssertEqual(launch.targetID,444)
    XCTAssertEqual(b.enemies[0].hp,300)
    XCTAssertNil(HaesolKnifeFlight.sample(launch,reduced:false))
    var release = launch
    release.remaining = release.lifetime - HaesolKnifeFlight.windup - 1e-8
    let hand = try XCTUnwrap(HaesolKnifeFlight.sample(release,reduced:false))
    XCTAssertEqual(hand.point.x,launch.from.x+24,accuracy:0.0001)
    XCTAssertEqual(hand.point.y,launch.from.y-45,accuracy:0.0001)
    release.remaining = 0
    let landing = try XCTUnwrap(HaesolKnifeFlight.sample(release,reduced:false))
    XCTAssertEqual(landing.point.x,launch.to.x,accuracy:0.0001)
    XCTAssertEqual(landing.point.y,launch.to.y-launch.radius*1.15,accuracy:0.0001)
    b.advance(seconds:0.2,moveX:0,moveY:0)
    XCTAssertEqual(b.enemies[0].hp,300)
    var restored = try JSONDecoder().decode(HaesolBattle.self,from:encoded(b))
    var hitCount = 0
    for _ in 0..<15 {
      let events = b.advance(seconds:1.0/30,moveX:0,moveY:0)
      restored.advance(seconds:1.0/30,moveX:0,moveY:0)
      hitCount += events.filter { $0.kind == "knifeImpact" }.count
    }
    XCTAssertEqual(hitCount,1)
    XCTAssertEqual(b.enemies[0].hp,300 - 22.5*1.15,accuracy:0.00001)
    XCTAssertEqual(try encoded(b),try encoded(restored))
  }

  func testSteelKnifeLocksOriginalTargetAndLegacyPursuitWaitsForImpact() throws {
    let base = game(6,starter:"knife")
    for form in ["pursuit","thread"] {
      let p = base.player
      var strong = enemy(501,"guard",p.offset(190,0),hp:300)
      var weak = enemy(502,"guard",p.offset(205,0),hp:220)
      strong["stunnedUntil"] = 2000
      weak["stunnedUntil"] = 2000
      var b = try fixture(base) {
        $0["nextSpawn"] = 2000
        $0["skills"] = ["knife":4]
        $0["awakenings"] = ["knife":form]
        $0["enemies"] = [strong,weak]
      }
      let launch = b.advance(seconds:1.0/30,moveX:0,moveY:0)
      XCTAssertTrue(launch.contains { $0.kind=="knife" })
      XCTAssertFalse(launch.contains { $0.kind=="thread" })
      XCTAssertEqual(b.enemies[0].embedded,0)
      var vanished = try fixture(b) { $0["enemies"] = [weak] }
      var events = [HaesolHit]()
      var staleEvents = [HaesolHit]()
      for _ in 0..<18 {
        events += b.advance(seconds:1.0/30,moveX:0,moveY:0)
        staleEvents += vanished.advance(seconds:1.0/30,moveX:0,moveY:0)
      }
      XCTAssertEqual(vanished.enemies[0].hp,220)
      XCTAssertFalse(staleEvents.contains { ["knifeImpact","thread","pursuit"].contains($0.kind) })
      XCTAssertEqual(events.contains { $0.kind=="thread" },form=="thread")
      XCTAssertEqual(b.enemies[0].embedded,form=="pursuit" ? 1 : 0)
      XCTAssertEqual(b.enemies[1].hp < 220,form=="thread")
    }
  }
  func testShutterWarnsBeforeClosingAndReopensWithoutTrappingPlayer() throws {
    let base = game(3)
    let shutter = try XCTUnwrap(base.terrain.first { $0.kind == "shutter" })
    var b = try fixture(base) {
      $0["player"] = ["x": shutter.center.x, "y": shutter.center.y]
      $0["nextSpawn"] = 200
    }
    for _ in 0..<35 { b.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    XCTAssertTrue(b.terrain.first { $0.id == shutter.id }!.warning)
    XCTAssertFalse(b.terrain.first { $0.id == shutter.id }!.closed)
    for _ in 0..<45 { b.advance(seconds: 1.0 / 30, moveX: 1, moveY: 1) }
    XCTAssertTrue(b.terrain.first { $0.id == shutter.id }!.closed)
    for _ in 0..<170 { b.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0) }
    XCTAssertFalse(b.terrain.first { $0.id == shutter.id }!.closed)
  }

  func testFirstBladeTuneChangesNumberOfDrawsAgainstLateFirstGateWolf() throws {
    // 첫 의뢰 9분 시점에 실제 생성되는 늑대 체력. 현재 위치·기술·적 상태가 같은 두 판을 재생한다.
    var wave = try fixture(game()) { $0["elapsed"] = 540 }
    wave.advance(seconds: 0.1, moveX: 0, moveY: 0)
    let health = try XCTUnwrap(wave.enemies.first { $0.kind == "wolf" }).maxHP
    XCTAssertGreaterThan(health, 34)
    XCTAssertLessThanOrEqual(health, 42)
    for rank in 0...1 {
      let base = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw"],
                              startingSkill: "draw", training: rank, seed: 39)
      var battle = try fixture(base) {
        $0["elapsed"] = 540
        $0["nextSpawn"] = 2000
        $0["nextFront"] = 2000
        $0["enemies"] = [enemy(850, "wolf", base.player.offset(95, 0), hp: health)]
      }
      battle.advance(seconds: 0.1, moveX: 0, moveY: 0)
      XCTAssertEqual(try XCTUnwrap(battle.enemies.first?.hp), health - (rank == 0 ? 17 : 20.5), accuracy: 0.0001)
      for _ in 0..<6 { battle.advance(seconds: 0.2, moveX: 0, moveY: 0) }
      XCTAssertEqual(battle.kills, rank == 0 ? 0 : 1)
      for _ in 0..<6 where battle.kills == 0 { battle.advance(seconds: 0.2, moveX: 0, moveY: 0) }
      XCTAssertEqual(battle.kills, 1)
      XCTAssertTrue(battle.enemies.isEmpty)
    }
  }

  func testFirstTrainingRetainsHealthAdvantageAfterIdenticalContact() throws {
    var remaining: [Double] = []
    for rank in 0...1 {
      let base = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw"],
                              startingSkill: "draw", training: rank, seed: 39)
      var battle = try fixture(base) {
        $0["elapsed"] = 60
        $0["nextSpawn"] = 2000
        $0["enemies"] = [enemy(850, "wolf", base.player, hp: 100)]
      }
      battle.advance(seconds: 0.1, moveX: 0, moveY: 0)
      XCTAssertLessThan(battle.hp, base.hp)
      remaining.append(battle.hp)
    }
    XCTAssertGreaterThan(remaining[1], remaining[0])
  }

  func testNewHunterCanFinishActualTenMinuteGateAndReachFirstAwakening() {
    var b = HaesolBattle(
      stageID: 1, difficulty: 0, availableSkills: ["draw", "orbit", "knife"],
      startingSkill: "draw", training: 0, seed: 39)
    let center = b.player
    let order = [
      "awaken.echo", "awaken.duel", "draw", "afterimage", "knife", "focus", "orbit", "resonance",
      "sharpen", "recover", "fortify",
    ]
    var firstAwakening: Double?
    for _ in 0..<4000 where b.outcome == "playing" {
      if !b.cards.isEmpty {
        let healing = b.hp < b.maxHP * 0.55 ? b.cards.first { $0.id == "recover" } : nil
        let id = healing?.id ?? order.first(where: { desired in b.cards.contains { $0.id == desired } }) ?? b.cards[0].id
        b.choose(id)
        if firstAwakening == nil && !b.awakenings.isEmpty { firstAwakening = b.elapsed }
      }
      let angle = b.elapsed * 1.13
      let goal = center.offset(124 * cos(angle), 124 * sin(angle))
      let d = max(1, b.player.distance(to: goal))
      b.advance(seconds: 0.2, moveX: (goal.x - b.player.x) / d, moveY: (goal.y - b.player.y) / d)
    }
    XCTAssertEqual(
      b.outcome, "won", "실제 진행 \(b.elapsed)초, 토벌 \(b.kills), 체력 \(b.hp), 레벨 \(b.battleLevel)")
    XCTAssertEqual(b.elapsed, 600)
    XCTAssertGreaterThan(b.kills, 120)
    XCTAssertNotNil(firstAwakening)
    XCTAssertLessThan(firstAwakening ?? 600, 410)
  }
}
