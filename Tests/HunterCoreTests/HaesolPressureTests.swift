import XCTest
@testable import HunterCore

final class HaesolPressureTests: XCTestCase {
  func testFirstMinuteStartsWithVisibleApproachingEnemiesAndKeepsReinforcing() {
    for seed: UInt64 in [11, 39, 88] {
      var run = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw","orbit","knife"],
                             startingSkill: "draw", training: 0, seed: seed)
      let center = run.player
      run.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
      let opening = run.enemies.filter {
        abs($0.position.x - center.x) < 382 && abs($0.position.y - center.y) < 215
      }
      XCTAssertTrue((2...5).contains(opening.count))
      XCTAssertGreaterThanOrEqual(opening.filter { $0.crossingExit == nil }.count, 2)
      XCTAssertEqual(run.hp, run.maxHP)
      run.advance(seconds: 0.25, moveX: 0, moveY: 0)
      let approaching = opening.filter { old in
        run.enemies.first(where: { $0.id == old.id }).map {
          $0.position.distance(to: center) < old.position.distance(to: center) - 7
        } ?? false
      }
      XCTAssertEqual(approaching.count, opening.count)
      var visible: [Int] = []
      for _ in 0..<310 where run.elapsed < 60 && run.outcome == "playing" {
        if let card = run.cards.first { run.choose(card.id) }
        let angle = run.elapsed * 1.13
        let goal = center.offset(124 * cos(angle), 124 * sin(angle))
        let d = max(1, run.player.distance(to: goal))
        run.advance(seconds: 0.25, moveX: (goal.x - run.player.x) / d, moveY: (goal.y - run.player.y) / d)
        visible.append(run.enemies.filter {
          abs($0.position.x - run.player.x) < 382 && abs($0.position.y - run.player.y) < 215
        }.count)
      }
      XCTAssertGreaterThanOrEqual(run.elapsed, 60)
      let median = visible.sorted()[visible.count / 2]
      let fieldCoins = run.salvageCollected + run.drops.reduce(0) { $0 + $1.currencyValue }
      let spentXP = (1..<run.battleLevel).reduce(0) { $0 + HaesolBattle.experienceCost(at: $1) }
      let fieldXP = spentXP + run.xp + run.drops.reduce(0) { $0 + $1.value }
      print("첫 의뢰 1분", seed, "첫 화면", opening.count, "접근", approaching.count,
            "화면 중앙값", median, "토벌", run.kills, "남은 체력", Int(run.hp), "결정", fieldXP, "금화", fieldCoins)
      XCTAssertTrue((5...17).contains(median))
      XCTAssertGreaterThan(run.kills, 25)
      XCTAssertGreaterThan(run.hp, 0)
      XCTAssertLessThan(fieldXP, run.kills)
      XCTAssertLessThanOrEqual(fieldCoins, 3 + Int(run.elapsed) / 15)
    }
  }

  private struct Result {
    var outcome = "", elapsed = 0, kills = 0, peak = 0, hpAtTwoMinutes = -1, killsAtTwoMinutes = -1
    var median = 0, maximum = 0, samples = 0
    var firstDrawDamage: Int?
    var minuteMedians: [Int] = [], minuteLevels: [Int] = []
    var lateCoverage = 0
  }

  private func replay(stage: Int, power: Int, speed: Int, moving: Bool, lateBuild: Bool,
                      first: String = "draw", unlocked: [String]? = nil,
                      evade: Bool = false, restored: HaesolBattle? = nil,
                      checkpoint: ((HaesolBattle) -> Void)? = nil) -> Result {
    let seed: UInt64 = stage == 35 ? 486 : 39
    let skills = stage == 35 ? ["draw","knife","sunset","crescent","smash"] : ["draw","knife","orbit"]
    var b = restored ?? HaesolBattle(stageID:stage,difficulty:0,availableSkills:unlocked ?? skills,startingSkill:first,
                         training:power,seed:seed,speedTraining:speed,hasSun:stage == 35)
    let center = b.player
    var stats = Result(), visible: [Int] = []
    var second = -1, minuteSamples: [Int] = [], occupied: [Int] = []
    let optimized = ["awaken.echo","awaken.corona","awaken.pursuit","draw","knife","sunset",
                     "crescent","smash","afterimage","resonance","focus","fortify","sharpen","recover"]
    let alternative = ["fortify","recover","silk","resonance","orbit","afterimage","draw","knife","sharpen"]
    var steering = HaesolPoint(x: 0, y: 0)
    for tick in 0..<19200 where b.outcome == "playing" {
      if !b.cards.isEmpty {
        let awakenings = evade ? b.cards.map(\.id).filter { $0.hasPrefix("awaken.") } : []
        let order = awakenings + (b.hp < b.maxHP*0.64 ? ["recover"] : []) + (lateBuild ? optimized:alternative)
        b.choose(order.first { id in b.cards.contains { $0.id == id } } ?? b.cards[0].id)
      }
      let a = b.elapsed*1.13
      let anchor = !evade ? center : (b.enemies.first { $0.kind == "boss" }?.position ?? center)
      let goal = anchor.offset(cos(a)*125,sin(a)*124)
      let distance = max(1,b.player.distance(to:goal))
      let preferred = HaesolPoint(x: (goal.x-b.player.x)/distance, y: (goal.y-b.player.y)/distance)
      if evade && moving {
        if tick % 6 == 0 { steering = b.evadeCrowd(preferred: preferred) }
      } else if moving {
        steering = preferred
      }
      b.advance(seconds:1.0/30,moveX:steering.x,moveY:steering.y)
      if stats.firstDrawDamage == nil {
        stats.firstDrawDamage = b.effects.first { $0.kind == "draw" }?.damage
      }
      if stats.hpAtTwoMinutes == -1, b.elapsed >= 120 {
        stats.hpAtTwoMinutes = Int(b.hp)
        stats.killsAtTwoMinutes = b.kills
      }
      stats.peak = max(stats.peak,b.enemies.count)
      let now = Int(b.elapsed)
      if now != second && now < 600 {
        second = now
        if now >= 480 && now % 8 == 0 { checkpoint?(b) }
        let onScreen = b.enemies.filter {
          abs($0.position.x - b.player.x) < 382 && abs($0.position.y - b.player.y) < 215
        }
        minuteSamples.append(onScreen.count)
        if (480..<540).contains(now) {
          let cells = Set(onScreen.map { enemy in
            let column = Int((enemy.position.x - b.player.x + 382) / 95.5)
            let row = Int((enemy.position.y - b.player.y + 215) / 107.5)
            return row * 8 + column
          })
          occupied.append(cells.count)
        }
        if now % 60 == 59 {
          stats.minuteMedians.append(minuteSamples.sorted()[minuteSamples.count / 2])
          stats.minuteLevels.append(b.battleLevel)
          minuteSamples = []
        }
      }
      if (480..<540).contains(b.elapsed) {
        visible.append(b.enemies.filter {
          abs($0.position.x-b.player.x) <= 382 && abs($0.position.y-b.player.y) <= 215
        }.count)
      }
    }
    stats.outcome = b.outcome; stats.elapsed = Int(b.elapsed.rounded()); stats.kills=b.kills
    if !visible.isEmpty { stats.median=visible.sorted()[visible.count/2]; stats.maximum=visible.max() ?? 0 }
    stats.samples=visible.count
    if !occupied.isEmpty { stats.lateCoverage = occupied.sorted()[occupied.count / 2] }
    print("게이트",stage,first,"정비",power,"검집",speed,"이동",moving,"공격선택",lateBuild,stats)
    return stats
  }

  func testChapterPressureFollowsUnlocksInsteadOfCards() {
    var last = 0
    for stage in 1...36 {
      let b = HaesolBattle(stageID:stage,difficulty:0,availableSkills:["draw"],
                           startingSkill:"draw",training:0,seed:88)
      let target = b.invasionTarget(at:480,final:false)
      XCTAssertEqual(b.invasionTarget(at:0,final:false),3)
      XCTAssertEqual(b.invasionTarget(at:60,final:false),24)
      XCTAssertGreaterThanOrEqual(target,last)
      XCTAssertLessThan(b.invasionTarget(at:450,final:false),target)
      XCTAssertLessThan(b.invasionTarget(at:540,final:false),target)
      XCTAssertLessThanOrEqual(b.invasionTarget(at:570,final:true),HaesolBattle.maximumHordeSize)
      if stage == 1 { XCTAssertTrue((200...240).contains(target)) }
      if stage >= 25 { XCTAssertEqual(target,300) }
      last = target
    }
  }

  func testProgressionByOpeningSkill() throws {
    for first in ["draw", "knife", "orbit"] {
      let early = replay(stage:1,power:0,speed:0,moving:true,lateBuild:true,first:first)
      XCTAssertEqual(early.outcome,"won",first)
      XCTAssertTrue((120...180).contains(early.median),first)
      if early.minuteLevels.count >= 6 { XCTAssertTrue((24...32).contains(early.minuteLevels[5]),first) }
      XCTAssertTrue((4...7).contains(early.minuteLevels.first ?? 0),first)
    }
    for (stage, first, count, training) in [(5,"knife",3,1),(13,"crescent",5,2),(25,"sunpin",8,3),(35,"sunset",10,3)] {
      let skills = Array(HaesolBattle.skillIDs.prefix(count))
      // 이전 저장은 원을 그리던 기존 입력 그대로 재생한다. 새 전투에서는 0.2초마다
      // 적과 지형을 피하고, 각성을 우선 선택하며, 보스 등장 시 그 주변으로 이동한다.
      let old = HaesolBattle(stageID:stage,difficulty:0,availableSkills:skills,startingSkill:first,
                             training:training,seed:stage == 35 ? 486 : 39,speedTraining:training,hasSun:stage == 35)
      var data = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String:Any])
      data.removeValue(forKey:"combatRevision")
      let restored = try JSONDecoder().decode(HaesolBattle.self, from:JSONSerialization.data(withJSONObject:data))
      for previous in [true, false] {
        let run = replay(stage:stage,power:training,speed:training,moving:true,lateBuild:true,
                         first:first,unlocked:skills,evade:!previous,restored:previous ? restored : nil)
        let detail = "\(first) 기존 저장 \(previous)"
        XCTAssertEqual(run.outcome,"won",detail)
        XCTAssertGreaterThanOrEqual(run.median,65,detail)
        XCTAssertLessThanOrEqual(run.peak,HaesolBattle.maximumHordeSize + 2,detail)
      }
    }
  }

  func testLateBattleCheckpointRoundTrip() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let writer = HaesolSaveWriter(HaesolRepository(directory:dir))
    var state = HaesolArchive()
    state.runID = UUID()
    var samples = [Double](), peak = 0
    _ = replay(stage:35,power:3,speed:3,moving:true,lateBuild:true) { battle in
      state.battle = battle
      peak = max(peak,battle.enemies.count)
      do {
        let start = DispatchTime.now().uptimeNanoseconds
        writer.checkpoint(state) { XCTFail("주기 저장 실패") }
        samples.append(Double(DispatchTime.now().uptimeNanoseconds - start)/1_000_000)
        // 곧바로 일시정지해도 이전 주기 저장이 최신 기록을 덮지 않아야 한다.
        state.battle?.setPaused(true)
        try writer.store(state)
        var reader = HaesolRepository(directory:dir)
        let saved = try reader.load()
        XCTAssertEqual(reader.revision,samples.count * 2)
        XCTAssertEqual(saved.battle?.paused,true)
        XCTAssertEqual(saved.runID,state.runID)
        XCTAssertEqual(saved.battle?.elapsed,battle.elapsed)
        XCTAssertEqual(saved.battle?.enemies.count,battle.enemies.count)
        XCTAssertEqual(saved.battle?.runReport?.dealt,battle.runReport?.dealt)
      } catch { XCTFail("후반 저장 복구 실패 \(error)") }
    }
    XCTAssertEqual(samples.count,15)
    if samples.count == 15 {
      samples.sort()
      print("35번 작전 후반 저장 요청 반환 \(samples.count)회 · 최대 \(peak)마리 · 중앙값 \(samples[7]) ms · 최대 \(samples[14]) ms")
    }
  }

  func testRecordedEighthMinuteAndFirstUpgradeReplay() {
    let late = replay(stage:35,power:3,speed:3,moving:true,lateBuild:true)
    let skilled = replay(stage:1,power:0,speed:0,moving:true,lateBuild:true)
    let upgraded = replay(stage:1,power:1,speed:0,moving:true,lateBuild:true)
    let passive = replay(stage:1,power:0,speed:0,moving:false,lateBuild:true)
    let build = replay(stage:1,power:1,speed:0,moving:true,lateBuild:false)
    XCTAssertEqual(late.outcome,"won")
    XCTAssertEqual(late.samples,1800)
    XCTAssertGreaterThanOrEqual(late.median,65)
    XCTAssertGreaterThanOrEqual(late.maximum,90)
    XCTAssertLessThanOrEqual(late.peak,HaesolBattle.maximumHordeSize + 2)
    XCTAssertEqual(skilled.outcome,"won")
    XCTAssertGreaterThanOrEqual(skilled.median, 120)
    XCTAssertGreaterThanOrEqual(skilled.lateCoverage, 24)
    XCTAssertEqual(skilled.minuteLevels.count, 10)
    if skilled.minuteLevels.count == 10, let first = skilled.minuteLevels.first, let last = skilled.minuteLevels.last {
      XCTAssertTrue((4...7).contains(first))
      XCTAssertTrue((8...12).contains(skilled.minuteLevels[1]))
      XCTAssertTrue((25...31).contains(skilled.minuteLevels[5]))
      XCTAssertTrue((25...50).contains(last))
    }
    XCTAssertEqual(upgraded.outcome,"won")
    XCTAssertEqual(passive.outcome,"lost")
    // 실제 발도 피해와 처치 수를 비교한다. 남은 체력은 서로 다른 회복 카드 선택에도 영향을 받는다.
    XCTAssertEqual(skilled.firstDrawDamage,17)
    XCTAssertEqual(upgraded.firstDrawDamage,21)
    XCTAssertGreaterThan(upgraded.hpAtTwoMinutes, 0)
    XCTAssertGreaterThanOrEqual(upgraded.killsAtTwoMinutes,skilled.killsAtTwoMinutes)
    XCTAssertEqual(build.outcome,"won")
    XCTAssertNotEqual(build.kills,upgraded.kills)
  }

  // 자동 공격을 확인하려고 잠시 멈췄다가 같은 길로 다시 달리는 한 손 조작.
  // 목표 좌표를 추적하지 않고 조이스틱 입력을 고정하므로 두 판의 입력이 같다.
  private func firstPatrol(_ archive: HaesolArchive, interval: Int, stick: Double, legacy: Bool = false) throws -> HaesolBattle {
    var battle = HaesolBattle(stageID: archive.briefingStage ?? 1, difficulty: archive.difficulty,
                              availableSkills: archive.loadout,
                              startingSkill: archive.startingSkill, training: archive.profile.powerRank,
                              seed: 39, speedTraining: archive.profile.speedRank)
    if legacy {
      // 침공 기능 도입 전 481f680 엔진이 생성한 실제 초기 출격이다(1번, 시드 39).
      let file = URL(fileURLWithPath:#filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/haesol-481f680-first-patrol-rank\(archive.profile.powerRank).json")
      battle = try JSONDecoder().decode(HaesolBattle.self, from: Data(contentsOf:file))
      XCTAssertEqual(battle.worldWidth, 2420)
      XCTAssertNil(battle.stations)
      XCTAssertEqual(battle.skillCap, 4)
    }
    // 재료를 챙기려고 지나온 길을 되짚는다. 추격대가 남은 길로 진입할 때는 포위될 수 있다.
    let directions = [(stick, 0.0), (-stick, 0.0)]
    // 처음 보는 기술부터 익히고, 이후 선호 무기(발도)를 올린다. 조합 공략은 사용하지 않는다.
    let cardOrder = ["draw", "orbit", "knife", "fortify", "recover"]
    for tick in 0..<18030 where battle.outcome == "playing" {
      if !battle.cards.isEmpty {
        let newSkills = archive.loadout.filter { battle.skills[$0] == nil }
        let order = (battle.hp < battle.maxHP * 0.60 ? ["recover"] : []) + newSkills + cardOrder
        battle.choose(order.first { id in battle.cards.contains { $0.id == id } } ?? battle.cards[0].id)
      }
      let segment = tick / (30 * interval)
      let (x, y) = segment.isMultiple(of: 2) ? directions[(segment / 2) % directions.count] : (0.0, 0.0)
      battle.advance(seconds: 1.0 / 30, moveX: x, moveY: y)
    }
    return battle
  }

  func testNewPatrolTrainingAndRetry() throws {
    for (interval, stick) in [(3,0.55), (6,0.55), (12,0.55), (3,0.25), (6,0.1)] {
      var archive = HaesolArchive()
      let first = try firstPatrol(archive, interval: interval, stick: stick)
      print("첫 순찰",interval,stick,first.outcome,Int(first.elapsed),Int(first.hp),first.runReport?.lastHit ?? "")
      XCTAssertEqual(first.outcome, "won")
      XCTAssertEqual(first.elapsed, 600)
      XCTAssertGreaterThanOrEqual(first.eliteKills, 5)
      XCTAssertGreaterThan(first.salvageCollected, 0)
      archive.battle = first
      archive.runID = UUID()
      XCTAssertTrue(archive.settleBattle(won: true))
      let receipt = try XCTUnwrap(archive.receipt)
      XCTAssertTrue(receipt.first)
      XCTAssertEqual(receipt.fieldCoins, first.salvageCollected)
      XCTAssertGreaterThanOrEqual(receipt.coins, 18)
      let before = archive.profile.coins
      XCTAssertTrue(archive.profile.train("power"))
      XCTAssertEqual(archive.profile.coins, before - 18)
      XCTAssertEqual(archive.profile.powerRank, 1)
      XCTAssertEqual(archive.profile.speedRank, 0)
      XCTAssertTrue(archive.prepareRetry())
      XCTAssertEqual(archive.briefingStage, 1)
      let retry = try firstPatrol(archive, interval: interval, stick: stick)
      XCTAssertEqual(retry.outcome, "won")
      XCTAssertEqual(retry.elapsed, 600)
      archive.briefingStage = nil
      archive.battle = retry
      archive.runID = UUID()
      XCTAssertTrue(archive.settleBattle(won: true))
      XCTAssertTrue(archive.profile.cleared.contains(1))
      XCTAssertEqual(archive.receipt?.first, false)
    }
  }

  func testLegacyFirstPatrolPaysForBladeAndRetry() throws {
    // 회전검으로 양옆 대열을 정리하는 기존 세 동선과 포위망을 짧게만 왕복하는 초보 동선을 비교한다.
    let patrols = [(3, 0.55, true), (6, 0.55, true), (12, 0.55, true), (3, 0.25, false), (6, 0.1, false)]
    for (interval, stick, clearedFirstTry) in patrols {
      var archive = HaesolArchive()
      let initial = try firstPatrol(archive, interval: interval, stick: stick, legacy: true)
      XCTAssertEqual(initial.outcome, clearedFirstTry ? "won" : "lost")
      archive.battle = initial
      archive.runID = UUID()
      XCTAssertTrue(archive.settleBattle(won: initial.outcome == "won"))
      let receipt = try XCTUnwrap(archive.receipt)
      XCTAssertEqual(receipt.first, clearedFirstTry)
      XCTAssertEqual(receipt.fieldCoins, initial.salvageCollected)
      XCTAssertGreaterThan(receipt.fieldCoins, 0)
      XCTAssertGreaterThanOrEqual(receipt.coins, 18)
      let before = archive.profile.coins
      XCTAssertTrue(archive.profile.train("power"))
      XCTAssertEqual(archive.profile.coins, before - 18)
      XCTAssertEqual(archive.profile.powerRank, 1)
      XCTAssertEqual(archive.profile.speedRank, 0)
      XCTAssertTrue(archive.prepareRetry())
      XCTAssertEqual(archive.briefingStage, 1)
      let retry = try firstPatrol(archive, interval: interval, stick: stick, legacy: true)
      XCTAssertEqual(retry.outcome, "won")
      XCTAssertEqual(retry.elapsed, 600, accuracy: 0.0001)
      archive.briefingStage = nil
      archive.battle = retry
      archive.runID = UUID()
      XCTAssertTrue(archive.settleBattle(won: true))
      XCTAssertTrue(archive.profile.cleared.contains(1))
      XCTAssertEqual(archive.receipt?.first, !clearedFirstTry)
      print("초보 순찰", interval, "초, 스틱", stick, "처음", initial.outcome, Int(initial.elapsed), initial.kills,
            "회수 수당", receipt.fieldCoins, "정산", receipt.coins, "재도전", retry.outcome,
            Int(retry.elapsed), retry.kills, "남은 체력", Int(retry.hp))
    }
  }
}
