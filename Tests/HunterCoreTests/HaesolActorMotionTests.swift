import XCTest
@testable import HunterCore

final class HaesolActorMotionTests: XCTestCase {
    func testSunLeapWhileRunningAndDefeatLanding() {
        for age in [22,25,28] {
            var motion = HaesolPerformance()
            motion.sample(.zero,time:0,age:age,events:[],reduced:false)
            let beam = HaesolHit(id:1,kind:"sunBeam",from:.zero,to:.zero,radius:1134,damage:0,remaining:0.1,lifetime:0.46)
            motion.sample(.init(x:4,y:0),time:0.03,age:age,events:[beam],reduced:false)
            XCTAssertTrue(motion.pose.moving)
            XCTAssertEqual(motion.pose.frame,9)
            XCTAssertGreaterThan(motion.pose.lift,20)
            for (step,u) in [0.2,0.4,1.0].enumerated() {
                motion.sample(.zero,time:u,age:age,events:[],reduced:false,ending:false,progress:u)
                XCTAssertEqual(motion.pose.kneel,age-22+step)
            }
            motion.sample(.zero,time:2,age:age,events:[beam],reduced:true)
            XCTAssertEqual(motion.pose.lift,0)
            XCTAssertNil(motion.pose.kneel)
        }
    }
    func testFireballLightsTheFacingSideAndReturnsAlongItsActualPath() {
        var orb = HaesolHit(id:1, kind:"crescent", from:.zero, to:.init(x:160,y:0),
                            radius:20, damage:1, remaining:0.8, lifetime:1)
        let target = HaesolPoint(x:80,y:-20)
        let outward = FieldIllumination(orb:orb,sun:nil,strength:1)
        XCTAssertLessThan(outward.sample(at:target).dx,0)
        orb.remaining = 0.4
        let inward = FieldIllumination(orb:orb,sun:nil,strength:1)
        XCTAssertGreaterThan(inward.sample(at:target).dx,0)
        XCTAssertEqual(outward.sample(at:target).power,inward.sample(at:target).power,accuracy:0.00001)
        XCTAssertEqual(inward.sample(at:target.offset(500,0)).power,0)
        XCTAssertEqual(FieldIllumination(orb:orb,sun:nil,strength:0).sample(at:target).power,0)
    }

    func testSunlightCrossesTheCrowdAndFadesWithTheExplosion() {
        var sun = HaesolHit(id:1,kind:"sun",from:.zero,to:.zero,radius:380,damage:60,remaining:1.4,lifetime:1.5)
        let near = HaesolPoint(x:85,y:0), far = HaesolPoint(x:365,y:0)
        var light = FieldIllumination(orb:nil,sun:sun,strength:1)
        XCTAssertGreaterThan(light.sample(at:near).power,light.sample(at:far).power)
        sun.remaining = 1.05
        light = FieldIllumination(orb:nil,sun:sun,strength:1)
        XCTAssertGreaterThan(light.sample(at:far).power,light.sample(at:near).power)
        sun.remaining = 0
        XCTAssertEqual(FieldIllumination(orb:nil,sun:sun,strength:1).sample(at:far).power,0)
    }
    func testDifferentFootfallsAtSameSpeedAndNoExtraStepOnRedraw() {
        let cycle = HaesolActorMotion.cycleDistance(height: 64, hero: false)
        var first = HaesolActorMotion(offset: 0), second = HaesolActorMotion(offset: 0.5)
        for tick in 0...4 {
            let point = HaesolPoint(x: Double(tick) * cycle / 4, y: 0)
            for _ in 0..<2 {
                first.moved(to: point, time: Double(tick), cycle: cycle, stepping: true)
                second.moved(to: point, time: Double(tick), cycle: cycle, stepping: true)
            }
            if tick > 0 {
                XCTAssertEqual(first.frame(at: Double(tick), reduced: false), tick % 4)
                XCTAssertEqual(second.frame(at: Double(tick), reduced: false), (tick + 2) % 4)
                XCTAssertNil(second.frame(at: Double(tick), reduced: true))
            }
        }
        XCTAssertEqual(HaesolActorMotion.cycleDistance(height: 68, hero: true), 104)
    }

    func testStrideAdvancesByGroundDistanceAndStopsBehindAShutter() {
        var actor = HaesolActorMotion()
        actor.moved(to: .zero, time: 0, cycle: 52, stepping: true)
        XCTAssertNil(actor.frame(at: 0, reduced: false))
        for i in 1...4 {
            actor.moved(to: .init(x: Double(i)*13, y: 0), time: Double(i)/8, cycle: 52, stepping: true)
            XCTAssertEqual(actor.frame(at: Double(i)/8, reduced: false), i % 4)
        }
        actor.moved(to: .init(x: 52, y: 0), time: 0.6, cycle: 52, stepping: true)
        XCTAssertNil(actor.frame(at: 0.6, reduced: false))
        actor.moved(to: .init(x: 800, y: 0), time: 1, cycle: 52, stepping: true)
        XCTAssertNil(actor.frame(at: 1, reduced: false))
    }

    func testFootfallsContinueDuringCombatAndOnlyDamageProducesRecoil() {
        var actor = HaesolActorMotion(hero: true)
        actor.moved(to: .zero, time: 0, cycle: 104, stepping: true)
        for step in 1...8 {
            let time = Double(step) / 10
            actor.moved(to: .init(x: Double(step) * 13, y: 0), time: time, cycle: 104, stepping: true)
            XCTAssertEqual(actor.frame(at: time, reduced: false), step % 8)
        }
        actor.moved(to: .init(x: 104, y: 0), time: 0.9, cycle: 104, stepping: false)
        let h = HaesolHit(id: 12, kind: "hurt", from: .zero, to: .init(x:20,y:0),
                          radius:20, damage:7, remaining:0.20, lifetime:0.24)
        XCTAssertGreaterThan(HaesolActorMotion.recoil(h, reduced:false), 0)
        XCTAssertEqual(HaesolActorMotion.recoil(h, reduced:true), 0)
        var expired = h
        expired.remaining = 0
        XCTAssertEqual(HaesolActorMotion.recoil(expired, reduced:false), 0)
        XCTAssertNil(actor.frame(at:1.05,reduced:false))
        let attack = HaesolHit(id:13,kind:"draw",from:.zero,to:h.to,radius:20,damage:10,remaining:0.20,lifetime:0.24)
        XCTAssertEqual(HaesolActorMotion.recoil(attack,reduced:false),0)
    }
}
