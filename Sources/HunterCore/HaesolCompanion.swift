import Foundation

/// 발바닥 기준의 그림 이동량과 회전. 화면 좌표는 오른쪽과 아래, 회전은 시계방향이 양수이다.
public struct HaesolSupportPose {
  public let facing: Double
  public let offset: HaesolPoint
  public let rotation: Double
  public let usesActionArt: Bool
}

public enum HaesolCompanion: Int, CaseIterable {
  case warrior, archer, mage, cleric

  /// 320px 액션 원화에는 활 끝과 방패를 담을 여백이 있다. 발은 정지 원화와 같은 위치이다.
  public static let actionArtHeightFactor = 1.25

  public func idlePose(time: Double) -> HaesolSupportPose {
    let phase = time*(3.0+0.21*Double(rawValue))+Double(rawValue)*1.63
    return .init(facing:1,offset:.init(x:0,y:-0.68*(1+sin(phase))),
                 rotation:0.022*cos(phase),usesActionArt:false)
  }

  public var skill: String {
    switch self {
    case .warrior: return "allyShield"
    case .archer: return "allyArrow"
    case .mage: return "allyMage"
    case .cleric: return "allyHeal"
    }
  }
  public init?(skill: String) {
    guard let role = Self.allCases.first(where: { $0.skill == skill }) else { return nil }
    self = role
  }
  public var duration: Double {
    switch self {
    case .warrior: return 0.48
    case .archer: return 0.28
    case .mage: return 0.55
    case .cleric: return 0.60
    }
  }
  /// 단체 대형을 한 덩어리로 경계 안에 심어 구석에서도 동료끼리 포개지지 않게 한다.
  public func feet(in battle: HaesolBattle) -> HaesolPoint {
    let origin = HaesolPoint(
      x: max(122, min(battle.worldWidth - 113, battle.player.x)),
      y: max(76, min(battle.worldHeight - 96, battle.player.y)))
    switch self {
    case .warrior: return origin.offset(-72, -42)
    case .archer: return origin.offset(81, -52)
    case .mage: return origin.offset(-100, 65)
    case .cleric: return origin.offset(91, 72)
    }
  }
  /// 64pt 동료의 시전 자세에서 읽은 방패 전면, 활 손잡이, 지팡이 수정의 위치.
  public func weapon(from feet: HaesolPoint, toward target: HaesolPoint) -> HaesolPoint {
    let facing = target.x >= feet.x ? 1.0 : -1.0
    switch self {
    case .warrior: return feet.offset(facing * 18.5, -31)
    case .archer: return feet.offset(facing * 22.5, -53)
    case .mage: return feet.offset(facing * 15, -55)
    case .cleric: return feet.offset(facing * 15, -56)
    }
  }

  public func supportPose(action: HaesolHit, reduced: Bool) -> HaesolSupportPose {
    let facing = action.to.x >= action.from.x ? 1.0 : -1.0
    let t = min(1,max(0,1-action.remaining/max(0.001,action.lifetime)))
    let usesActionArt = (self == .warrior || self == .archer) && t < 0.86
    func pose(_ x: Double, _ y: Double, _ angle: Double) -> HaesolSupportPose {
      .init(facing:facing,offset:.init(x:x*facing,y:y),rotation:angle*facing,usesActionArt:usesActionArt)
    }
    guard !reduced else { return pose(0,0,0) }
    func ease(_ start: Double, _ end: Double) -> Double {
      let x = min(1,max(0,(t-start)/(end-start)))
      return x*x*(3-2*x)
    }
    switch self {
    case .warrior:
      // 무릎을 낮춘 뒤 방패를 앞으로 짚고 충격을 받는 동안 발을 붙인다.
      let brace = ease(0,0.16)*(1-ease(0.49,0.92))
      return pose(4.8*brace,1.4*brace,0.068*brace)
    case .archer:
      // 활을 수평으로 든 그림에서 발사와 함께 몸이 뒤로 갔다가 원위치로 돌아온다.
      let release = ease(0,0.26)*(1-ease(0.27,0.76))
      return pose(-3.8*release,0.45*release,-0.064*release)
    case .mage:
      // 지팡이 끝이 먼저 전방을 가리키고 혜성이 떠난 뒤 몸이 반 박자 뒤에 따라간다.
      let cast = ease(0,0.22)*(1-ease(0.32,0.80))
      return pose(1.1*cast,0,0.102*cast)
    case .cleric:
      // 꽃잎이 해솔에게 닿는 동안 그쪽으로 몸을 숙인 채 축복을 유지한다.
      let bow = ease(0.04,0.40)*(1-ease(0.60,0.96))
      return pose(0.6*bow,1.1*bow,0.076*bow)
    }
  }
}
