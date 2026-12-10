import XCTest
@testable import HunterCore

final class HaesolBossArsenalTests: XCTestCase {
  private func roster() -> Set<Int> {
    var ids = Set<Int>()
    for stage in HaesolCampaign.stages {
      ids.insert(HaesolSpecies.select(stage:stage.id,kind:"boss",roll:0,wave:1).index)
      for wave in 1...(stage.duration == 900 ? 2 : 1) {
        ids.insert(HaesolSpecies.select(stage:stage.id,kind:"midboss",roll:0,wave:wave).index)
      }
    }
    return ids
  }

  func testEveryEncounterHasTwoRecognizablyDifferentAttacks() throws {
    let ids = roster()
    XCTAssertEqual(ids.count,22)
    XCTAssertEqual(Set((0..<112).filter { HaesolBossArsenal.loadout(speciesID:$0) != nil }),ids)
    XCTAssertNil(HaesolBossArsenal.loadout(speciesID:nil))
    var names = Set<String>(), footprints = Set<String>()
    for id in ids {
      let kit = try XCTUnwrap(HaesolBossArsenal.loadout(speciesID:id))
      XCTAssertEqual(kit.speciesID,id)
      XCTAssertGreaterThan(kit.ultimate.windup,kit.normal.windup)
      XCTAssertGreaterThan(kit.ultimate.recovery,kit.normal.recovery)
      for skill in [kit.normal,kit.ultimate] {
        XCTAssertTrue(names.insert(skill.name).inserted)
        let zones = skill.blasts(origin:.zero,target:.init(x:200,y:0))
        XCTAssertTrue((1...7).contains(zones.count))
        // 피해량·반지름·유사한 속도차는 제외한다. 모양, 배치와 동시 타격 순서만 비교한다.
        let beats = Set(zones.map(\.delay)).sorted()
        let signature = zones.map { z in
          "\(Int((z.center.x/12).rounded()))/\(Int((z.center.y/12).rounded()))/\(z.innerRadius>0)/\(beats.firstIndex(of:z.delay)!)"
        }.sorted().joined(separator:",")
        XCTAssertTrue(footprints.insert(signature).inserted,skill.name)
        XCTAssertEqual(zones.map(\.delay).min(),skill.windup)
        for z in zones {
          XCTAssertLessThan(z.innerRadius,z.radius)
          XCTAssertGreaterThanOrEqual(z.innerRadius,0)
        }
      }
    }
    XCTAssertEqual(names.count,44)
  }

  func testEverySignatureKeepsItsOwnImpactArtWithReducedMotion() throws {
    for id in roster() {
      for ultimate in [false,true] {
        let expectedSheet = id < 96 ? HaesolBossVisual.materialSheet :
          (ultimate ? HaesolBossVisual.crestSheet : HaesolBossVisual.strikeSheet)
        let expectedCell = id < 96 ? (id/16)*3 + (ultimate ? 2 : 1) : id-96
        let event = HaesolHit(id:981,kind:"bossImpact",from:.zero,to:.init(x:140,y:20),
                              radius:60,damage:12,remaining:0.4,lifetime:0.6,
                              bossStrike:.init(speciesID:id,beat:0,ultimate:ultimate,innerRadius:0))
        let visual = try XCTUnwrap(HaesolCombatVisual(event:event,technique:nil))
        for reduced in [false,true] {
          let layers = visual.render(progress:0.35,reduced:reduced)
          XCTAssertTrue(layers.contains { $0.sheet == expectedSheet && $0.frame == expectedCell && $0.opacity > 0.2 },
                        "종 \(id) · 필살 \(ultimate) · 동작 줄이기 \(reduced)")
          XCTAssertTrue(layers.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.width > 0 && $0.height > 0 })
          XCTAssertTrue(visual.render(progress:1,reduced:reduced).isEmpty)
        }
      }
    }
  }

  func testArenaRotationAndCoincidentPositionsKeepEveryBlastFinite() throws {
    let origin = HaesolPoint(x:100,y:150)
    for id in roster() {
      let kit = try XCTUnwrap(HaesolBossArsenal.loadout(speciesID:id))
      for skill in [kit.normal,kit.ultimate] {
        let east = skill.blasts(origin:origin,target:origin.offset(180,0))
        let south = skill.blasts(origin:origin,target:origin.offset(0,180))
        for (a,b) in zip(east,south) {
          XCTAssertEqual(a.center.x-origin.x,b.center.y-origin.y,accuracy:0.001)
          XCTAssertEqual(a.center.y-origin.y,origin.x-b.center.x,accuracy:0.001)
        }
        for z in skill.blasts(origin:origin,target:origin) {
          XCTAssertTrue(z.center.x.isFinite && z.center.y.isFinite)
        }
      }
    }
  }

  func testEachChoreographyHasAnEscapeAtCloseAndRangedCastDistances() throws {
    let target = HaesolPoint.zero
    for id in roster() {
      let kit = try XCTUnwrap(HaesolBossArsenal.loadout(speciesID:id))
      for skill in [kit.normal,kit.ultimate] {
        for separation in [48.0,145.0,285.0] {
          let zones = skill.blasts(origin:target.offset(-separation,0),target:target)
          // 고리 안에 잠시 머물기와 즉시 빠져나가기를 각각 검사한다.
          let escaped = [0.35,0.8,1.3,1.85,4.0].contains { start in
            (0..<16).contains { sector in
              let a = Double(sector) * .pi / 8
              return zones.allSatisfy { z in
                let travel = max(0,z.delay-start)*130
                let d = target.offset(cos(a)*travel,sin(a)*travel).distance(to:z.center)
                return d > z.radius+13 || (z.innerRadius > 0 && d < z.innerRadius-13)
              }
            }
          }
          XCTAssertTrue(escaped,"\(skill.name) · 시전 거리 \(separation)")
        }
      }
    }
  }
}
