import XCTest
@testable import HunterCore

final class HaesolAtmosphereTests:XCTestCase {
    private let view = CGRect(x:-460,y:-215,width:920,height:430)
    private func stage(_ reduced:Bool = false) -> HaesolAtmosphere {
        .init(time:5,visible:view,chapter:5,reduced:reduced,strength:0.85,party:0.65)
    }
    private func event(_ kind:String,_ t:Double = 0.4,_ flame:Bool = true) -> HaesolHit {
        .init(id:3,kind:kind,from:.zero,to:.init(x:200,y:0),radius:40,damage:8,remaining:1-t,lifetime:1,flame:flame)
    }
    func testTravelAndColdSteel() {
        var a = stage()
        a.add(event("crescent"),player:.zero)
        XCTAssertEqual(a.lamps.first?.p,.init(x:100,y:-20))
        XCTAssertGreaterThan(a.lighting(.init(x:60,y:-20)).dx,0)
        XCTAssertLessThan(a.lighting(.init(x:150,y:-20)).dx,0)
        var b = stage()
        b.add(event("draw",0.12,false),player:.zero)
        XCTAssertEqual(b.lamps.first?.hue,.steel)
        XCTAssertTrue(b.marks.allSatisfy { $0.hue == .steel })
        var c = stage()
        c.add(event("crosswind"),player:.init(x:300,y:200))
        XCTAssertTrue(c.lamps.contains { $0.p == .zero })
    }
    func testLimitsAndQuietMode() {
        for quiet in [false,true] {
            var a = stage(quiet)
            for n in 0..<220 {
                var e = event("sunset")
                e.to = .init(x:-430+Double(n%20)*46,y:-160+Double(n/20)*32)
                a.add(e,player:.zero)
            }
            a.add(event("sun"),player:.zero)
            XCTAssertEqual(a.lamps.count,quiet ? 0 : HaesolAtmosphere.lampLimit)
            XCTAssertEqual(a.marks.count,quiet ? 0 : HaesolAtmosphere.markLimit)
            if !quiet { XCTAssertTrue(a.lamps.contains { $0.priority == 6 }) }
            XCTAssertLessThanOrEqual(a.lighting(.zero).power,1.15)
        }
    }
    func testAllAttackFamiliesAndBossKits() {
        for name in ["draw","echo","orbit","ripple","knife","splitKnife","thread","lionCharge","lionFlank","lionRoar","crescent","solarReturn","crosswind","worldRoll","smash","quakeBed","lure","snare","sunpin","sunLance","guardblade","prismReturn","sunset","solarDrop","scabbard","breakout","sun","allyMage","allyShield","allyHeal","allyArrow","awakening","bossImpact"] {
            var a = stage()
            a.add(event(name),player:.zero)
            XCTAssertFalse(a.lamps.isEmpty,name)
        }
        var count = 0
        for i in 0..<112 {
            guard let kit = HaesolBossArsenal.loadout(speciesID:i) else { continue }
            for ultimate in [false,true] {
                var e = event("bossImpact")
                e.bossStrike = .init(speciesID:kit.speciesID,beat:0,ultimate:ultimate,innerRadius:0)
                var a = stage()
                a.add(e,player:.zero)
                XCTAssertTrue(a.marks.allSatisfy { $0.p.x.isFinite && $0.p.y.isFinite })
                XCTAssertFalse(a.lamps.isEmpty)
                count += 1
            }
        }
        XCTAssertEqual(count,44)
    }
    func testPauseAndReversal() {
        for age in [22,25,28] {
            var m = HaesolPerformance()
            m.sample(.zero,time:0,age:age,events:[],reduced:false)
            m.sample(.init(x:5,y:0),time:0.033,age:age,events:[],reduced:false)
            let prior = m.pose
            m.sample(.zero,time:0.033,age:age,events:[],reduced:false)
            XCTAssertEqual(prior,m.pose)
            for i in 2...12 {
                m.sample(.init(x:Double(-i),y:0),time:Double(i)/30,age:age,events:[],reduced:false)
                XCTAssertTrue((0...11).contains(m.pose.frame))
            }
            XCTAssertEqual(m.pose.facing,-1)
            m.sample(.zero,time:1,age:age,events:[event("sun")],reduced:true)
            XCTAssertEqual(m.pose.angle,0)
            XCTAssertEqual(m.pose.frame,11)
        }
    }
}
