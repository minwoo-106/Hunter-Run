import Foundation

/// 고정된 전방 축으로 불길 하나가 뻗어 머물다가 사그라든다. 타격과 작화가 같은 폭을 읽는다.
public enum HaesolFlameStream {
  public static let reach = 365.0, lifetime = 1.04, interval = 0.13
  static let ticks = 7
  public static func length(at seconds:Double) -> Double {
    reach * min(1,max(0,seconds/0.31))
  }
  public static func halfWidth(at distance:Double) -> Double { 19 + min(reach,max(0,distance))*0.21 }
  static func touches(_ enemy:HaesolEnemy, from start:HaesolPoint, to end:HaesolPoint, age:Double) -> Bool {
    let span = start.distance(to:end)
    guard span > 0.001 else { return false }
    let direction = HaesolPoint(x:(end.x-start.x)/span, y:(end.y-start.y)/span)
    let dx = enemy.position.x-start.x, dy = enemy.position.y-start.y
    let forward = dx*direction.x + dy*direction.y
    return forward >= -enemy.radius && forward <= min(span,length(at:age))+enemy.radius
        && abs(dx*direction.y-dy*direction.x) <= halfWidth(at:forward)+enemy.radius
  }
}

/// 화염방사 세 파동의 진행 거리와 부채꼴 폭을 전투와 화면이 함께 사용한다.
public enum HaesolFlameWave {
  static let reach = 365.0, spread = 0.29, travel = 0.20, spacing = 0.16
  static let steps = 6

  static func touches(_ foe: HaesolEnemy, from start: HaesolPoint, to end: HaesolPoint, step: Int) -> Bool {
    let length = start.distance(to: end)
    guard length > 0.001 else { return false }
    let x = (end.x - start.x) / length, y = (end.y - start.y) / length
    let px = foe.position.x - start.x, py = foe.position.y - start.y
    let forward = px * x + py * y
    let near = length * Double(step - 1) / Double(steps)
    let far = length * Double(step) / Double(steps)
    return forward >= near - foe.radius && forward <= far + foe.radius &&
      abs(px * y - py * x) <= max(0, min(length, forward)) * spread + foe.radius
  }
}

/// 짧은 발사 예고 뒤 비도가 표적의 몸통 높이로 날아간다.
public enum HaesolKnifeFlight {
  public static let windup = 0.12

  /// 비도 끝이 원점이다. 장식만 칼등 뒤에 붙고 비행·착탄 위치는 동일하다.
  public static func layers(rank:Int, flame:Bool, reduced:Bool) -> [HaesolCombatStamp] {
    let size = Double(44 + 4*rank)
    var result: [HaesolCombatStamp] = []
    if !reduced {
      let length = Double(35 + rank*10)
      result.append(.init(sheet:flame ? 8 : 19,frame:flame ? 0 : 2,x:-size*0.65-length*0.34,y:0,
                          width:length,height:Double(15+rank*3),angle:0,opacity:0.88))
      if flame && rank >= 3 {
        for side in [-1.0,1.0] {
          result.append(.init(sheet:15,frame:0,x:-size*0.63,y:side*5,width:22,height:6,
                              angle:side*0.38,opacity:0.91))
        }
      }
    }
    result.append(.init(sheet:14,frame:0,x:-size*0.44,y:0,width:size,height:size,angle:0,opacity:1))
    if rank >= 2 && !reduced {
      result.append(.init(sheet:1,frame:2,x:-15,y:0,width:Double(9+rank*2),height:Double(7+rank),angle:0,opacity:1))
    }
    return result
  }

  public static func lifetime(distance: Double) -> Double {
    windup + min(0.43, max(0.14, distance / 820))
  }

  public static func sample(_ effect: HaesolHit, reduced: Bool) -> (point: HaesolPoint, heading: Double, progress: Double)? {
    let age = effect.lifetime - effect.remaining
    guard age >= windup else { return nil }
    let t = min(1, max(0, (age - windup) / max(0.001, effect.lifetime - windup)))
    let hand = effect.from.offset(effect.to.x < effect.from.x ? -24 : 24, -45)
    let chest = effect.to.offset(0, -effect.radius * 1.15)
    let dx = chest.x - hand.x, dy = chest.y - hand.y
    let arc = reduced ? 0 : min(10, hypot(dx, dy) * 0.045)
    let point = hand.offset(t * dx, t * dy - sin(.pi * t) * arc)
    return (point, atan2(dy - .pi * arc * cos(.pi * t), dx), t)
  }
}

/// 전투가 확정한 효과를 그릴 때 사용한다. 보조 타격도 원래 기술의 강화 단계를 사용한다.
public struct HaesolSkillEffect {
  public let skill: String
  public let rank: Int
  public let awakening: String?

  private static let owners: [String: String] = [
    "breakout": "scabbard", "echo": "draw", "duel": "draw",
    "twin": "orbit", "ripple": "orbit", "spiralBurn": "orbit",
    "lionCharge":"stake", "lionFlank":"stake", "lionClash":"stake", "lionRoar":"stake", "quakeBed":"smash",
    "splitKnife": "knife", "worldRoll": "crescent", "wispBolt": "lure", "wispImpact": "lure",
    "thread": "knife", "threadBurn":"knife", "pursuit": "knife", "knifeImpact": "knife",
    "triangle": "stake", "chain": "stake", "chainSpark":"stake",
    "crosswind": "crescent", "solarReturn": "crescent", "returnWing":"crescent", "prismReturn": "guardblade", "solarDrop": "sunset", "quake": "smash",
    "snare": "lure", "lureBurst": "lure", "sunLance":"sunpin", "lanceFall":"sunpin",
  ]

  public init?(event: String, skills: [String: Int], awakenings: [String: String]) {
    guard let skill = Self.owners[event] ?? (HaesolBattle.skillIDs.contains(event) ? event : nil)
    else { return nil }
    self.skill = skill
    rank = max(1, min(6, skills[skill] ?? 1))
    awakening = awakenings[skill]
  }
}
