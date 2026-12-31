import XCTest

@testable import HunterCore

final class HaesolBattleBalanceTests: XCTestCase {
  /// 일반 난도 첫 도전 또는 이미 해당 장을 끝낸 뒤의 도전을 실세이브 규칙으로 준비한다.
  private func qualifiedProfile(for stage: HaesolStage, difficulty: Int) throws -> HaesolProfile {
    var profile = HaesolProfile()
    let lastClear = difficulty == 2 ? stage.chapter * 6 : stage.id - 1
    for gate in HaesolCampaign.stages.prefix(lastClear) {
      while !profile.canEnter(gate, difficulty: 0) {
        let previous = try XCTUnwrap(HaesolCampaign.stages.first { $0.id == gate.id - 1 })
        _ = try XCTUnwrap(
          profile.settle(
            runID: UUID(), stage: previous, difficulty: 0, victory: true, elapsed: previous.duration
          ))
      }
      _ = try XCTUnwrap(
        profile.settle(
          runID: UUID(), stage: gate, difficulty: 0, victory: true, elapsed: gate.duration))
      for id in ["power", "speed", "stake", "smash", "guardblade"] { _ = profile.train(id) }
    }
    while profile.level < stage.levelRequirement {
      let previous = try XCTUnwrap(HaesolCampaign.stages.first { $0.id == stage.id - 1 })
      _ = try XCTUnwrap(
        profile.settle(
          runID: UUID(), stage: previous, difficulty: 0, victory: true, elapsed: previous.duration))
    }
    XCTAssertTrue(profile.canEnter(stage, difficulty: difficulty))
    return profile
  }

  func testCampaignVeteranCanFinishFiveCompleteRunsWithEarnedLoadout() throws {
    let cases = [(12, 0), (24, 0), (30, 0), (36, 0), (30, 2)]
    for (stageID, difficulty) in cases {
      let stage = try XCTUnwrap(HaesolCampaign.stages.first { $0.id == stageID })
      let profile = try qualifiedProfile(for: stage, difficulty: difficulty)
      var battle = HaesolBattle(
        stageID: stageID, difficulty: difficulty, availableSkills: profile.skills,
        startingSkill: "draw", training: profile.powerRank, seed: UInt64(451 + stageID),
        speedTraining: profile.speedRank, hasSun: profile.hasSunrise)
      let center = battle.player
      let priorities = [
        "draw", "afterimage", "orbit", "knife", "focus", "resonance", "sharpen", "fortify",
      ]
      var firstAwakening: Double?
      var bossDefeat: Double?
      var minimumHP = battle.hp
      var lateVisible: [Int] = []
      var peakEnemies = 0
      for _ in 0..<5500 where battle.outcome == "playing" {
        if !battle.cards.isEmpty {
          let healing =
            battle.hp < battle.maxHP * 0.55 ? battle.cards.first { $0.id == "recover" } : nil
          let awakening = battle.cards.first { $0.id.hasPrefix("awaken.") }
          let ranked = priorities.compactMap { id in battle.cards.first { $0.id == id } }.first
          battle.choose((awakening ?? healing ?? ranked ?? battle.cards[0]).id)
          if firstAwakening == nil, !battle.awakenings.isEmpty { firstAwakening = battle.elapsed }
        }
        if battle.sunReady,
          let boss = battle.enemies.first(where: {
            $0.kind == "boss" && $0.position.distance(to: battle.player) <= 255
          })
        {
          battle.castSun(at: boss.position)
        }
        let angle = battle.elapsed * 1.13
        // 숙련자 검증은 모든 난도에서 적을 피하고 보스가 이동하면 교전 위치를 따라간다.
        let anchor = battle.enemies.first { $0.kind == "boss" }?.position ?? center
        let goal = anchor.offset(124 * cos(angle), 124 * sin(angle))
        let d = max(1, battle.player.distance(to: goal))
        let preferred = HaesolPoint(
          x: (goal.x - battle.player.x) / d, y: (goal.y - battle.player.y) / d)
        let steering = battle.evadeCrowd(preferred: preferred)
        battle.advance(seconds: 0.2, moveX: steering.x, moveY: steering.y)
        peakEnemies = max(peakEnemies, battle.enemies.count)
        if (780..<840).contains(battle.elapsed) {
          lateVisible.append(battle.enemies.filter {
            abs($0.position.x - battle.player.x) <= 382 && abs($0.position.y - battle.player.y) <= 215
          }.count)
        }
        minimumHP = min(minimumHP, battle.hp)
        if bossDefeat == nil, battle.isFinalTargetDefeated { bossDefeat = battle.elapsed }
      }
      let report =
        "\(stageID)번 난도 \(difficulty) / \(battle.outcome) \(Int(battle.elapsed))초 / 토벌 \(battle.kills) / 최저 체력 \(Int(minimumHP)) / 각성 \(Int(firstAwakening ?? -1))초 / 통솔자 격파 \(Int(bossDefeat ?? -1))초 / 호위 \(battle.escortCount) / 해오름 \(battle.sunUsed) / 훈련 \(profile.powerRank),\(profile.speedRank)"
      print(report)
      XCTAssertLessThanOrEqual(peakEnemies, HaesolBattle.maximumHordeSize + 2 + difficulty * 8)
      XCTAssertFalse(lateVisible.isEmpty)
      if !lateVisible.isEmpty {
        print("13분대", stageID, "난도", difficulty, "화면 중앙값", lateVisible.sorted()[lateVisible.count / 2],
              "최대", lateVisible.max() ?? 0, "전장 최대", peakEnemies)
      }
      XCTAssertEqual(battle.outcome, "won", report)
      XCTAssertEqual(battle.elapsed, stage.duration, accuracy: 0.000001, report)
      XCTAssertNotNil(firstAwakening, report)
      if stageID == 36 {
        XCTAssertEqual(battle.escortCount, 4, report)
      } else {
        XCTAssertNotNil(bossDefeat, report)
      }
      if stageID >= 24 { XCTAssertTrue(battle.sunUsed, report) }
    }
  }
}

extension HaesolBattle {
  /// 화면에 보이는 적과 예고선, 지형만 읽고 다음 한 걸음을 고른다.
  func evadeCrowd(preferred: HaesolPoint) -> HaesolPoint {
    let battle = self
    let nearby = battle.enemies.filter { battle.player.distance(to: $0.position) < 210 }
    guard !nearby.isEmpty else { return preferred }
    var best = preferred
    var bestScore = -Double.infinity
    for i in 0..<16 {
      let angle = Double(i) * .pi / 8
      let direction = HaesolPoint(x: cos(angle), y: sin(angle))
      let end = battle.player.offset(direction.x * 74, direction.y * 74)
      var score = 22 * (direction.x * preferred.x + direction.y * preferred.y)
      if end.x < 22 || end.x > battle.worldWidth - 22 || end.y < 22
        || end.y > battle.worldHeight - 22
      {
        continue
      }
      if battle.terrain.contains(where: {
        $0.closed && abs(end.x - $0.center.x) < $0.width / 2 + 15
          && abs(end.y - $0.center.y) < $0.height / 2 + 15
      }) {
        continue
      }
      for e in nearby {
        let clearance = e.position.distanceToLine(battle.player, end) - e.radius
        score -= max(0, 42 - clearance) * 1.4
        score -= max(0, 82 - end.distance(to: e.position)) * 0.75
        if let target = e.warningTarget {
          score -= max(0, 40 - end.distanceToLine(e.position, target)) * 1.7
        }
      }
      if score > bestScore {
        bestScore = score
        best = direction
      }
    }
    return best
  }
}
