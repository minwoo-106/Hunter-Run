import Foundation

public struct HaesolRoad: Codable, Equatable {
  public let start, end: HaesolPoint
  public let width: Double
  /// 0은 장의 주 도로 포장, 1은 골목·통로 포장이다.
  public let material: Int
}

public enum HaesolDistrict {
  /// 장의 첫 지도를 기준으로 길, 벽 배치와 바닥 원화에 같은 반전을 적용한다.
  public static func orientation(stage: Int) -> (mirrorX: Bool, mirrorY: Bool) {
    let gate = (stage - 1) % 6
    return (!gate.isMultiple(of: 2), gate == 2 || gate == 3)
  }

  static func streets(stage: Int, width: Double, height: Double) -> [HaesolRoad] {
    var result: [HaesolRoad] = []
    let orientation = Self.orientation(stage: stage)
    func street(_ size: Double, _ material: Int, _ points: [(Int,Int)]) {
      let world = points.map { x,y in
        HaesolPoint(x:width*Double(orientation.mirrorX ? 100-x : x)/100,
                    y:height*Double(orientation.mirrorY ? 100-y : y)/100)
      }
      for (a,b) in zip(world,world.dropFirst()) {
        result.append(.init(start:a,end:b,width:size,material:material))
      }
    }
    switch (stage-1)/6 {
    case 0: // 지하상가의 가로 아케이드와 출입구 연결로
      street(180,0,[(0,50),(100,50)])
      street(106,1,[(25,0),(25,75),(77,75),(77,23),(25,23)])
      street(115,1,[(51,23),(51,50)])
    case 1: // 정비소 둘레의 순환 차선과 주차장 진입로
      street(168,0,[(22,22),(79,22),(79,79),(22,79),(22,22)])
      street(130,1,[(0,54),(50,54),(50,22)])
      street(110,1,[(50,54),(79,54),(100,66)])
    case 2: // 비스듬한 고가도로와 갈라지는 진출입 램프
      street(202,0,[(0,82),(50,50),(100,18)])
      street(116,1,[(20,0),(29,24),(50,50),(73,60),(100,61)])
      street(104,1,[(29,24),(64,24),(76,34)])
    case 3: // 하역장은 넓은 세로 운반로 양쪽에 작업 통로가 달린다.
      street(192,0,[(48,0),(48,100)])
      street(126,1,[(12,23),(48,23),(84,23)])
      street(112,1,[(12,50),(48,50),(84,50)])
      street(126,1,[(12,77),(48,77),(84,77)])
      street(94,1,[(84,23),(84,77)])
    case 4: // 침식된 진료소 앞 완만한 꺾임과 우회 골목
      street(175,0,[(0,70),(28,70),(46,50),(62,50),(78,31),(100,31)])
      street(106,1,[(28,70),(28,28),(61,28),(62,50)])
      street(99,1,[(62,50),(70,78),(100,78)])
    default: // 게이트 관측소의 팔각 회랑과 중심을 가로지르는 봉인로
      street(164,0,[(32,19),(68,19),(82,34),(82,66),(68,81),(32,81),(18,66),(18,34),(32,19)])
      street(151,1,[(0,50),(100,50)])
      street(116,1,[(50,19),(50,81)])
    }
    return result
  }

  /// 도로 양옆의 필지에만 충돌물을 둔다. 분기점·보급소와 중앙 전투 공간은 비워 둔다.
  static func blocks(stage:Int, roads:[HaesolRoad], width:Double, height:Double,
                     existing:[HaesolTerrain], reserved:[HaesolPoint]) -> [HaesolTerrain] {
    let start = HaesolPoint(x:width/2,y:height/2)
    var blocks: [HaesolTerrain] = []
    for fraction in [0.50,0.24,0.76] {
      for (i,road) in roads.enumerated() {
        let length = road.start.distance(to:road.end)
        let dx = (road.end.x-road.start.x)/length, dy = (road.end.y-road.start.y)/length
        let horizontal = abs(dx) >= abs(dy)
        for side in [-1.0,1.0] {
          let building = (i+stage+(side>0 ? 1:0))%2 == 0
          let span = building ? 173.0+Double((stage+i)%3)*23 : 192.0
          let depth = building ? 102.0 : 35.0
          let w = horizontal ? span : depth, h = horizontal ? depth : span
          let gap = road.width/2 + 38 + (abs(dy)*w+abs(dx)*h)/2
          let p = road.start.offset(dx*length*fraction - dy*side*gap,dy*length*fraction + dx*side*gap)
          let piece = HaesolTerrain(id:200+blocks.count,kind:building ? "building":"wall",center:p,
                                    width:w,height:h,closed:true)
          guard p.x > w/2+78, p.x < width-w/2-78, p.y > h/2+78, p.y < height-h/2-78,
                !piece.contains(start,margin:218),
                !reserved.contains(where:{ piece.contains($0,margin:70) }) else { continue }
          let crowded = (existing+blocks).contains { other in
            abs(p.x-other.center.x) < (other.width+w)/2+76 &&
            abs(p.y-other.center.y) < (other.height+h)/2+76
          }
          guard !crowded, !roads.contains(where:{
            piece.firstIntersection(from:$0.start,to:$0.end,margin:$0.width/2+12) != nil
          }) else { continue }
          blocks.append(piece)
          if blocks.count == 12 { return blocks }
        }
      }
    }
    return blocks
  }
}
