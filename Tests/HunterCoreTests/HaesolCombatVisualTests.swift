import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import HunterCore

final class HaesolCombatVisualTests: XCTestCase {
  func testWarningEntersViewportEvenWhileCasterIsOffscreen() {
    let visible = CGRect(x: 0, y: 0, width: 120, height: 80)
    let entering = HaesolWarningPath(source: .init(x: 350, y: 40), target: .init(x: 85, y: 40))
    XCTAssertTrue(entering.intersects(visible))
    XCTAssertEqual(entering.markerCount, 8)
    let marks = (0..<entering.markerCount).map { entering.marker(at: $0) }
    XCTAssertTrue(marks.allSatisfy { $0.y == 40 && $0.x > 85 && $0.x < 350 })
    XCTAssertGreaterThan(marks[0].x, marks[1].x)
    let outside = HaesolWarningPath(source: .init(x: 350, y: 140), target: .init(x: 85, y: 140))
    XCTAssertFalse(outside.intersects(visible))
  }

  func testWarningKeepsEndpointWhenChargeReachesPlayerAndBoundsLongPaths() {
    let target = HaesolPoint(x: 62, y: 55)
    let arrived = HaesolWarningPath(source: target, target: target)
    XCTAssertEqual(arrived.markerCount, 0)
    XCTAssertTrue(arrived.intersects(CGRect(x: 60, y: 50, width: 5, height: 5)))
    let long = HaesolWarningPath(source: target.offset(0, 1000), target: target)
    XCTAssertEqual(long.markerCount, 9)
    XCTAssertEqual(long.marker(at: 0).x, target.x)
    XCTAssertEqual(long.angle, -.pi / 2, accuracy: 0.00001)
  }

  private func visual(_ kind: String, rank: Int = 1) -> HaesolCombatVisual? {
    let event = HaesolHit(id: 11, kind: kind, from: .init(x: 20, y: 90),
                          to: .init(x: 130, y: 120), radius: 45, damage: 20,
                          remaining: 0.24, lifetime: 0.24)
    return HaesolCombatVisual(event: event, technique: HaesolSkillEffect(
      event: kind, skills: ["draw": rank, "crescent": rank, "sunset": rank], awakenings: [:]))
  }

  func testCombatEventsUseExistingFramesAndClearTheirLastFrame() throws {
    let events = ["draw", "duel", "echo", "crescent", "crosswind", "guardblade", "afterimage",
                  "orbit", "ripple", "twin", "shot", "thread", "lionCharge", "lionFlank", "smash", "quake",
                  "slam", "pursuit", "lionClash", "snare", "lureBurst", "sunpin", "sunset", "lionRoar","quakeBed",
                  "mark", "solarDrop", "resonance", "prismReturn", "solarReturn", "lure", "hit", "break", "kill", "hurt", "knifeImpact","lanceFall","sunLance",
                  "allyShield","allyArrow","allyMage","allyHeal"]
    for kind in events {
      let motion = try XCTUnwrap(visual(kind, rank: 4))
      for reduced in [false, true] {
        for step in 0..<20 {
          let stamps = motion.sample(progress: Double(step) / 20, reduced: reduced)
          XCTAssertLessThanOrEqual(stamps.count, 5)
          for stamp in stamps {
            let frameCount = (48...49).contains(stamp.sheet) ? 1 : (stamp.sheet >= 31 ? 4 : (stamp.sheet >= 17 ? 5 : 6))
            XCTAssertTrue((0...57).contains(stamp.sheet) && (0..<frameCount).contains(stamp.frame), kind)
            XCTAssertTrue(stamp.width > 0 && stamp.height > 0 && (0...1).contains(stamp.opacity), kind)
            if reduced { XCTAssertEqual(stamp.frame, frameCount == 1 ? 0 : 2) }
          }
        }
        XCTAssertFalse(motion.sample(progress: 0.45, reduced: reduced).isEmpty, kind)
        XCTAssertTrue(motion.sample(progress: 1, reduced: reduced).isEmpty, kind)
      }
    }
    for separate in ["sunBeam", "sun", "knife","stake","triangle","chain","chainSpark","furnacePulse","furnaceBed"] {
      XCTAssertNil(visual(separate))
    }
  }

  func testBladeTravelsToTargetAndMasteredDrawAddsSecondCut() throws {
    let blade = try XCTUnwrap(visual("crescent"))
    let early = try XCTUnwrap(blade.sample(progress: 0, reduced: false).first)
    let late = try XCTUnwrap(blade.sample(progress: 0.85, reduced: false).first)
    XCTAssertEqual(early.x, 20)
    XCTAssertEqual(late.x, 130)
    XCTAssertEqual(late.y, 100)
    let novice = try XCTUnwrap(visual("draw"))
    let trained = try XCTUnwrap(visual("draw", rank: 4))
    XCTAssertEqual(novice.sample(progress: 0.5, reduced: false).count, 1)
    XCTAssertEqual(trained.sample(progress: 0.5, reduced: false).count, 2)
    XCTAssertEqual(trained.sample(progress: 0.5, reduced: true).count, 1)
  }

  func testPhysicalAndAwakenedArtUseTheirOwnSheetsAndRealReach() throws {
    for flame in [false,true] {
      var e = HaesolHit(id: 74, kind: "draw", from: .zero, to: .init(x:175,y:0),
                        radius:16, damage:20, remaining:0.17, lifetime:0.17)
      e.flame = flame
      let visual = try XCTUnwrap(HaesolCombatVisual(event:e, technique: .init(event:"draw",skills:["draw":4],awakenings:[:])))
      let stamps = visual.sample(progress:0.54,reduced:false)
      let first = try XCTUnwrap(stamps.first)
      XCTAssertEqual(first.sheet, flame ? 17 : 19)
      XCTAssertEqual(first.width,175)
      // 순수 검술의 날 중심은 그대로이며, 투명 원화 여백은 더 넓게 그린다.
      XCTAssertEqual(first.height,flame ? 32 : 60.8,accuracy:0.0001)
      XCTAssertEqual(first.x,87.5)
      XCTAssertTrue(stamps.allSatisfy { flame || [1,19].contains($0.sheet) })
    }
    let cases = [("sunset",18),("knifeImpact",20),("solarReturn",21),("prismReturn",22)]
    for (kind,sheet) in cases {
      let visual = try XCTUnwrap(visual(kind))
      XCTAssertEqual(visual.sample(progress:0.55,reduced:true).first?.sheet, sheet)
    }
  }

  func testWaveTravelsAlongTheHitAxisAndSpreadsWithDistance() throws {
    let length = HaesolFlameWave.reach
    let e = HaesolHit(id: 2, kind: "crosswind", from: .zero, to: .init(x:length,y:0),
                      radius:length, damage:30, remaining:0.52, lifetime:0.52, flame:true)
    let v = try XCTUnwrap(HaesolCombatVisual(event:e,technique:nil))
    let first = try XCTUnwrap(v.sample(progress:0,reduced:false).first)
    XCTAssertEqual(first.x-first.width/2,0,accuracy:0.001)
    XCTAssertEqual(first.y + (0.67-0.5)*first.height,-4,accuracy:0.001)
    let expanded = try XCTUnwrap(v.sample(progress:0.15/0.52,reduced:false).first)
    XCTAssertGreaterThan(expanded.height,first.height*3)
    XCTAssertEqual(expanded.x-expanded.width/2,0,accuracy:0.001)
    XCTAssertLessThanOrEqual(expanded.x+expanded.width/2,length)
    XCTAssertEqual(v.sample(progress:0.18/0.52,reduced:true).count,1)
  }

  func testFlamethrowerKeepsOneContinuousJetSilhouetteWithoutAFloatingOrb() throws {
    let e = HaesolHit(id:71,kind:"crosswind",from:.zero,to:.init(x:365,y:0),radius:365,damage:0,
                      remaining:HaesolFlameStream.lifetime,lifetime:HaesolFlameStream.lifetime,flame:true)
    let v = try XCTUnwrap(HaesolCombatVisual(event:e,technique:nil))
    for t in [0.05,0.34,0.67,0.92] {
      for reduced in [true,false] {
        let layers = v.sample(progress:t,reduced:reduced)
        XCTAssertEqual(layers.map(\.sheet),[30,34])
        XCTAssertEqual(layers[0].x-layers[0].width/2,0,accuracy:0.0001)
        XCTAssertEqual(layers[1].x,e.from.x,accuracy:0.0001)
      }
    }
  }
}
