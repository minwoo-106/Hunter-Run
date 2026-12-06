import XCTest

@testable import HunterCore

final class HaesolCompanionTests: XCTestCase {
  private var game: HaesolBattle {
    HaesolBattle(
      stageID: 24, difficulty: 0, availableSkills: ["draw"], startingSkill: "draw", training: 0,
      seed: 18)
  }

  private func fixture(_ edit: (inout [String: Any]) -> Void) throws -> HaesolBattle {
    var dict = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
    edit(&dict)
    return try JSONDecoder().decode(
      HaesolBattle.self, from: JSONSerialization.data(withJSONObject: dict))
  }

  func testSupportUsesTheDisplayedFormationAndKeepsRoleTargetsAndPower() throws {
    // 24작전의 훈련 전 결계와 훈련으로 결계를 모두 해제한 경우를 각각 검증한다.
    try verifySupport(rank:0, multiplier:0.76)
    try verifySupport(rank:2, multiplier:1)
  }

  private func verifySupport(rank: Int, multiplier: Double) throws {
    for ally in HaesolCompanion.allCases {
      let hero = game.player
      let target = hero.offset(35, 0)
      var battle = try fixture {
        $0["training"] = rank
        $0["speedTraining"] = rank
        $0["hp"] = 60
        $0["nextAlly"] = 0
        $0["nextSpawn"] = 2000
        $0["nextSkill"] = ["draw": 2000]
        $0["allySequence"] = ally.rawValue
        $0["enemies"] = [
          [
            "id": 800, "kind": "boss", "position": ["x": target.x, "y": target.y], "radius": 14,
            "hp": 400, "maxHP": 400, "attackAt": 2000, "chargeUntil": 0, "stunnedUntil": 2000,
            "mark": 0, "phase": 0, "embedded": 0, "markAngle": 0,
          ]
        ]
      }
      let events = battle.advance(seconds: 1.0 / 30, moveX: 0, moveY: 0)
      let effect = try XCTUnwrap(events.first { $0.kind == ally.skill })
      XCTAssertEqual(effect.from, ally.feet(in: battle))
      XCTAssertEqual(effect.lifetime, ally.duration)
      if ally == .warrior || ally == .cleric {
        XCTAssertEqual(effect.to, hero)
      } else {
        XCTAssertEqual(effect.to, target)
      }
      let damage = [20.0, 28.0, 27.0, 0.0][ally.rawValue] * multiplier
      XCTAssertEqual(battle.enemies[0].hp, 400 - damage)
      XCTAssertEqual(battle.hp, ally == .cleric ? 69 : 60)
      let visual = try XCTUnwrap(HaesolCombatVisual(event:effect,technique:nil))
      // 이미 적용된 기술을 저장에서 이어볼 때 몸짓과 착탄 그림이 두 번째 피해를 내면 안 된다.
      for frame in 0..<21 {
        if frame==3 {
          battle = try JSONDecoder().decode(HaesolBattle.self,from:JSONEncoder().encode(battle))
        }
        for reduced in [true,false] {
          _ = visual.sample(progress:Double(frame)/21,reduced:reduced)
          _ = ally.supportPose(action:effect,reduced:reduced)
        }
        let again = battle.advance(seconds:1.0/30,moveX:0,moveY:0)
        XCTAssertFalse(again.contains{$0.kind==ally.skill})
      }
      XCTAssertEqual(battle.player,hero)
      XCTAssertEqual(battle.enemies[0].hp,400-damage)
      XCTAssertEqual(battle.hp,ally == .cleric ? 69 : 60)
    }
  }

  func testSupportPosesReadInBothDirectionsAndStayGroundedWithReducedMotion() {
    let feet=HaesolPoint(x:100,y:120)
    for role in HaesolCompanion.allCases {
      for progress in [0.0,0.16,0.26,0.45,0.74,0.98] {
        func pose(_ sign:Double,_ reduced:Bool) -> HaesolSupportPose {
          let hit=HaesolHit(id:9,kind:role.skill,from:feet,to:feet.offset(sign*90,18),
                            radius:50,damage:0,remaining:role.duration*(1-progress),lifetime:role.duration)
          return role.supportPose(action:hit,reduced:reduced)
        }
        let left=pose(-1,false),right=pose(1,false),quiet=pose(-1,true)
        XCTAssertEqual(left.facing,-1);XCTAssertEqual(right.facing,1)
        XCTAssertEqual(left.offset.x,-right.offset.x,accuracy:0.0001)
        XCTAssertEqual(left.rotation,-right.rotation,accuracy:0.0001)
        XCTAssertEqual(left.offset.y,right.offset.y)
        XCTAssertLessThanOrEqual(abs(right.offset.y),1.5)
        XCTAssertEqual(quiet.offset,.zero);XCTAssertEqual(quiet.rotation,0)
        XCTAssertEqual(quiet.facing,left.facing);XCTAssertEqual(quiet.usesActionArt,left.usesActionArt)
        if progress==0.26 {
          switch role {
          case .warrior: XCTAssertGreaterThan(right.offset.x,4);XCTAssertTrue(right.usesActionArt)
          case .archer: XCTAssertLessThan(right.offset.x,-3);XCTAssertTrue(right.usesActionArt)
          case .mage: XCTAssertGreaterThan(right.rotation,0.09);XCTAssertFalse(right.usesActionArt)
          case .cleric: XCTAssertLessThan(right.offset.x,0.6);XCTAssertFalse(right.usesActionArt)
          }
        }
      }
    }
  }

  func testTheFourSupportEffectsLaunchAtWeaponAndLandAtTheRealTarget() throws {
    let feet=HaesolPoint(x:100,y:130)
    for side in [-1.0,1.0] {
      for role in HaesolCompanion.allCases {
        let target=feet.offset(side*162,36), hand=role.weapon(from:feet,toward:target)
        let radius=[68.0,7,60,52][role.rawValue], sheet=50+role.rawValue*2
        let hit=HaesolHit(id:7,kind:role.skill,from:feet,to:target,radius:radius,damage:0,
                          remaining:role.duration,lifetime:role.duration)
        let visual=try XCTUnwrap(HaesolCombatVisual(event:hit,technique:nil))
        let contact=role == .archer ? target.offset(0,-20) : target
        for t in [0.0,0.10,0.28,0.49,0.72] {
          let art=visual.sample(progress:t,reduced:false)
          XCTAssertLessThanOrEqual(art.count,3)
          XCTAssertTrue(art.allSatisfy{$0.sheet==sheet || $0.sheet==sheet+1})
          let impact=try XCTUnwrap(art.first{$0.sheet==sheet+1})
          XCTAssertEqual(impact.x,contact.x,accuracy:0.001);XCTAssertEqual(impact.y,contact.y,accuracy:0.001)
          let quiet=visual.sample(progress:t,reduced:true)
          XCTAssertEqual(quiet.map(\.sheet),[sheet+1]);XCTAssertEqual(quiet.first?.frame,2)
          let source=art.first{$0.sheet==sheet}
          if t==0 {
            let stamp=try XCTUnwrap(source)
            let tipFraction:Double=role == .archer ? 0.41 : role == .mage ? 0.33 : 0
            XCTAssertEqual(stamp.x+cos(stamp.angle)*stamp.width*tipFraction,hand.x,accuracy:0.001)
            XCTAssertEqual(stamp.y+sin(stamp.angle)*stamp.width*tipFraction,hand.y,accuracy:0.001)
          }
          if t==0.72 && role != .archer { XCTAssertEqual(impact.width,2*radius,accuracy:0.001) }
          if t==0.28 && role == .archer {
            let arrow=try XCTUnwrap(source)
            XCTAssertEqual(arrow.x+cos(arrow.angle)*arrow.width*0.41,contact.x,accuracy:0.001)
            XCTAssertEqual(arrow.y+sin(arrow.angle)*arrow.width*0.41,contact.y,accuracy:0.001)
          }
          if t==0.28 && role == .mage { XCTAssertNil(source) }
        }
      }
    }
  }

  func testFormationStaysSeparatedAndWeaponFollowsFacingAtWorldEdges() throws {
    for x in [13.0, game.player.x, game.worldWidth - 13] {
      for y in [13.0, game.player.y, game.worldHeight - 13] {
        let battle = try fixture { $0["player"] = ["x": x, "y": y] }
        var feet: [HaesolPoint] = []
        for ally in HaesolCompanion.allCases {
          let p = ally.feet(in: battle)
          XCTAssertTrue(feet.allSatisfy { $0.distance(to: p) > 80 })
          XCTAssertGreaterThanOrEqual(p.x, 18)
          XCTAssertLessThanOrEqual(p.x, battle.worldWidth - 18)
          XCTAssertGreaterThanOrEqual(p.y, 18)
          XCTAssertLessThanOrEqual(p.y, battle.worldHeight - 18)
          let left = ally.weapon(from: p, toward: p.offset(-30, 0))
          let right = ally.weapon(from: p, toward: p.offset(30, 0))
          XCTAssertEqual(p.x - left.x, right.x - p.x, accuracy: 0.00001)
          XCTAssertEqual(left.y, right.y)
          XCTAssertGreaterThan(p.y - left.y, 30)
          feet.append(p)
        }
      }
    }
  }

  func testHealCrownFollowsMovingHunterWithoutMovingTheCastingHand() throws {
    let feet=HaesolPoint(x:130,y:90), initial=feet.offset(-90,-25)
    let role=HaesolCompanion.cleric, hand=role.weapon(from:feet,toward:initial)
    let event=HaesolHit(id:17,kind:role.skill,from:feet,to:initial,radius:52,damage:0,remaining:0.6,lifetime:0.6)
    var visual=try XCTUnwrap(HaesolCombatVisual(event:event,technique:nil))
    for destination in [feet.offset(50,30),feet.offset(-12,100)] {
      visual.updatePath(from:feet,to:destination)
      let normal=visual.sample(progress:0,reduced:false)
      let petals=try XCTUnwrap(normal.first{$0.sheet==56})
      XCTAssertEqual(petals.x,hand.x);XCTAssertEqual(petals.y,hand.y)
      for reduced in [false,true] {
        let crown=try XCTUnwrap(visual.sample(progress:0.5,reduced:reduced).first{$0.sheet==57})
        XCTAssertEqual(crown.x,destination.x);XCTAssertEqual(crown.y,destination.y)
      }
    }
    XCTAssertEqual(event.to,initial)
  }

  func testCrowdCullingKeepsFourActiveCompanionEventsAndDropsOrdinarySparksFirst() throws {
    let hero=game.player, point=["x":hero.x,"y":hero.y]
    var b=try fixture { state in
      state["nextAlly"]=2000;state["nextSpawn"]=2000;state["nextSkill"]=["draw":2000]
      let roles=HaesolCompanion.allCases
      let kinds=roles.map(\.skill)+Array(repeating:"resonance",count:150)+Array(repeating:"hit",count:15)+Array(repeating:"kill",count:15)
      state["effects"]=kinds.enumerated().map { i,k -> [String:Any] in
        let life=i<roles.count ? roles[i].duration : 1.0
        return ["id":1000+i,"kind":k,"from":point,"to":point,"radius":52,"damage":0,"remaining":life,"lifetime":life]
      }
    }
    b.advance(seconds:1.0/30,moveX:0,moveY:0)
    XCTAssertLessThanOrEqual(b.effects.count,140)
    XCTAssertFalse(b.effects.contains{$0.kind=="hit" || $0.kind=="kill"})
    for role in HaesolCompanion.allCases {
      XCTAssertEqual(b.effects.filter{$0.kind==role.skill}.count,1)
    }
    for _ in 0..<20 { b.advance(seconds:1.0/30,moveX:0,moveY:0) }
    XCTAssertFalse(b.effects.contains{HaesolCompanion(skill:$0.kind) != nil})
  }

  func testWarriorKeepsOriginalStunWindowAndDamageOnOrdinaryEnemies() throws {
    let p=game.player
    var b=try fixture { state in
      state["nextAlly"]=0;state["nextSpawn"]=2000;state["nextSkill"]=["draw":2000]
      state["enemies"]=[["id":800,"kind":"guard","position":["x":p.x+42,"y":p.y],"radius":14,
                         "hp":400,"maxHP":400,"attackAt":2000,"chargeUntil":0,"stunnedUntil":0,
                         "mark":0,"phase":0,"embedded":0,"markAngle":0]]
    }
    b.advance(seconds:1.0/30,moveX:0,moveY:0)
    XCTAssertEqual(b.enemies[0].hp,380)
    XCTAssertEqual(b.enemies[0].stunnedUntil,b.elapsed+1.5,accuracy:0.0001)
    let point=b.enemies[0].position
    for _ in 0..<24 { b.advance(seconds:1.0/30,moveX:0,moveY:0) }
    XCTAssertEqual(b.enemies[0].position,point);XCTAssertEqual(b.enemies[0].hp,380)
  }
}
