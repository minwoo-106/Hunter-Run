import XCTest
@testable import HunterCore

final class HaesolDistrictTests: XCTestCase {
  private func battle(_ stage:Int) -> HaesolBattle {
    HaesolBattle(stageID:stage,difficulty:0,availableSkills:["draw"],startingSkill:"draw",training:0,seed:39)
  }

  func testChapterFloorAndRoadsUseTheSameWorldCoordinatesInAllThirtySixStages() {
    for chapter in 0..<6 {
      let first = chapter * 6 + 1
      let base = battle(first)
      XCTAssertFalse(HaesolDistrict.orientation(stage: first).mirrorX)
      XCTAssertFalse(HaesolDistrict.orientation(stage: first).mirrorY)
      for stage in first..<(first + 6) {
        let run = battle(stage)
        let orientation = HaesolDistrict.orientation(stage: stage)
        XCTAssertEqual(run.roads.count, base.roads.count)
        for (road, original) in zip(run.roads, base.roads) {
          XCTAssertEqual(road.width, original.width)
          for (point, source) in [(road.start, original.start), (road.end, original.end)] {
            XCTAssertEqual(point.x, orientation.mirrorX ? run.worldWidth - source.x : source.x, accuracy: 0.001)
            XCTAssertEqual(point.y, orientation.mirrorY ? run.worldHeight - source.y : source.y, accuracy: 0.001)
          }
        }
      }
    }
  }

  func testAllThirtySixLayoutsKeepStationsAndPerimeterReachableWithEveryDoorClosed() throws {
    for stage in 1...36 {
      let run = battle(stage)
      let buildings = run.terrain.filter { $0.kind == "building" || $0.kind == "wall" }
      XCTAssertTrue(buildings.contains { $0.kind == "building" } && buildings.contains { $0.kind == "wall" }, "작전 \(stage)")
      XCTAssertEqual(Set(run.terrain.map(\.id)).count,run.terrain.count)
      XCTAssertEqual(Set(run.roads.map(\.material)),[0,1])
      for b in buildings {
        XCTAssertTrue(b.closed)
        XCTAssertFalse(run.roads.contains { b.firstIntersection(from:$0.start,to:$0.end,margin:$0.width/2) != nil })
      }
      let stations = try XCTUnwrap(run.stations), devices = try XCTUnwrap(run.fieldDevices)
      XCTAssertEqual(stations.count,3)
      XCTAssertEqual(devices.count,2)
      // 지름 26인 해솔이 통과하는 32pt 격자. 문까지 닫아도 장치 및 외곽까지 길이 이어져야 한다.
      let step = 32.0, cols = Int(run.worldWidth/step), rows = Int(run.worldHeight/step)
      func cell(_ p:HaesolPoint) -> Int {
        min(rows-1,Int(p.y/step))*cols + min(cols-1,Int(p.x/step))
      }
      func point(_ cell:Int) -> HaesolPoint {
        .init(x:(Double(cell%cols)+0.5)*step,y:(Double(cell/cols)+0.5)*step)
      }
      var accessible = (0..<cols*rows).map { i in !run.terrain.contains { $0.contains(point(i),margin:13) } }
      var queue = [cell(run.player)], head = 0
      accessible[queue[0]] = false
      while head < queue.count {
        let i = queue[head], x = i%cols, y = i/cols
        head += 1
        for n in [x>0 ? i-1:-1,x+1<cols ? i+1:-1,y>0 ? i-cols:-1,y+1<rows ? i+cols:-1]
          where n >= 0 && accessible[n] {
          accessible[n] = false
          queue.append(n)
        }
      }
      let reached = Set(queue)
      for p in stations.map(\.point)+devices.map(\.point)+[point(0),point(cols-1),point(cols*(rows-1)),point(cols*rows-1)] {
        XCTAssertTrue(reached.contains(cell(p)), "작전 \(stage), 지점 \(p)")
      }
    }
  }

  func testBuildingStopsPlayerAndCurrentAndOlderLayoutsRestoreTheirOwnTerrain() throws {
    let run = battle(1)
    let b = try XCTUnwrap(run.terrain.first { $0.kind == "building" })
    let startX = b.center.x-b.width/2-50
    var state = try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(run)) as? [String:Any])
    state["player"] = ["x":startX,"y":b.center.y]
    state["nextSpawn"] = 500
    var moving = try JSONDecoder().decode(HaesolBattle.self,from:JSONSerialization.data(withJSONObject:state))
    for _ in 0..<5 { moving.advance(seconds:0.25,moveX:1,moveY:0) }
    XCTAssertGreaterThan(moving.player.x,startX+10)
    XCTAssertLessThanOrEqual(moving.player.x,b.center.x-b.width/2-13)
    let saved = try JSONDecoder().decode(HaesolBattle.self,from:JSONEncoder().encode(moving))
    XCTAssertEqual(saved.player,moving.player)
    XCTAssertEqual(saved.roads,moving.roads)
    XCTAssertEqual(saved.terrain.map(\.id),moving.terrain.map(\.id))
    state.removeValue(forKey:"districtRoads")
    state["terrain"] = [["id":61,"kind":"pillar","center":["x":200,"y":300],"width":64,"height":80,
                         "closed":true,"warning":false,"nextChange":0]]
    let legacy = try JSONDecoder().decode(HaesolBattle.self,from:JSONSerialization.data(withJSONObject:state))
    XCTAssertTrue(legacy.roads.isEmpty)
    XCTAssertEqual(legacy.terrain.map(\.id),[61])
  }

  func testGarrisonEntersFromOutsideWhenAllPreferredSpawnBearingsAreBlocked() throws {
    let run = battle(1), origin = run.player
    var state = try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(run)) as? [String:Any])
    let walls = [(170,0,80,590),(-170,0,80,590),(0,170,590,80),(0,-170,590,80)]
    state["terrain"] = walls.enumerated().map { index,p -> [String:Any] in
      ["id":index,"kind":"wall","center":["x":origin.x+Double(p.0),"y":origin.y+Double(p.1)],
       "width":p.2,"height":p.3,"closed":true,"warning":false,"nextChange":0]
    }
    var siege = try JSONDecoder().decode(HaesolBattle.self,from:JSONSerialization.data(withJSONObject:state))
    siege.advance(seconds:0.05,moveX:0,moveY:0)
    XCTAssertFalse(siege.enemies.isEmpty)
    for foe in siege.enemies {
      XCTAssertGreaterThan(foe.position.distance(to:origin),185)
      XCTAssertFalse(siege.terrain.contains { $0.contains(foe.position,margin:foe.radius) })
    }
  }
}
