import Foundation

/// 한 장은 여섯 전장으로 구성된다. 마지막 화첩은 각 장의 대장과 승급전 전용이다.
public struct HaesolSpecies {
  public let index: Int
  public var sheet: Int { index / 16 }
  public var tile: Int { index % 16 }
  public var name: String { Self.names[index] }
  private static let names = """
  안개늑대 붉은여우 가시멧돼지 밤표범 날개악귀 홍갑충 낫사마귀 가시매 바위두꺼비 이끼곰 자수정풍뎅이 그루터기 푸른망령 독버섯령 핏빛갈기 숲의폭군
  쇠사냥개 태엽게 구리쥐 철갑천산갑 날개인형 진동벌레 톱니귀동 독수리기계 철거북 황동거인 금고지기 용광로골렘 불꽃전령 감시구체 증기파수장 시계탑주인
  서리자칼 빙벽도마뱀 산호룡 설표 얼음박쥐 날개장어 눈토끼악귀 칼날펭귄 설인 청색가재 빙하거북 북극골렘 해파리령 서리세이렌 얼음왕관 심해의왕
  모래하이에나 사막자칼 신전고양이 가시뱀 황금쇠똥구리 사막매 황무지메뚜기 램프정령 사암수호상 돌하마 제단우상 성소갑충 사막사제 태양의눈 붉은전갈 사막거신
  공허사냥개 동굴두꺼비 눈알민달팽이 자색범 유령올빼미 악몽사마귀 날개뱀 가시악귀 검은들소 갑주거미 흑수정마인 보랏빛석상 별의사도 촉수감시자 흑요합성수 공허룡
  용암들개 불도롱뇽 잿불사자 뼈비룡 화염나방 불새 유황말벌 비행해골 현무암거인 지옥코뿔소 철갑황소 화염귀 붉은그림자 불의예언자 지옥문지기 용암군주
  흰뿔의주인 철의성채 빙해의포식자 사막의왕 공허나방여왕 홍련의폭군 황금히드라 비취황제 불멸의빙조 신전의코브라 일식의악마 불의이무기 천년고목 폭풍해룡 암흑군주 심연의황제
  """.split(whereSeparator: \.isWhitespace).map(String.init)

  static func select(stage: Int, kind: String, roll: Int, wave: Int) -> Self {
    let chapter = (stage - 1) / 6
    let base = chapter * 16
    let gate = (stage - 1) % 6
    let slot: Int
    switch kind {
    case "boss":
      if gate == 5 { return Self(index: 96 + chapter) }
      if gate >= 3 { return Self(index: 102 + chapter) }
      slot = 15
    case "midboss":
      if gate == 5 && wave > 1 { return Self(index: 108 + chapter % 4) }
      slot = 15
    case "elite": slot = wave.isMultiple(of: 2) ? 14 : 15
    case "mage": slot = 12 + roll % 2
    case "guard": slot = 8 + roll % 4
    case "scout": slot = 4 + roll % 4
    default: slot = roll % 4
    }
    return Self(index: base + slot)
  }

  // 체형별 내구도와 속도를 따로 둬서 한 무리가 같은 순간에 겹치지 않게 한다.
  var vitality: Double { [1.0, 0.92, 1.28, 0.95, 0.88, 1.12, 1.03, 0.96, 1.16, 1.24, 1.08, 1.0, 1.0, 1.15, 1.0, 1.12][tile] }
  var pace: Double { [1.0, 1.14, 0.85, 1.23, 1.1, 0.94, 1.02, 1.18, 0.88, 0.92, 1.06, 1.0, 1.0, 0.9, 1.2, 1.0][tile] }
}

struct HaesolInvasion: Codable {
  var midbossCount = 0
  var nextPack = 0.0
  var nextCrystal = 0.0
  var hasteUntil = 0.0
  var shieldUntil = 0.0
  var furyUntil = 0.0
  var secondWind = false
  var prizes: [HaesolFieldSupply] = []
  var lastPrize: HaesolFieldSupply.Kind?
  var lastPrizeTime = 0.0

  static func population(at t: Double) -> Int {
    let curve: [(Double, Int)] = [
      (0, 3), (30, 12), (60, 24), (90, 38), (120, 55), (180, 85), (240, 130),
      (270, 55), (300, 78), (360, 175), (420, 238), (450, 132),
      (480, 300), (510, 316), (540, 180), (570, 310), (600, 320)
    ]
    for (a, b) in zip(curve, curve.dropFirst()) where t <= b.0 {
      return a.1 + Int(Double(b.1 - a.1) * (t - a.0) / (b.0 - a.0))
    }
    return 320
  }
}

extension HaesolFieldSupply.Kind {
  public var title: String {
    switch self {
    case .magnet: return "마력 자석"
    case .chest: return "보물상자"
    case .heal: return "회복약"
    case .haste: return "질주"
    case .freeze: return "시간 파편"
    case .blast: return "폭발 결정"
    case .shield: return "결계"
    case .gem: return "응축 마석"
    case .stone: return "각성석"
    case .vault: return "각성 상자"
    case .fury: return "과충전"
    case .revive: return "생명 깃털"
    }
  }
  public var tile: Int { Self.allCases.firstIndex(of: self)! }
}

extension HaesolSpecies {
  public var gait: HaesolGait {
    switch index {
    case 4, 7, 20, 23, 36, 39, 53, 54, 68, 70, 84...86, 99, 100, 104, 107: return .flight
    case 12, 13, 28, 29, 37, 44, 45, 55, 60, 61, 76, 77, 87, 92, 93, 98, 105, 106, 111: return .hover
    case 5, 6, 10, 17, 21, 41, 52, 59, 62, 69, 73: return .scuttle
    case 9, 11, 15, 25, 26, 27, 30, 31, 38, 40, 43, 58, 63, 71, 74, 75, 88, 91, 95, 97, 101, 108: return .heavy
    default: return .gallop
    }
  }
}

public enum HaesolGait: Int, CaseIterable {
  case gallop, scuttle, heavy, flight, hover

  public var stride: Double {
    switch self {
    case .gallop: return 46
    case .scuttle: return 32
    case .heavy: return 58
    case .flight: return 55
    case .hover: return 84
    }
  }

  public func lift(phase: Double) -> Double {
    switch self {
    case .flight: return 0.065 + sin(phase) * 0.06
    case .hover: return 0.055 + sin(phase) * 0.05
    case .gallop: return abs(sin(phase)) * 0.045
    case .heavy: return abs(sin(phase)) * 0.029
    case .scuttle: return abs(sin(phase)) * 0.018
    }
  }

  // 발끝과 어깨, 날개 끝에 서로 다른 위상을 준다. 12자세를 모든 개체가 공유한다.
  public func vertices(frame: Int) -> [SIMD2<Float>] {
    let phase = Float(frame) * .pi / 6
    var result: [SIMD2<Float>] = []
    for j in 0...5 {
      for i in 0...8 {
        let x = Float(i) / 8, y = Float(j) / 5
        let foot = max(0, 1 - y * 2.45)
        let side = x * 2 - 1
        let beat = sin(phase)
        var dx: Float = 0, dy: Float = 0
        switch self {
        case .flight:
          let wing = abs(side) * y
          dx = -0.065 * wing * side * cos(phase)
          dy = 0.19 * wing * beat
        case .hover:
          dx = 0.053 * sin(phase + 5 * x) * (1 - y)
          dy = 0.035 * cos(phase + 5 * x) * (1 - y)
        case .gallop, .scuttle, .heavy:
          let cycle = self == .scuttle ? phase + Float(i) * 1.5 : phase + (i < 4 ? 0 : .pi)
          let length: Float = self == .gallop ? 0.073 : 0.045
          let middle: Float = (i == 4 && self != .scuttle) ? 0 : 1
          dx = sin(cycle) * middle * length * foot + beat * y * 0.015
          dy = max(0, cos(cycle)) * foot * 0.067 + side * beat * y * 0.022
        }
        // 왼쪽이 머리인 원화에서 꼬리, 날개 끝, 견갑은 몸통의 움직임을 뒤따른다.
        let tail = max(0, side) * max(0, 1 - abs(y - 0.55) * 2)
        switch self {
        case .gallop:
          dy += tail * 0.085 * sin(phase - 1.2)
          dx -= tail * 0.032 * cos(phase)
        case .flight:
          dy += 0.085 * side * side * y * sin(phase - 1.1)
        case .heavy:
          dy -= 0.038 * y * pow(max(0, cos(2 * phase - 0.4)), 3)
          dx += side * y * 0.018 * sin(phase - 0.7)
        case .scuttle:
          dy += abs(side) * 0.035 * sin(phase * 2 + side) * y
        case .hover:
          dx += 0.033 * sin(phase - 1.3 + side * 3) * (1 - y)
        }
        result.append(.init(x + dx, y + dy))
      }
    }
    return result
  }
}
