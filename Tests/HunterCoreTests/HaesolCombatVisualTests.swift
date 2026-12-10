import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import HunterCore

final class HaesolCombatVisualTests: XCTestCase {
  func testOnlyMeleeWindupsDisturbGroundAndClosedWallsClipTheLane() throws {
    let origin = HaesolPoint(x:0,y:70), aim = origin.offset(200,0)
    func enemy(_ kind: String) -> HaesolEnemy {
      HaesolEnemy(id:6,kind:kind,position:origin,hp:60,maxHP:60,radius:15,
                  warningTarget:aim,attackAt:1,chargeUntil:0,stunnedUntil:0,mark:0)
    }
    let mage = enemy("mage")
    XCTAssertNil(HaesolRushWarning(enemy:mage,time:0.5,reduced:false))
    XCTAssertEqual(HaesolCombatVisual.enemyCues(mage,time:0.5,reduced:false).first?.frame,7)
    var guardEnemy = enemy("guard")
    let wall = HaesolTerrain(id:1,kind:"shutter",center:origin.offset(100,0),width:20,height:180,closed:true)
    let full = try XCTUnwrap(HaesolRushWarning(enemy:guardEnemy,time:0.5,reduced:false))
    let clipped = try XCTUnwrap(HaesolRushWarning(enemy:guardEnemy,time:0.5,reduced:false,terrain:[wall]))
    XCTAssertEqual(full.length,200)
    XCTAssertEqual(full.width,56)
    XCTAssertEqual(clipped.length,79.2,accuracy:0.001)
    XCTAssertEqual(clipped.center.x,clipped.length/2,accuracy:0.001)
    XCTAssertFalse(clipped.intersects(CGRect(x:110,y:40,width:10,height:10)))
    XCTAssertTrue(full.intersects(CGRect(x:110,y:50,width:10,height:10)))
    guardEnemy.chargeUntil = 1.7
    XCTAssertNil(HaesolRushWarning(enemy:guardEnemy,time:1,reduced:false))
    var wolf = enemy("wolf")
    wolf.warningTarget = nil
    wolf.packRush = .init(target:aim,starts:2,ends:3.15)
    let early = try XCTUnwrap(HaesolRushWarning(enemy:wolf,time:1.1,reduced:true))
    let late = try XCTUnwrap(HaesolRushWarning(enemy:wolf,time:1.9,reduced:true))
    XCTAssertEqual(early.opacity,late.opacity)
    XCTAssertNil(HaesolRushWarning(enemy:wolf,time:2,reduced:false))
    wolf.stunnedUntil = 2
    XCTAssertNil(HaesolRushWarning(enemy:wolf,time:1.5,reduced:false))
  }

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
            if kind == "thread" && stamp.sheet == HaesolCombatStamp.combatCueSheet {
              XCTAssertTrue([0,1].contains(stamp.frame))
              XCTAssertTrue(stamp.width > 0 && stamp.height > 0 && (0...1).contains(stamp.opacity))
              if reduced { XCTAssertEqual(stamp.frame,0) }
              continue
            }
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

  func testKnotWrapsTheTargetWithoutStretchingArtworkAcrossTheGap() throws {
    var visual = try XCTUnwrap(self.visual("thread"))
    let target = HaesolPoint(x:220,y:75)
    visual.updatePath(from:target.offset(-140,28),to:target)
    for reduced in [true,false] {
      for i in 0..<20 {
        let parts = visual.render(progress:Double(i)/20,reduced:reduced)
        let wrap = try XCTUnwrap(parts.first)
        XCTAssertEqual(wrap.sheet,77)
        XCTAssertEqual(wrap.frame,0)
        XCTAssertEqual(wrap.x,target.x)
        XCTAssertEqual(wrap.y,target.y-18)
        XCTAssertTrue(parts.dropFirst().allSatisfy { $0.sheet == 77 && $0.frame == 1 && $0.width <= 22 })
        if reduced { XCTAssertEqual(parts.count,1) }
      }
    }
    let early = try XCTUnwrap(visual.render(progress:0,reduced:false).first)
    let bound = try XCTUnwrap(visual.render(progress:0.4,reduced:false).first)
    XCTAssertGreaterThan(early.width,bound.width)
  }

  func testPlayerCuesFollowThePlayerAndBoltSharesItsCollisionPosition() throws {
    let target = HaesolPoint(x:320,y:140)
    for (kind,core,particle) in [("level",3,2),("escort",4,4)] {
      var visual = try XCTUnwrap(self.visual(kind))
      visual.updatePath(from:.init(x:20,y:90),to:target)
      let normal = visual.render(progress:0.45,reduced:false)
      XCTAssertTrue(normal.contains { $0.frame == particle })
      let focus = try XCTUnwrap(normal.last)
      XCTAssertEqual(focus.sheet,77)
      XCTAssertEqual(focus.frame,core)
      XCTAssertEqual(focus.x,target.x)
      XCTAssertEqual(visual.render(progress:0.45,reduced:true).count,1)
      XCTAssertTrue(visual.render(progress:1,reduced:false).isEmpty)
    }
    let bolt = try XCTUnwrap(visual("hostileBolt"))
    for reduced in [true,false] {
      let head = try XCTUnwrap(bolt.render(progress:0.5,reduced:reduced).last)
      XCTAssertEqual(head.sheet,77)
      XCTAssertEqual(head.frame,5)
      XCTAssertEqual(head.x,75,accuracy:0.01)
      XCTAssertEqual(head.y,105,accuracy:0.01)
    }
  }

  func testSwordWaveShowsLaunchAndTailThenResolvesTheActualContact() throws {
    let wave = try XCTUnwrap(visual("scabbard"))
    let atlas = HaesolCombatStamp.impactFieldSheet
    let launch = wave.render(progress:0, reduced:false)
    XCTAssertEqual(launch.filter { $0.sheet == atlas }.map(\.frame), [1,0])
    let airborne = wave.render(progress:0.5, reduced:false)
    XCTAssertEqual(airborne.map(\.sheet), [HaesolSolarSheet.iceTail.rawValue,atlas])
    XCTAssertGreaterThan(airborne[1].height, launch.last!.height)
    XCTAssertEqual(wave.render(progress:0.5,reduced:true).map(\.frame),[0])
    XCTAssertTrue(wave.render(progress:1,reduced:false).isEmpty)

    var event = HaesolHit(id:4,kind:"hit",from:.zero,to:.init(x:92,y:65),radius:14,
                          damage:17,remaining:0.22,lifetime:0.22)
    for kind in ["hit","kill","break"] {
      event = HaesolHit(id:4,kind:kind,from:event.from,to:event.to,radius:14,
                        damage:17,remaining:0.22,lifetime:0.22,swordWaveContact:true)
      let contact = try XCTUnwrap(HaesolCombatVisual(event:event,technique:nil))
      let reduced = contact.render(progress:0.3,reduced:true)
      XCTAssertEqual(reduced.map(\.sheet),[atlas])
      XCTAssertEqual(reduced.first?.frame,1)
      XCTAssertEqual(reduced.first?.x,92)
      XCTAssertEqual(reduced.first?.y,51)
      XCTAssertLessThanOrEqual(contact.render(progress:0.3,reduced:false).count,3)
    }
    event.swordWaveContact = nil
    XCTAssertFalse(try XCTUnwrap(HaesolCombatVisual(event:event,technique:nil))
      .render(progress:0.3,reduced:false).contains { $0.sheet == atlas })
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
    XCTAssertEqual(novice.sample(progress: 0.5, reduced: false).count, 2)
    XCTAssertEqual(trained.sample(progress: 0.5, reduced: false).count, 4)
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
      XCTAssertEqual(first.sheet, flame ? 31 : 19)
      XCTAssertEqual(first.width,175)
      // 순수 검술의 날 중심은 그대로이며, 투명 원화 여백은 더 넓게 그린다.
      XCTAssertEqual(first.height,flame ? 81.6*0.57 : 99.2*0.41,accuracy:0.0001)
      XCTAssertEqual(first.x,175*(0.5+0.045*(0.54-0.42)/0.58),accuracy:0.0001)
      XCTAssertTrue(stamps.allSatisfy { flame || [1,19].contains($0.sheet) })
    }
    let cases = [("sunset",18),("knifeImpact",1),("solarReturn",21),("prismReturn",22)]
    for (kind,sheet) in cases {
      let visual = try XCTUnwrap(visual(kind))
      XCTAssertEqual(visual.sample(progress:0.55,reduced:true).first?.sheet, sheet)
    }
  }

  func testPadStaysInsideLeftCornerAndQuicklyReverses() {
    for size in [CGSize(width:268,height:240), CGSize(width:226,height:195)] {
      let pad = HaesolThumbPad(size:size)
      let home = pad.center(for:nil)
      let from = CGPoint(x:10,y:80)
      XCTAssertEqual(pad.track(from:from,to:from).knob,.zero)
      for x in [-800.0,10,888] {
        for y in [-400.0,80,400] {
          let move = pad.track(from:from,to:CGPoint(x:x,y:y))
          let pos = pad.center(for:move.reference)
          XCTAssertLessThanOrEqual(abs(pos.x-home.x),30.001)
          XCTAssertLessThanOrEqual(abs(pos.y-home.y),24.001)
          XCTAssertLessThanOrEqual(hypot(move.axis.x,move.axis.y),1.00001)
          XCTAssertLessThanOrEqual(hypot(move.knob.width,move.knob.height),pad.travel+0.001)
          XCTAssertGreaterThanOrEqual(min(pos.x,pos.y),pad.diameter/2)
          XCTAssertGreaterThanOrEqual(min(size.width-pos.x,size.height-pos.y),pad.diameter/2)
        }
      }
      let right = pad.track(from:from,to:CGPoint(x:880,y:80))
      XCTAssertEqual(right.axis.x,1,accuracy:0.001)
      XCTAssertLessThan(pad.track(from:right.reference,to:CGPoint(x:800,y:80)).axis.x,0)
    }
  }

  func testImpactNeverUsesTheRectangularGroundTile() throws {
    for kind in ["knifeImpact","duel","pursuit"] {
      let fx = try XCTUnwrap(visual(kind))
      for step in 0..<60 {
        let stamps = fx.sample(progress:Double(step)/60,reduced:false)
        XCTAssertFalse(stamps.contains { $0.sheet == 20 })
        if kind == "knifeImpact" {
          XCTAssertEqual(stamps.count,3)
          XCTAssertTrue(stamps.allSatisfy { [1,15].contains($0.sheet) })
        }
      }
    }
  }

  func testDrawFlashesAtHiltThenPassesOnceWithoutSwingOrStretch() throws {
    let cut = try XCTUnwrap(visual("draw",rank:6))
    let glint = cut.sample(progress:0.1,reduced:false)
    XCTAssertTrue(glint.allSatisfy { $0.sheet == 1 && $0.x < 32 })
    let hit = try XCTUnwrap(cut.sample(progress:0.42,reduced:false).first)
    let tail = try XCTUnwrap(cut.sample(progress:0.9,reduced:false).first)
    var lastX = 0.0
    for step in 9..<60 {
      let frames = cut.sample(progress:Double(step)/60,reduced:false)
      let blade = try XCTUnwrap(frames.first)
      XCTAssertEqual(blade.width,hit.width,accuracy:0.0001)
      XCTAssertEqual(blade.height,hit.height,accuracy:0.0001)
      XCTAssertEqual(blade.angle,hit.angle,accuracy:0.0001)
      XCTAssertGreaterThanOrEqual(blade.x,lastX)
      lastX = blade.x
    }
    XCTAssertGreaterThan(cut.sample(progress:0.42,reduced:false)[1].x,120)
    XCTAssertLessThan(tail.opacity,hit.opacity)
    for flame in [false,true] {
      let blades = HaesolKnifeFlight.layers(rank:6,flame:flame,reduced:false)
      XCTAssertLessThanOrEqual(blades.count,5)
      XCTAssertTrue(blades.allSatisfy { flame || [1,14,19].contains($0.sheet) })
      XCTAssertEqual(HaesolKnifeFlight.layers(rank:6,flame:flame,reduced:true).count,1)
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
