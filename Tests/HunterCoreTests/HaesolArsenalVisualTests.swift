import XCTest
@testable import HunterCore

final class HaesolArsenalVisualTests: XCTestCase {
  private let origin = HaesolPoint(x: 40, y: 60)

  private func visual(_ kind: String, to target: HaesolPoint? = nil,
                      radius: Double = 28, lifetime: Double = 1.04,
                      skills: [String: Int] = [:], forms: [String: String] = [:]) throws -> HaesolCombatVisual {
    let event = HaesolHit(id: 19, kind: kind, from: origin, to: target ?? origin,
                          radius: radius, damage: 20, remaining: lifetime, lifetime: lifetime, flame: true)
    return try XCTUnwrap(HaesolCombatVisual(event: event,
      technique: HaesolSkillEffect(event: kind, skills: skills, awakenings: forms)))
  }

  func testLionClashAndAnchoredNozzleRemainAtTheCastSite() throws {
    let jets = try visual("crosswind", to: origin.offset(240, 0))
    let pulse = try visual("lionClash")
    for reduced in [false, true] {
      for t in [0.05, 0.38, 0.89] {
        let frames = jets.sample(progress: t, reduced: reduced)
        let seal = try XCTUnwrap(frames.first { $0.sheet == 34 })
        XCTAssertEqual(seal.x, origin.x)
        let jet = try XCTUnwrap(frames.first { $0.sheet == 30 })
        XCTAssertEqual(jet.x-jet.width/2, origin.x, accuracy: 0.001)
      }
      let small = try XCTUnwrap(pulse.sample(progress: 0.2, reduced: reduced).first)
      let large = try XCTUnwrap(pulse.sample(progress: 0.8, reduced: reduced).first)
      XCTAssertEqual(small.sheet, 40)
      XCTAssertEqual(small.x, large.x)
      XCTAssertGreaterThan(large.width, small.width)
    }
  }

  func testMovingProjectileAndGroundCrackUseActualSegmentDirection() throws {
    let end = origin.offset(0, 300)
    for (kind, sheet) in [("splitKnife", 33), ("worldRoll", 35), ("wispBolt", 24)] {
      let animation = try visual(kind, to: end)
      let earlier = try XCTUnwrap(animation.sample(progress: 0.2, reduced: true).first { $0.sheet == sheet })
      let later = try XCTUnwrap(animation.sample(progress: 0.8, reduced: true).first { $0.sheet == sheet })
      XCTAssertEqual(earlier.x, origin.x)
      XCTAssertEqual(later.y-earlier.y, 180, accuracy: 0.001)
    }
    let rupture = try visual("quake", to: end).sample(progress: 0.5, reduced: false)
    XCTAssertEqual(rupture.first?.sheet, 36)
    XCTAssertEqual(try XCTUnwrap(rupture.first).angle, .pi/2, accuracy: 0.001)
    XCTAssertFalse(rupture.contains { [10, 12, 18].contains($0.sheet) })
  }

  func testNewArtStaysInsideFourFramesAndFadesAtEnd() throws {
    for kind in ["echo", "splitKnife", "worldRoll", "spiralBurn", "lionCharge", "lionFlank", "wispBolt",
                 "ripple", "smash", "sunpin", "solarDrop", "lionRoar","lionClash","quakeBed"] {
      let effect = try visual(kind, to: origin.offset(72, 10), skills: ["sunset": 4], forms: ["sunset": "corona"])
      for reduced in [false, true] {
        for ix in 0..<18 {
          let marks = effect.sample(progress: Double(ix)/18, reduced: reduced)
          XCTAssertFalse(marks.isEmpty, kind)
          for mark in marks where mark.sheet >= 31 {
            XCTAssertTrue((31...47).contains(mark.sheet) && (0..<4).contains(mark.frame), kind)
            XCTAssertGreaterThan(mark.width, 0)
            XCTAssertGreaterThan(mark.height, 0)
            if reduced { XCTAssertEqual(mark.frame, 2) }
          }
        }
        XCTAssertTrue(effect.sample(progress: 1, reduced: reduced).isEmpty)
      }
    }
  }

  func testWispFollowsCurrentPositionAndMeteorHeadMeetsImpactPoint() throws {
    var wisp = try visual("lure")
    let current = origin.offset(-42, 0)
    wisp.updatePath(from: origin, to: current)
    let moving = try XCTUnwrap(wisp.sample(progress: 0.5, reduced: true).first)
    XCTAssertEqual(moving.x,current.x)
    XCTAssertEqual(moving.angle,.pi,accuracy:0.001)
    let target = origin.offset(72, 180)
    let meteor = try visual("solarDrop",to: target,skills:["sunset":4],forms:["sunset":"corona"])
    let pathAngle = atan2(target.y-origin.y,target.x-origin.x)
    let falling = try XCTUnwrap(meteor.sample(progress:0.9999,reduced:false).first)
    XCTAssertEqual(falling.sheet,39)
    XCTAssertEqual(falling.angle,pathAngle - 3 * .pi/4,accuracy:0.001)
    XCTAssertEqual(falling.x+cos(pathAngle)*falling.width*0.30/1.55,target.x,accuracy:0.08)
    XCTAssertEqual(falling.y+sin(pathAngle)*falling.width*0.30/1.55,target.y,accuracy:0.08)
  }

  func testAwakeningSilhouettesStayDistinctAtPhoneScale() throws {
    let end = origin.offset(150, 30)
    let cut = try XCTUnwrap(try visual("echo",to:end).sample(progress:0.5,reduced:false).first)
    XCTAssertEqual(cut.sheet,31)
    XCTAssertTrue((0.60...0.80).contains(cut.height/cut.width))
    for reduced in [false,true] {
      let bed = try visual("quakeBed",to:end,radius:52).sample(progress:0.5,reduced:reduced)
      XCTAssertEqual(bed.map(\.sheet),reduced ? [41,36] : [41,41,41,41,36])
      XCTAssertEqual(try XCTUnwrap(bed.first).height,104,accuracy:0.001)
      let roar = try visual("lionRoar",to:end).sample(progress:0.5,reduced:reduced)
      XCTAssertEqual(roar.map(\.sheet),[45,45,44])
      let net = try visual("snare").sample(progress:0.5,reduced:reduced)
      XCTAssertTrue(net.allSatisfy { $0.sheet == 24 })
      XCTAssertGreaterThanOrEqual(Set(net.map(\.angle)).count,3)
      let shaft = try visual("lanceFall",to:end).sample(progress:0.5,reduced:reduced)
      XCTAssertEqual(shaft.map(\.sheet),[49,48])
      let impact = try visual("sunLance",to:end).sample(progress:0.5,reduced:reduced)
      XCTAssertTrue(impact.contains { $0.sheet == 48 } && impact.contains { $0.sheet == 49 })
    }
  }

  func testThreeSolarStrokesAreVisibleTogetherAndOnlyFinisherShedsFlame() throws {
    let center = HaesolPoint(x:220,y:160)
    let angles = [-0.86,0.79,Double.pi+0.04], lengths = [157.52,164.68,204.06]
    var directions = Set<Double>()
    for i in angles.indices {
      let delta = lengths[i]/2, dx = cos(angles[i])*delta, dy = sin(angles[i])*delta
      let hit = HaesolHit(id:i,kind:"echo",from:center.offset(-dx,-dy),to:center.offset(dx,dy),
                          radius:17,damage:20,remaining:0.4,lifetime:0.4,flame:true)
      let visual = try XCTUnwrap(HaesolCombatVisual(event:hit,technique:nil))
      // 첫 시전 0.36초 뒤에도 앞 두 검로와 마지막 횡베기가 동시에 선명해야 한다.
      let phase = (0.36 - Double(i+1)*0.095)/0.4
      let layers = visual.sample(progress:phase,reduced:false)
      let outer = try XCTUnwrap(layers.first)
      XCTAssertEqual(outer.x,center.x,accuracy:0.001)
      XCTAssertGreaterThan(outer.opacity,0.75)
      directions.insert(outer.angle)
      XCTAssertTrue(layers.contains { $0.sheet == 31 && $0.whiteHeat == true && $0.opacity > 0 })
      let follow = visual.sample(progress:0.64,reduced:false).filter { $0.sheet == 31 && $0.width < 100 }
      XCTAssertEqual(follow.count,i == 2 ? 2 : 0)
      XCTAssertEqual(visual.sample(progress:phase,reduced:true).count,1)
    }
    XCTAssertEqual(directions.count,3)
  }

  func testFireFieldFollowsRunnerWithEightCellsAndLeavesTheCentreOpen() throws {
    let latest = origin.offset(90,-35)
    let radius = 235.0
    var swirl = try visual("ripple",radius:radius,lifetime:1.80)
    swirl.updatePath(from:latest,to:latest)
    var cells = Set<Int>(), frontEmbers = 0
    for i in 0..<16 {
      let t = (Double(i)+0.36)/16
      let stamps = swirl.sample(progress:t,reduced:false)
      let s = try XCTUnwrap(stamps.first)
      XCTAssertTrue([46,47].contains(s.sheet))
      cells.insert((s.sheet-46)*4+s.frame)
      XCTAssertEqual(s.x,latest.x)
      XCTAssertEqual(s.y,latest.y)
      XCTAssertEqual(s.width,470)
      XCTAssertGreaterThan(s.opacity,0.75)
      XCTAssertEqual(stamps.count,5)
      for (index,ember) in stamps.dropFirst().enumerated() {
        let distance = hypot(ember.x-s.x,ember.y-s.y)
        if index.isMultiple(of:2) {
          XCTAssertGreaterThan(distance,0.33*radius)
          XCTAssertLessThan(distance,0.58*radius)
          XCTAssertNotEqual(ember.foreground,true)
          XCTAssertLessThanOrEqual(ember.opacity,0.65)
        } else {
          XCTAssertGreaterThan(distance,0.40*radius)
        }
      }
      frontEmbers += stamps.filter { $0.foreground == true }.count
      XCTAssertEqual(swirl.sample(progress:t,reduced:true).count,1)
    }
    XCTAssertEqual(cells, Set(0..<8))
    XCTAssertGreaterThan(frontEmbers,0)
  }

  func testTwinLionsKeepFeetOnThePathAndGrowIndependentlyOfTheBasicLion() throws {
    let basic = try XCTUnwrap(try visual("lionCharge",radius:29).sample(progress:0.5,reduced:false).first)
    for sign in [-1.0,1.0] {
      let lion = try visual("lionFlank",to:origin.offset(sign*100,0),radius:60,lifetime:1.205)
      let s = try XCTUnwrap(lion.sample(progress:0.5,reduced:false).first)
      XCTAssertEqual(s.sheet,43)
      XCTAssertEqual(s.width,basic.width*2.5,accuracy:0.001)
      XCTAssertEqual(s.mirrored,sign < 0)
      XCTAssertEqual(s.angle,0,accuracy:0.001)
      XCTAssertEqual(s.x,origin.x+sign*50,accuracy:0.001)
      XCTAssertEqual(s.y+0.32*s.height,origin.y,accuracy:0.001)
    }
  }

  func testLensDiameterAndEnlargedRainCrownFollowTheirOwnHitRadii() throws {
    let target = origin.offset(18,95)
    func lens(_ kind:String, _ radius:Double) throws -> HaesolCombatStamp {
      try XCTUnwrap(try visual(kind,to:target,radius:radius).sample(progress:0.5,reduced:false).first { $0.sheet == 38 })
    }
    let novice = try lens("sunpin",30)
    let veteran = try lens("sunpin",90)
    XCTAssertEqual(novice.width,90)
    XCTAssertGreaterThan(veteran.height,190)
    for rank in 1...4 {
      let r = Double(30+20*(rank-1))
      let marks = try visual("mark",to:target,radius:r).sample(progress:0.5,reduced:false)
      XCTAssertEqual(marks.first?.width,2*r)
      let aim = try lens("mark",r)
      let impact = try lens("sunpin",r)
      XCTAssertEqual(aim.width,impact.width)
      XCTAssertEqual(aim.height,impact.height)
      XCTAssertEqual(impact.x-sin(impact.angle)*impact.height*0.40,target.x,accuracy:0.001)
      XCTAssertEqual(impact.y+cos(impact.angle)*impact.height*0.40,target.y,accuracy:0.001)
    }
    XCTAssertEqual(veteran.width,novice.width*3)
    for kind in ["lanceFall","sunLance"] {
      let layers = try visual(kind,to:target,radius:171).sample(progress:0.5,reduced:false)
      let crown = try XCTUnwrap(layers.first { $0.sheet == 49 })
      XCTAssertEqual(crown.width,342)
      XCTAssertEqual(crown.x,target.x)
      XCTAssertEqual(crown.y,target.y)
      XCTAssertFalse(layers.contains { $0.sheet == 38 })
      XCTAssertTrue(layers.filter { $0.sheet == 48 }.allSatisfy { $0.x == target.x && $0.angle == 0 })
    }
  }
  func testFireBedAnchorsLightsAndLiftsSparksWithoutSpinning() throws {
    let point = HaesolPoint(x:340,y:330)
    var event = HaesolHit(id:10,kind:"ripple",from:point,to:point,radius:235,damage:0,remaining:1.8,lifetime:1.8,flame:true)
    func lighting(_ t: Double) -> HaesolAtmosphere {
      var env = HaesolAtmosphere(time:t,visible:CGRect(x:0,y:0,width:750,height:750),chapter:1,reduced:false,strength:1,party:1)
      env.add(event,player:point)
      return env
    }
    let start = lighting(0.1)
    event.remaining = 0.6
    let later = lighting(0.2)
    XCTAssertEqual(start.lamps.count,3)
    XCTAssertEqual(start.lamps.map(\.p),later.lamps.map(\.p))
    XCTAssertTrue(start.marks.allSatisfy { $0.shape == .spark })
    XCTAssertTrue(zip(start.marks,later.marks).contains { $0.p.y > $1.p.y })
  }

  func testSolarAtlasPlaybackFollowsCombatTimeAndKeepsReducedMode() throws {
    let vortex = try visual("ripple",radius:235,lifetime:1.8)
    var frames = Set<Int>()
    for tick in 0..<48 {
      let layers = vortex.render(progress:(Double(tick)+0.5)/48,reduced:false)
      XCTAssertEqual(layers.first?.frame,0)
      let art = try XCTUnwrap(layers.last)
      XCTAssertEqual(art.x,origin.x,accuracy:0.01)
      XCTAssertEqual(art.y,origin.y-47,accuracy:0.01)
      XCTAssertEqual(art.angle,0)
      XCTAssertTrue([81,82].contains(art.sheet))
      frames.insert(12*art.sheet+art.frame)
    }
    XCTAssertEqual(frames.count,24)
    let cases: [(String,HaesolSolarSheet)] = [
      ("draw",.ember),("echo",.ember),("orbit",.vortex),("ripple",.field),("knifeImpact",.flare),
      ("wispBolt",.tail),("splitKnife",.tail),("lionCharge",.tail),("lionFlank",.tail),("lionRoar",.rift),
      ("crescent",.orb),("solarReturn",.orb),("worldRoll",.orb),("crosswind",.jet),
      ("lure",.knot),("wispImpact",.flare),("snare",.flare),("smash",.rift),("quake",.rift),
      ("mark",.charge),("lanceFall",.charge),("sunpin",.focus),("sunLance",.focus),
      ("solarDrop",.tail),("sunset",.flare),("prismReturn",.shard)
    ]
    for (kind,art) in cases {
      let v = try visual(kind,to:origin.offset(176,35),radius:48)
      for i in 0..<12 {
        let p = Double(i)/12
        let layers = v.render(progress:p,reduced:false)
        XCTAssertTrue(layers.contains{$0.sheet == art.rawValue},kind)
        for s in layers where s.sheet >= 59 {
          XCTAssertTrue((0..<12).contains(s.frame) && s.width > 0 && s.height > 0,kind)
          XCTAssertTrue(s.x.isFinite && s.y.isFinite && s.angle.isFinite,kind)
        }
        XCTAssertTrue(v.render(progress:p,reduced:true).allSatisfy{$0.sheet < 59},kind)
      }
      XCTAssertTrue(v.render(progress:1,reduced:false).isEmpty)
    }
    XCTAssertEqual(HaesolSolarSheet.iceTail.asset,"HSSunIceTail")
    let knot = try visual("thread",to:origin.offset(176,35),radius:48)
    for frame in 0..<12 {
      let t = Double(frame)/12
      XCTAssertTrue(knot.render(progress:t,reduced:false).allSatisfy {
        $0.sheet == HaesolCombatStamp.combatCueSheet && [0,1].contains($0.frame)
      })
      XCTAssertEqual(knot.render(progress:t,reduced:true).map(\.frame),[0])
    }
    for radius in [30.0,90,130,171] {
      for kind in ["mark","sunpin","sunLance"] {
        let v = try visual(kind,radius:radius)
        let s = try XCTUnwrap(v.render(progress:0.25,reduced:false).first)
        XCTAssertEqual(s.y+s.height*61/320,origin.y,accuracy:0.001)
        XCTAssertEqual(s.width*132/352,radius,accuracy:0.001)
      }
    }
  }
}
