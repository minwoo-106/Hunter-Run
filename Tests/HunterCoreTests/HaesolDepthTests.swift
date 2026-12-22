import XCTest
@testable import HunterCore

final class HaesolDepthTests: XCTestCase {
    private func sample(_ chapter: Int, _ t: Double, x: Double = 0, reduced: Bool = false,
                        strength: Double = 1, events: [HaesolHit] = []) -> [DepthSprite] {
        let stage = HaesolAtmosphere(time:t,visible:CGRect(x:x-465,y:-215,width:930,height:430),
                                     chapter:chapter,reduced:reduced,strength:strength,party:1)
        let block = HaesolTerrain(id:200,kind:"building",center:.init(x:230,y:20),width:170,height:102,closed:true)
        let wall = HaesolTerrain(id:201,kind:"wall",center:.init(x:339,y:120),width:180,height:35,closed:true)
        return HaesolDepth.sample(stage,chapter:chapter,player:.zero,terrain:[block,wall],
                                  rift:chapter == 5 ? .init(x:-170,y:50) : nil,events:events)
    }

    func testStableAndBounded() {
        for chapter in 1...6 {
            let a = sample(chapter,12)
            XCTAssertEqual(a,sample(chapter,12))
            XCTAssertNotEqual(a,sample(chapter,12.3))
            XCTAssertTrue(a.contains{$0.z == 3860})
            XCTAssertTrue(a.contains{$0.cell >= 16})
            XCTAssertTrue(a.contains{$0.cell == 10} == (chapter == 5))
            XCTAssertTrue(a.allSatisfy{(0..<28).contains($0.cell) && (0...1).contains($0.opacity)})
            XCTAssertLessThanOrEqual(a.count,HaesolDepth.limit)
            XCTAssertTrue(sample(chapter,12,reduced:true).isEmpty)
            XCTAssertTrue(sample(chapter,12,strength:0).isEmpty)
        }
    }

    func testFixedFootprintAndDifferentDepth() {
        let a = sample(1,8), b = sample(1,8,x:9)
        XCTAssertEqual(a.first{$0.z == -94},b.first{$0.z == -94})
        let leaves = b.filter{$0.z == 3860}
        XCTAssertTrue(a.contains { u in
            u.z == 3860 && leaves.contains{ $0.angle == u.angle && $0.p.x < u.p.x }
        })
    }

    func testShockWave() {
        let hit = HaesolHit(id:2,kind:"sun",from:.zero,to:.zero,radius:600,damage:100,remaining:1.9,lifetime:2)
        let a = sample(6,10,events:[hit])
        XCTAssertTrue(a.contains{$0.z == 3870})
        XCTAssertFalse(sample(6,10).contains{$0.z == 3870})
        XCTAssertLessThanOrEqual(a.count,HaesolDepth.limit)
    }

    func testStrideAndMesh() {
        var strides = Set<Double>()
        for age in [22,25,28] {
            var motion = HaesolPerformance()
            for frame in 0...120 {
                let x = Double(max(0,30-abs(30-frame)))*5
                motion.sample(.init(x:x,y:0),time:Double(frame)/60,age:age,events:[],reduced:false)
                if frame == 10 { strides.insert(motion.pose.stride) }
                let p = motion.pose
                for j in 0..<8 {
                    for i in 0..<16 {
                        let x = Double(i)/16, y = Double(j)/8
                        let a = p.vertex(x:x,y:y)
                        let b = p.vertex(x:x+1.0/16,y:y)-a, c = p.vertex(x:x,y:y+0.125)-a
                        XCTAssertGreaterThan(b.x*c.y-b.y*c.x,0)
                    }
                }
            }
            XCTAssertEqual(motion.pose.frame,11)
            XCTAssertLessThan(abs(motion.pose.hem),0.1)
        }
        XCTAssertEqual(strides.count,3)
    }
}
