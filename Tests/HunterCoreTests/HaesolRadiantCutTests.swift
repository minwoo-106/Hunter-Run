import XCTest
@testable import HunterCore

final class HaesolRadiantCutTests: XCTestCase {
  private let field = HaesolViewport(size: CGSize(width: 800, height: 430))

  private func battle(_ positions: [(Double,Double)], at origin: HaesolPoint? = nil) throws -> HaesolBattle {
    let run = HaesolBattle(stageID: 25, difficulty: 0, availableSkills: ["guardblade"],
                           startingSkill: "guardblade", training: 0, seed: 42)
    let p = origin ?? run.player
    var state = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as? [String:Any])
    state["player"] = ["x": p.x, "y": p.y]
    state["nextSpawn"] = 100
    state["terrain"] = []
    state["nextID"] = 500
    state["enemies"] = positions.enumerated().map { i, pos -> [String:Any] in
      ["id": 100+i, "kind": "guard", "position": ["x": p.x+pos.0, "y": p.y+pos.1],
       "hp": 200, "maxHP": 200, "radius": 10, "attackAt": 90, "chargeUntil": 0,
       "stunnedUntil": 90, "mark": 0, "markAngle": 0, "phase": 0, "embedded": 0]
    }
    return try JSONDecoder().decode(HaesolBattle.self, from: JSONSerialization.data(withJSONObject: state))
  }

  func testBothDirectionsClipOnScreenAndHitOnce() throws {
    let slope = tan(0.437)
    var run = try battle([(0,60),(-260,60+260*slope),(399,60-399*slope),
                          (401,60-401*slope),(220,100),(-335,60+335*slope)])
    let events = run.advance(seconds: 0.2, moveX: 0, moveY: 0, viewport: field)
    let cuts = events.filter { $0.kind == "guardblade" }
    XCTAssertEqual(cuts.count, 1)
    let cut = try XCTUnwrap(cuts.first)
    XCTAssertEqual(cut.from.y, run.player.y+215, accuracy: 0.00001)
    XCTAssertEqual(cut.to.x, run.player.x+400, accuracy: 0.00001)
    for foe in run.enemies {
      XCTAssertEqual(foe.hp, foe.id <= 102 ? 200-17*0.78 : 200, accuracy: 0.001, "적 번호 \(foe.id)")
    }
    XCTAssertEqual(run.enemies.count, 6)
    let visual = try XCTUnwrap(HaesolCombatVisual(event: cut, technique: nil))
    for reduced in [true,false] {
      for n in 0..<8 {
        let frame = try XCTUnwrap(visual.sample(progress: Double(n)/8, reduced: reduced).first)
        XCTAssertEqual(frame.sheet, 58)
        XCTAssertEqual(frame.frame, reduced ? 2 : n)
        XCTAssertEqual(frame.width, cut.from.distance(to:cut.to), accuracy: 0.0001)
        XCTAssertEqual(frame.x, (cut.from.x+cut.to.x)/2, accuracy: 0.0001)
        XCTAssertEqual(frame.y, (cut.from.y+cut.to.y)/2, accuracy: 0.0001)
        XCTAssertEqual(frame.angle, -0.437, accuracy: 0.0001)
      }
    }
  }

  func testOffscreenCenterCannotTriggerEvenIfBodyOverlaps() throws {
    var run = try battle([(0,-216),(0,216),(401,0),(-401,0)])
    let events = run.advance(seconds: 0.1, moveX: 0, moveY: 0, viewport: field)
    XCTAssertFalse(events.contains { $0.kind == "guardblade" })
    XCTAssertTrue(run.enemies.allSatisfy { $0.hp == 200 })
  }

  func testMapEdgeAndAspectRatioUseCameraNotPlayerRadius() throws {
    var run = try battle([(680,30)], at: .init(x: 42,y: 54))
    XCTAssertEqual(field.bounds(in: run), CGRect(x: 0, y: 0, width: 800, height: 430))
    var narrow = run
    narrow.advance(seconds: 0.05, moveX: 0, moveY: 0, viewport: .init(size: CGSize(width: 600,height: 430)))
    XCTAssertEqual(narrow.enemies.first?.hp, 200)
    run.advance(seconds: 0.05, moveX: 0, moveY: 0, viewport: field)
    XCTAssertLessThan(try XCTUnwrap(run.enemies.first).hp, 200)
  }

  func testCornerAndGrazingRadius() throws {
    let run = try battle([(0,90)])
    let bounds = field.bounds(in:run)
    for x in [bounds.minX,bounds.maxX] {
      for y in [bounds.minY,bounds.maxY] {
        let path = HaesolRadiantCut(through: .init(x:x,y:y), in:bounds, rank:4)
        XCTAssertGreaterThan(path.start.distance(to:path.end),400)
        XCTAssertEqual(HaesolPoint(x:x,y:y).distanceToLine(path.start,path.end),0,accuracy:0.001)
      }
    }
    let path = HaesolRadiantCut(through: run.player, in:bounds, rank:1)
    var foe = try XCTUnwrap(run.enemies.first)
    for d in [21.99,22.01] {
      foe.position = run.player.offset(sin(0.437)*d,cos(0.437)*d)
      XCTAssertEqual(path.touches(foe),d < 22)
    }
  }

  func testSweepVariesAcrossCastsAndSurvivesRestore() throws {
    var run = try battle([(32,40),(-210,80),(245,115)])
    var angles = Set<Int>()
    for _ in 0..<4 {
      let events = run.advance(seconds:0.1,moveX:0,moveY:0,viewport:field)
      for e in events where e.kind == "guardblade" {
        angles.insert(Int(atan2(e.to.y-e.from.y,e.to.x-e.from.x)*100))
      }
    }
    run = try JSONDecoder().decode(HaesolBattle.self,from:JSONEncoder().encode(run))
    for _ in 0..<55 {
      let events = run.advance(seconds:0.1,moveX:0,moveY:0,viewport:field)
      for e in events where e.kind == "guardblade" {
        angles.insert(Int(atan2(e.to.y-e.from.y,e.to.x-e.from.x)*100))
      }
    }
    XCTAssertGreaterThanOrEqual(angles.count,3)
    for n in 0..<6 {
      let rect = field.bounds(in:run)
      for p in [run.player,HaesolPoint(x:rect.minX,y:rect.maxY),HaesolPoint(x:rect.minX,y:rect.minY)] {
        let cut = HaesolRadiantCut(through:p,in:rect,rank:4,sweep:n)
        XCTAssertLessThan(p.distanceToLine(cut.start,cut.end),0.001)
        XCTAssertGreaterThan(cut.start.distance(to:cut.end),200)
        for point in [cut.start,cut.end] {
          XCTAssertTrue(HaesolRadiantCut.visible(point,in:rect.insetBy(dx:-0.001,dy:-0.001)))
        }
      }
    }
  }

  func testPrismHasOwnCutBeforeAnyProjectile() throws {
    var run = try battle([(0,60)])
    let event = try XCTUnwrap(run.advance(seconds:0.1,moveX:0,moveY:0,viewport:field).first { $0.kind == "guardblade" })
    let skill = HaesolSkillEffect(event:event.kind,skills:["guardblade":4],awakenings:["guardblade":"mirror"])
    let art = try XCTUnwrap(HaesolCombatVisual(event:event,technique:skill))
    let stamp = try XCTUnwrap(art.render(progress:0.3,reduced:false).first)
    XCTAssertEqual(stamp.sheet,HaesolSolarSheet.refraction.rawValue)
    XCTAssertEqual(stamp.width,event.from.distance(to:event.to),accuracy:0.001)
  }
}
