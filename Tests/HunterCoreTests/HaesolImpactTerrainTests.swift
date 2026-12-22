import XCTest
@testable import HunterCore

final class HaesolImpactTerrainTests: XCTestCase {
    let view = CGRect(x:-480,y:-240,width:960,height:480)
    var terrain = HaesolImpactTerrain()
    func cue(_ kind:String, _ id:Int = 1, flame:Bool = true) -> HaesolHit {
        .init(id:id,kind:kind,from:.zero,to:.init(x:150,y:20),radius:104,damage:10,remaining:1,lifetime:1,flame:flame)
    }
    func frame(_ events:[HaesolHit],_ t:Double, reduced:Bool = false) -> [HaesolImpactTile] {
        terrain.sample(events,time:t,visible:view,reduced:reduced,strength:0.85)
    }
    func testOnlyContactBeginsCraterAndPauseDoesNotStack() {
        XCTAssertTrue(frame([cue("solarDrop"),cue("bossTell",2),cue("sunBeam",3)],0).isEmpty)
        let event = cue("sunset",4)
        let first = frame([event],0.58)
        XCTAssertTrue(first.contains { $0.cell < 8 && $0.p == event.to })
        XCTAssertEqual(first.count,frame([event],0.58).count)
        XCTAssertTrue(frame([],3).contains { $0.cell < 8 })
        XCTAssertTrue(frame([],6).isEmpty)
    }
    func testColdSteelAndSpecies() {
        XCTAssertEqual(Set((0..<112).map { HaesolImpactTerrain.material($0) }),Set(0...6))
        XCTAssertTrue(frame([cue("draw",flame:false)],0).isEmpty)
        var hit = cue("hit",2,flame:false)
        hit.struckSpecies = 16
        hit.strikeSource = "draw"
        let tiles = frame([hit],0.1)
        XCTAssertTrue(tiles.contains { $0.cell == 41 })
        XCTAssertFalse(tiles.contains { $0.ground })
        XCTAssertTrue(frame([],0.45).isEmpty)
    }
    func testLionsMeetAtCrossingAndNotBefore() {
        var a = cue("lionFlank",1), b = cue("lionFlank",2)
        a.from = .init(x:-100,y:-100); a.to = .init(x:100,y:100)
        b.from = .init(x:100,y:-100); b.to = .init(x:-100,y:100)
        XCTAssertFalse(frame([a,b],0).contains { $0.cell < 8 })
        a.remaining = 0.5; b.remaining = 0.5
        let tiles = frame([a,b],0.5)
        XCTAssertEqual(tiles.filter { $0.cell < 8 && $0.p == .zero }.count,1)
        XCTAssertEqual(frame([a,b],0.5).count,tiles.count)
    }
    func testResetQuietAndSafeCenter() {
        var ring = cue("bossImpact")
        ring.bossStrike = .init(speciesID:15,beat:0,ultimate:true,innerRadius:45)
        XCTAssertTrue(frame([ring],0).isEmpty)
        XCTAssertFalse(frame([cue("sun",2)],1).isEmpty)
        XCTAssertTrue(frame([],0).isEmpty)
        XCTAssertTrue(frame([cue("sunset")],1,reduced:true).isEmpty)
        XCTAssertTrue(frame([],1.1).isEmpty)
    }
    func testDenseContactBudgetAndDelayedFire() {
        XCTAssertTrue(frame([cue("draw")],0).isEmpty)
        XCTAssertFalse(frame([],0.06).isEmpty)
        let events = (2...300).map { cue($0%2 == 0 ? "hit" : "sunset",$0) }
        for t in [0.1,0.24,0.52,1.0] {
            let tiles = frame(events,t)
            XCTAssertLessThanOrEqual(tiles.count,HaesolImpactTerrain.tileLimit)
            XCTAssertTrue(tiles.allSatisfy { (0..<64).contains($0.cell) && $0.opacity > 0 && $0.opacity <= 1 && $0.w > 0 && $0.h > 0 })
        }
    }
}
