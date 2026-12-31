import Foundation

/// 좌표는 논리 포인트이며 화면 오른쪽과 아래쪽이 양의 방향이다.
public struct HaesolPoint: Codable, Equatable {
  public var x: Double
  public var y: Double
  public init(x: Double, y: Double) {
    self.x = x
    self.y = y
  }
  static let zero = HaesolPoint(x: 0, y: 0)
  func distance(to p: Self) -> Double { hypot(x - p.x, y - p.y) }
  func squaredDistance(to p: Self) -> Double { (x-p.x)*(x-p.x)+(y-p.y)*(y-p.y) }
  func offset(_ dx: Double, _ dy: Double) -> Self { Self(x: x + dx, y: y + dy) }
  func toward(_ p: Self, by length: Double) -> Self {
    let d = distance(to: p)
    guard d > 0.0001 else { return self }
    return offset((p.x - x) * length / d, (p.y - y) * length / d)
  }
  func distanceToLine(_ a: Self, _ b: Self) -> Double {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let t = max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / max(0.0001, dx * dx + dy * dy)))
    return distance(to: a.offset(t * dx, t * dy))
  }
}

/// 실제 전장과 공격 판정이 공유하는 카메라 설정. 세이브에는 기기 크기를 남기지 않는다.
public struct HaesolViewport {
  public let scale: Double
  let width: Double
  let reduced, shake: Bool
  public init(size: CGSize = CGSize(width: 844, height: 390), reduced: Bool = false, shake: Bool = true) {
    scale = 430 / max(1, size.height)
    width = max(1, size.width) * scale
    self.reduced = reduced
    self.shake = shake
  }

  public func bounds(in run: HaesolBattle) -> CGRect {
    let halfX = min(run.worldWidth, width) / 2, halfY = min(run.worldHeight, 430) / 2
    let sun = run.effects.last { $0.kind == "sun" }
    let windup = run.effects.last { $0.kind == "sunBeam" }
    let target = (sun ?? windup)?.to ?? run.player
    var phase = 0.0
    if !reduced {
      if let sun { phase = sun.remaining / 0.80 }
      else if let windup { phase = 1 - windup.remaining / windup.lifetime }
    }
    let t = min(1, max(0, phase)), weight = 0.56 * t * t * (3 - 2 * t)
    let focusX = run.player.x + (target.x - run.player.x) * weight
    let focusY = run.player.y + (target.y - run.player.y) * weight
    let amplitude = reduced || !shake ? 0 : (sun.map { 3.5 * pow(max(0, 1 - ($0.lifetime - $0.remaining) / 0.22), 2) } ?? 0)
    let x = max(halfX, min(run.worldWidth - halfX, focusX)) + amplitude * sin(run.elapsed * 60)
    let y = max(halfY, min(run.worldHeight - halfY, focusY)) - amplitude * cos(run.elapsed * 58)
    return CGRect(x: x-halfX, y: y-halfY, width: halfX*2, height: halfY*2)
  }
}

struct HaesolRadiantCut {
  let start, end: HaesolPoint
  let halfWidth: Double
  let bounds: CGRect

  static func visible(_ p: HaesolPoint, in rect: CGRect) -> Bool {
    p.x >= rect.minX && p.x <= rect.maxX && p.y >= rect.minY && p.y <= rect.maxY
  }

  init(through p: HaesolPoint, in rect: CGRect, rank: Int, sweep: Int = 0) {
    bounds = rect
    halfWidth = 10 + 2 * Double(rank)
    // 한쪽 구석에서 베기가 짧게 끊기면 같은 기울기의 반대 방향을 사용한다.
    let angles = [-0.437, 1.19, 0.14, -1.32, 0.69, -0.91]
    let slope = tan(angles[sweep % angles.count])
    let top = slope > 0 ? p.y-rect.minY : rect.maxY-p.y
    let span = min(p.x-rect.minX,top/abs(slope)) + min(rect.maxX-p.x,(rect.height-top)/abs(slope))
    let m = span*hypot(1,slope) < min(rect.width,rect.height)*0.56 ? -slope : slope
    let left = max(rect.minX-p.x, ((m > 0 ? rect.minY : rect.maxY)-p.y)/m)
    let right = min(rect.maxX-p.x, ((m > 0 ? rect.maxY : rect.minY)-p.y)/m)
    start = p.offset(left, left*m)
    end = p.offset(right, right*m)
  }

  func touches(_ enemy: HaesolEnemy) -> Bool {
    Self.visible(enemy.position, in: bounds)
      && enemy.position.distanceToLine(start,end) <= halfWidth + enemy.radius
  }
}

struct HaesolPackRush: Codable {
  let target: HaesolPoint
  let starts, ends: Double
}

enum HaesolBossStyle {
  case flanker, breaker, caster

  static func forEnemy(_ enemy: HaesolEnemy) -> Self? {
    guard enemy.kind == "midboss" || enemy.kind == "boss", let index = enemy.speciesID else { return nil }
    // 같은 종의 대장은 같은 습관을 보인다. 일반 관문에서 중간 보스는 최종 보스와 역할을 나눈다.
    let family: Int
    switch index {
    case 96..<102: family = index - 96 + 1
    case 102..<108: family = index - 102 + 2
    case 108...: family = index - 108
    default: family = index / 16
    }
    switch (family + (enemy.kind == "midboss" ? 1 : 0)) % 3 {
    case 0: return .flanker
    case 1: return .breaker
    default: return .caster
    }
  }
}

public struct HaesolEnemy: Codable, Identifiable {
  public let id: Int
  public let kind: String
  public var speciesID: Int?
  public var species: HaesolSpecies? { speciesID.map { HaesolSpecies(index: $0) } }
  public var major: Bool { kind == "boss" || kind == "midboss" || kind == "elite" }
  var hitAt: Double?
  var pulseAt: Double?
  public var position: HaesolPoint
  public var hp, maxHP, radius: Double
  public var warningTarget: HaesolPoint?
  var attackAt, chargeUntil, stunnedUntil, mark: Double
  var phase = 0.0
  var embedded = 0
  var markAngle = 0.0
  var crossingExit: HaesolPoint?
  var crossingDeadline: Double?
  var burningKnotUntil: Double?
  var quakeBurnUntil: Double?
  var emberNetUntil: Double?
  var lastMeteorSalvo: Int?
  var meteorSalvoHits: Int?
  var lastLensSalvo: Int?
  var packRush: HaesolPackRush?
  var bossCastTarget: HaesolPoint?
  var bossAdvanceUntil: Double?
  var bossNextUltimate: Bool?
  var lensSalvoHits: Int?
}

public struct HaesolTerrain: Codable, Identifiable {
  public let id: Int
  public let kind: String
  public let center: HaesolPoint
  public let width, height: Double
  public var closed: Bool
  public var warning = false
  var nextChange = 0.0
  func contains(_ point: HaesolPoint, margin: Double) -> Bool {
    abs(point.x - center.x) < width / 2 + margin && abs(point.y - center.y) < height / 2 + margin
  }

  func firstIntersection(from a: HaesolPoint, to b: HaesolPoint, margin: Double) -> Double? {
    var near = 0.0, far = 1.0
    for (start, delta, half) in [(a.x-center.x,b.x-a.x,width/2+margin),
                                  (a.y-center.y,b.y-a.y,height/2+margin)] {
      if abs(delta) < 0.000001 {
        if abs(start) > half { return nil }
      } else {
        let t1 = (-half-start)/delta, t2 = (half-start)/delta
        near = max(near,min(t1,t2))
        far = min(far,max(t1,t2))
        if near > far { return nil }
      }
    }
    return near
  }
}

struct HaesolBossStrike: Codable {
  let speciesID, beat: Int
  let ultimate: Bool
  let innerRadius: Double
}

public struct HaesolHit: Codable, Identifiable {
  public let id: Int
  public let kind: String
  public internal(set) var from: HaesolPoint
  public internal(set) var to: HaesolPoint
  public fileprivate(set) var radius: Double
  public let damage: Int
  public var remaining: Double
  public let lifetime: Double
  public var targetID: Int? = nil
  public var flame: Bool? = nil
  public var swordWaveContact: Bool? = nil
  var knotAnchorID: Int? = nil
  var bossStrike: HaesolBossStrike?
  var strikeSource: String?
  var struckSpecies: Int?
  var fallenBoss: Bool?
  var focusedHit: Bool?
  var midbossArrival: Bool?
  var stationUsed: Bool?
  public var bossSpeciesID: Int? { bossStrike?.speciesID }
  public var bossBeat: Int? { bossStrike?.beat }
  public var bossUltimate: Bool? { bossStrike?.ultimate }
  public var bossInnerRadius: Double? { bossStrike?.innerRadius }
}
public struct HaesolDrop: Codable, Identifiable {
  public let id: Int
  public var position: HaesolPoint
  public var value: Int
  var coins: Int?
  public var currencyValue: Int { coins ?? 0 }
}
public struct HaesolFieldSupply: Codable {
  public enum Kind: String, Codable, CaseIterable {
    case magnet, chest, heal, haste, freeze, blast, shield, gem, stone, vault, fury, revive
  }
  public static let chestCoins = 6
  public let kind: Kind
  public let position: HaesolPoint
}

struct HaesolFieldStation: Codable {
  enum Kind: Int, Codable, CaseIterable {
    case firstAid, charge, winch
    var label: String {
      switch self {
      case .firstAid: return "구급 보급소"
      case .charge: return "마력 충전기"
      case .winch: return "자력 회수기"
      }
    }
    var effect: HaesolFieldSupply.Kind {
      switch self {
      case .firstAid: return .heal
      case .charge: return .shield
      case .winch: return .magnet
      }
    }
    var hint: String {
      switch self {
      case .firstAid: return "다가가면 체력 회복"
      case .charge: return "다가가면 6초 보호막"
      case .winch: return "다가가면 결정 회수"
      }
    }
  }
  let kind: Kind, point: HaesolPoint
  var spent = false
}

struct HaesolFieldTrap: Codable {
  enum Kind: Int, Codable, CaseIterable {
    case beacon, frost
    var label: String { self == .beacon ? "유인 송신기" : "서리 덫" }
    var duration: Double { self == .beacon ? 6 : 7 }
    var radius: Double { self == .beacon ? 250 : 150 }
    var hint: String { self == .beacon ? "밟으면 6초간 주변 일반 적 유인" : "밟으면 7초간 일반 적 이동 둔화" }
  }
  let kind: Kind, point: HaesolPoint
  var endsAt: Double?

  func contains(_ target: HaesolPoint) -> Bool {
    point.squaredDistance(to: target) <= kind.radius * kind.radius
  }
}

public struct HaesolCard: Codable, Equatable, Identifiable {
  public let id, title, detail: String
}

private struct HaesolDelayedAttack: Codable {
  var kind: String
  var start, end: HaesolPoint
  var due, damage, radius: Double
  var targetID: Int? = nil
  var linkedID: Int? = nil
  var knifeForm: String? = nil
  var flightStep: Int? = nil
  var struck: [Int]? = nil
  var visualID: Int? = nil
  var lastPoint: HaesolPoint? = nil
  var traceKind: String? = nil
  var bossStrike: HaesolBossStrike?
}
private struct HaesolRandom: Codable {
  var state: UInt64
  mutating func fraction() -> Double {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(state >> 11) / 9_007_199_254_740_992
  }
}

public struct HaesolBattle: Codable {
  public let stageID, difficulty: Int
  public let duration, worldWidth, worldHeight: Double
  public private(set) var elapsed = 0.0
  public private(set) var player: HaesolPoint
  public private(set) var hp, maxHP: Double
  public private(set) var enemies: [HaesolEnemy] = []
  public private(set) var terrain: [HaesolTerrain] = []
  private var districtRoads: [HaesolRoad]?
  public var roads: [HaesolRoad] { districtRoads ?? [] }
  private(set) var stations: [HaesolFieldStation]?
  private(set) var fieldDevices: [HaesolFieldTrap]?
  public private(set) var effects: [HaesolHit] = []
  public private(set) var drops: [HaesolDrop] = []
  public private(set) var fieldSupply: HaesolFieldSupply?
  // 2.1.1까지 저장된 전투는 기존 카드 상한을 유지한다.
  private(set) var tactics: HaesolTactics? = HaesolTactics()
  private var damageSource: String?
  private var nextPackRush: Double?
  private var invasion: HaesolInvasion? = HaesolInvasion()
  public var skillCap: Int { invasion == nil ? 4 : 6 }
  public var passiveCap: Int { invasion == nil ? 2 : 3 }
  public var slotCount: Int { invasion == nil ? 3 : 4 }
  public var prizes: [HaesolFieldSupply] { invasion?.prizes ?? [] }
  public var recentPrize: HaesolFieldSupply.Kind? {
    guard let invasion, elapsed - invasion.lastPrizeTime < 2.2 else { return nil }
    return invasion.lastPrize
  }
  var fieldPickupAge: Double? { invasion.map { elapsed - $0.lastPrizeTime } }
  public var moveSpeed: Double { elapsed < (invasion?.hasteUntil ?? 0) ? 210 : 154 }
  public var shielded: Bool { elapsed < (invasion?.shieldUntil ?? 0) }
  public var overcharged: Bool { elapsed < (invasion?.furyUntil ?? 0) }
  public var canRevive: Bool { invasion?.secondWind == true }
  public var attackSpeedBonus: Double { min(0.70, Double(speedTraining) * 0.055) + (overcharged ? 0.4 : 0) }
  private var supplyWave: Int?
  private var magnetUntil: Double?
  private var recoveredCoins: Int?
  public var salvageCollected: Int { recoveredCoins ?? 0 }
  public private(set) var cards: [HaesolCard] = []
  public private(set) var skills: [String: Int]
  public private(set) var passives: [String: Int] = [:]
  public private(set) var awakenings: [String: String] = [:]
  public private(set) var kills = 0, battleLevel = 1, xp = 0, stones = 0, escortCount = 0
  public private(set) var eliteKills = 0
  public private(set) var outcome = "playing"
  public private(set) var paused = false
  public private(set) var sunUsed = false
  public var sunReady: Bool {
    !sunUsed && (hasSun || stageID > 24 || (stageID == 24 && elapsed >= duration * 0.75))
  }
  // 이전 버전에서 중단한 판은 이미 받은 카드와 남은 경험치를 같은 비용으로 사용한다.
  private var crowdExperienceCurve: Bool? = true
  static func experienceCost(at level: Int) -> Int {
    2 + level + max(0, level - 18) * 4 + max(0, level - 25) * 5
  }
  public var nextXP: Int {
    crowdExperienceCurve == true ? Self.experienceCost(at: battleLevel) : 2 + battleLevel
  }
  public var isFinalTargetDefeated: Bool { targetDefeated }
  public var currentChapter: Int { (stageID - 1) / 6 + 1 }
  private var random: HaesolRandom
  private let pool: [String], starter: String, training: Int, speedTraining: Int
  private let hasSun: Bool
  private var learnedFlame: Bool?
  public var hasFlame: Bool { stageID > 6 || learnedFlame == true }
  private var nextID = 1
  private var fixedTime = 0.0, nextSpawn = 0.0, nextAlly = 12.0, safeUntil = 0.0
  private var nextCrossing: Double?
  private var nextFront: Double?
  private var crowdAnchor: HaesolPoint?
  private var crowdAnchorTime: Double?
  private var nextHordeCoin: Double?
  // 10분 일반전과 15분 승급전에서 각각 같은 진행 비율에 포위망이 완성된다.
  private var frontStrength: Double {
    min(1, max(0, (elapsed / duration - 0.20) / 0.60))
  }
  static let maximumHordeSize = 320
  private var fieldCapacity: Int { 58 + Int(Double(Self.maximumHordeSize - 58) * frontStrength) + difficulty * 8 }
  // 진행 중인 저장은 당시의 전투 규칙으로 마치고, 새 출격부터 개편 수치를 적용한다.
  private var combatRevision: Int?
  private var revised: Bool { combatRevision == 2 && invasion != nil }

  var levelRecovery: Double {
    if revised { return stageID == 1 ? 4 : (stageID <= 6 ? 3.5 : (stageID <= 24 ? 2.75 : 2.25)) }
    if stageID == 1 { return 6 }
    guard invasion != nil else { return 0 }
    if stageID <= 6 { return 4 }
    return stageID <= 24 ? 3 : 2.5
  }

  // 보스의 결계는 모든 공격에 적용한다. 훈련은 출격 시 고정되며 각성 여부와 무관하다.
  static func barrierPercent(stage: Int, power: Int, speed: Int) -> Int {
    guard stage >= 13 else { return 0 }
    let base = stage >= 25 ? 36 : 24
    return max(0, base - 8 * min(3,power) - 4 * min(3,speed))
  }
  var bossBarrier: Int {
    invasion == nil ? 0 : Self.barrierPercent(stage:stageID,power:training,speed:speedTraining)
  }

  public var strikeBonus: Double { bladeTrainingBonus + Double(powerBonus) * 1.5 }
  public var damageReduction: Double { Double(passives["brace"] ?? 0) * (revised ? 0.09 : 0.12) }
  public var reachBonus: Double { Double(passives["magnet"] ?? 0) * 35 }

  private var nextSkill: [String: Double] = [:]
  private var delayed: [HaesolDelayedAttack] = []
  private var direction = HaesolPoint(x: 1, y: 0), previousAttack: HaesolPoint
  private var walked = 0.0, allySequence = 0, eliteCount = 0, powerBonus = 0
  private var decoy: HaesolPoint?, decoyUntil = 0.0
  private var wisps: [HaesolPoint]?
  private var wispIDs: [Int]?
  private var nextWispShot: [Double]?
  private var bossSpawned = false, targetDefeated = false
  var stageBossActive: Bool { bossSpawned && !targetDefeated }
  private var carriedOffers:[String]?
  private var passiveHintShown = false
  private var xpChoice = false
  private var postponedLevel = -1
  private var lastPriorityID: Int?, lastPriorityHit = 0
  private var volleyTarget: Int?
  private static let orbitAuraRadius = 235.0
  private var orbitAuraID: Int?
  private var radiantSweep: Int?
  private var orbitBurnDue: Double?
  private var lastRestPoint: HaesolPoint

  public static let skillIDs = [
    "draw", "orbit", "knife", "stake", "crescent", "smash", "lure", "sunpin", "guardblade",
    "sunset", "scabbard",
  ]
  private static let names = [
    "불씨 발도", "불꽃 회오리", "작열 비도", "홍염 사자", "귀환 화염구", "용암 쇄격", "도깨비불", "태양 렌즈", "광휘검", "낙일 투하", "검기",
  ]
  private static let descriptions = [
    "불붙은 검기가 앞쪽의 적을 한꺼번에 벱니다.", "발밑에서 솟은 불꽃이 한 바퀴 휘돌며 적을 덮칩니다.", "사거리 안의 가장 강한 적에게 칼을 던집니다.",
    "해솔 곁에서 불꽃 사자가 뛰쳐나가 앞을 가로막은 적을 차례로 덮칩니다.", "화염구가 적을 뚫고 돌아옵니다. 옆으로 움직이면 돌아오는 길이 바뀝니다.",
    "전방의 지면을 내리쳐 한 줄기 용암 균열을 냅니다.", "도깨비불이 적을 찾아 날아다니며 불씨를 쏩니다. 단계마다 한 마리씩 늘어납니다.",
    "적 위에 태양 렌즈를 띄워 빛이 한 점에 모이는 순간 지면을 태웁니다.", "화면을 가로지르는 검광에 닿은 적을 모두 벱니다. 마도탄은 시전자에게 되돌립니다.", "단계만큼 작은 태양들이 떨어지며 주변을 휩씁니다.",
    "바라보는 방향으로 은빛 검기를 날립니다. 검기는 적을 꿰뚫고 계속 나아갑니다.",
  ]
  public static let passiveIDs = ["afterimage", "focus", "resonance", "silk", "brace", "magnet"]
  private static let passiveNames = ["잔상 보법", "약점 간파", "공명석", "마력 실", "강철 호흡", "결정 공명"]
  private static let passiveDescriptions = [
    "이동한 뒤 이전 검로에 잔상을 남깁니다.", "같은 적을 반복 공격하면 더 강하게 타격합니다.", "여럿을 맞히면 마지막 적 주변에 파문이 번집니다.",
    "속박과 둔화가 더 오래 지속됩니다.", "단계마다 받는 피해가 9% 줄어듭니다.", "단계마다 경험치 결정과 금화를 끌어오는 범위가 35 늘어납니다.",
  ]
  private static let steelTechniques: [String: (String, String)] = [
    "draw": ("발도", "검을 뽑아 전방의 적을 한 줄로 벱니다."),
    "orbit": ("회전검", "몸을 한 바퀴 돌려 가까이 붙은 적을 벱니다."),
    "knife": ("비도", "사거리 안의 가장 강한 적에게 칼을 던집니다."),
    "echo": ("되베기", "지나간 검로를 거슬러 한 번 더 벱니다."),
    "duel": ("일점 발도", "검흔이 남은 적의 측면을 베면 추가 피해를 줍니다."),
    "ripple": ("파문검", "둘 이상 맞히면 바깥으로 파문이 한 번 더 퍼집니다."),
    "twin": ("쌍륜검", "지나온 자리에서 두 번째 검이 회전합니다."),
    "pursuit": ("추혼 비도", "박힌 비도가 적의 공격 동작에서 빠져나옵니다."),
    "thread": ("실매듭", "두 적 사이로 당긴 실이 지나가는 적을 붙듭니다.")
  ]
  public static func skillName(_ id: String, hasFlame: Bool = true) -> String {
    if !hasFlame, let steel = steelTechniques[id] { return steel.0 }
    if let i = skillIDs.firstIndex(of: id) { return names[i] }
    return recipes.first { $0.result == id }?.name ?? id
  }
  public static func passiveName(_ id: String) -> String {
    passiveIDs.firstIndex(of: id).map { passiveNames[$0] } ?? id
  }
  public static var awakeningGuide:
    [(skill: String, passive: String, title: String, detail: String)]
  {
    recipes.map { ($0.skill, $0.passive, $0.name, $0.detail) }
  }
  public static func awakeningGuide(hasFlame: Bool) -> [(skill: String, passive: String, title: String, detail: String)] {
    recipes.map { ($0.skill, $0.passive, skillName($0.result, hasFlame: hasFlame),
                   hasFlame ? $0.detail : steelTechniques[$0.result]?.1 ?? $0.detail) }
  }
  public static func skillDescription(_ id: String, hasFlame: Bool) -> String? {
    if !hasFlame, let steel = steelTechniques[id] { return steel.1 }
    return skillIDs.firstIndex(of: id).map { descriptions[$0] } ?? recipes.first { $0.result == id }?.detail
  }
  private struct Recipe {
    var skill, passive, result, name, detail: String
    init(_ skill: String, _ passive: String, _ result: String, _ name: String, _ detail: String) {
      self.skill = skill
      self.passive = passive
      self.result = result
      self.name = name
      self.detail = detail
    }
  }
  private static let recipes: [Recipe] = [
    .init("draw", "afterimage", "echo", "잔불 되베기", "첫 검기가 사라지기 전에 세 번 더 방향을 틀어 연달아 벱니다."),
    .init("orbit", "resonance", "ripple", "솟구치는 홍염", "해솔의 발밑에 넓은 불길이 깔립니다. 이동할 때도 발밑을 따라오며 범위 안의 적을 계속 태웁니다."),
    .init("knife", "focus", "pursuit", "심지 파열", "여러 비도가 서로 다른 궤적으로 퍼져 각자 지나간 적을 꿰뚫습니다."),
    .init("knife", "silk", "thread", "불실 매듭", "비도가 꽂힌 곳에서 가까운 적을 최대 일곱 마리까지 묶어 계속 태웁니다."),
    .init("stake", "silk", "triangle", "쌍사자 협공", "거대한 사자 둘이 양쪽 위에서 뛰어듭니다. 해솔이 서 있던 자리에서 교차해 반대편까지 적을 휩씁니다."),
    .init("stake", "resonance", "chain", "사자후", "해솔 곁에 선 사자가 포효해 전방의 적을 밀어냅니다."),
    .init("crescent", "afterimage", "crosswind", "화염방사", "땅에 고정된 마법진이 한 방향으로 불길을 내뿜어 적을 밀어냅니다."),
    .init("crescent", "focus", "moonpierce", "홍련 관통", "거대한 불덩이가 돌아오지 않고 전장 끝까지 굴러가며 적을 꿰뚫습니다."),
    .init("smash", "resonance", "quake", "지각 분출", "넓은 균열이 한 줄로 뻗고 2초 동안 지면에 남아 그 위를 지나는 적을 태웁니다."),
    .init("lure", "silk", "snare", "잿불 그물", "도깨비불 열 마리가 흩어져 커다란 그물로 적의 발을 묶습니다."),
    .init("sunpin", "resonance", "starfall", "햇살 소나기", "해솔 사방의 다섯 곳에 거대한 렌즈를 띄워 넓은 지면을 차례로 태웁니다. 빛이 겹친 자리의 적은 소나기에 두 번까지 맞습니다."),
    .init("guardblade", "focus", "mirror", "프리즘 반격", "검광에 닿은 화면 안의 적을 모두 벱니다. 마도탄을 막는 순간 시전자를 향해 빛을 되쏘아 경로에 선 적까지 꿰뚫습니다."),
    .init("scabbard", "resonance", "breakout", "삼중 검파", "검기가 세 갈래로 갈라져 정면과 양옆의 적을 관통합니다."),
    .init("sunset", "resonance", "corona", "일몰 붕괴", "거대 운석 열두 개가 여러 지점에 잇따라 떨어집니다."),
  ]
  public init(
    stageID: Int, difficulty: Int, availableSkills: [String], startingSkill: String, training: Int,
    seed: UInt64, speedTraining: Int = 0, hasSun: Bool = false, hasFlame: Bool = false
  ) {
    let stage = max(1, min(36, stageID))
    self.stageID = stage
    combatRevision = 2
    self.difficulty = max(0, min(2, difficulty))
    duration = stage % 6 == 0 ? 900 : 600
    let chapter = (stage - 1) / 6 + 1
    let coreWidth = 2300 + Double(chapter) * 120, coreHeight = 1470 + Double(chapter) * 90
    worldWidth = coreWidth * 1.44
    worldHeight = coreHeight * 1.44
    let start = HaesolPoint(x: worldWidth * 0.5, y: worldHeight * 0.5)
    player = start
    previousAttack = start
    lastRestPoint = start
    self.training = min(100, max(0, training))
    self.speedTraining = min(100, max(0, speedTraining))
    self.hasSun = hasSun
    self.learnedFlame = hasFlame
    maxHP = Self.startingHealth(training: self.training)
    hp = maxHP
    let allowed = Self.skillIDs.filter(availableSkills.contains)
    pool = allowed.isEmpty ? ["draw"] : allowed
    starter = pool.contains(startingSkill) ? startingSkill : pool[0]
    skills = [starter: 1]
    random = HaesolRandom(state: seed)
    // 중앙 전투 구역의 통로와 출현 지점은 유지하고 외곽에 탐색 공간을 덧붙인다.
    for row in 1...3 {
      for column in 1...5 {
        let position = HaesolPoint(
          x: (worldWidth-coreWidth)/2 + coreWidth * Double(column) / 6 + Double((stage * 37 + row * 19) % 85 - 42),
          y: (worldHeight-coreHeight)/2 + coreHeight * Double(row) / 4 + Double((stage * 11 + column * 21) % 60 - 30))
        if position.distance(to: start) < 130 { continue }
        let shutter = (row + column + stage) % 3 == 0
        let horizontal = (row + column + chapter) % 2 == 0
        terrain.append(
          HaesolTerrain(
            id: row * 10 + column, kind: shutter ? "shutter" : "pillar", center: position,
            width: shutter ? (horizontal ? 174 : 26) : 64,
            height: shutter ? (horizontal ? 26 : 174) : 80, closed: !shutter))
      }
    }
    // 첫 보급 지점은 시작 화면 근처에 두고, 나머지는 이동 방향을 고를 이정표로 둔다.
    let spots = [start.offset(285, -115),
                 HaesolPoint(x: worldWidth * 0.27, y: worldHeight * 0.75),
                 HaesolPoint(x: worldWidth * 0.75, y: worldHeight * 0.28)]
    let beaconPoint = start.offset(-350,-100)
    let frostPoint = HaesolPoint(x:worldWidth*0.63,y:worldHeight*0.72)
    let streets = HaesolDistrict.streets(stage:stage,width:worldWidth,height:worldHeight)
    districtRoads = streets
    terrain += HaesolDistrict.blocks(stage:stage,roads:streets,width:worldWidth,height:worldHeight,
                                     existing:terrain,reserved:spots+[beaconPoint,frostPoint])
    func clearSite(_ point: HaesolPoint) -> HaesolPoint? {
      let candidates = [point, point.offset(96, 0), point.offset(0, 96), point.offset(-96, 0)]
      return candidates.first { candidate in
        !terrain.contains { $0.contains(candidate, margin: 42) }
      }
    }
    stations = spots.enumerated().compactMap { index, point in
      guard let clear = clearSite(point) else { return nil }
      return HaesolFieldStation(kind: HaesolFieldStation.Kind.allCases[(index + stage - 1) % 3], point: clear)
    }
    fieldDevices = HaesolFieldTrap.Kind.allCases.compactMap { kind in
      let point = kind == .beacon ? beaconPoint : frostPoint
      return clearSite(point).map { HaesolFieldTrap(kind: kind, point: $0) }
    }
  }
  public mutating func setPaused(_ value: Bool) { paused = value }
  public static func currentAwakeningID(_ id:String) -> String {
    switch id {
    case "duel": return "echo"
    case "twin": return "ripple"
    default: return id
    }
  }
  public mutating func restoreFlame(unlocked: Bool) {
    if unlocked { learnedFlame = true }
    let retired = ["stake","triangle","chain","chainSpark","furnacePulse","furnaceBed","heatRing"]
    effects.removeAll { retired.contains($0.kind) || $0.kind == "lionClash" || ($0.kind == "lionFlank" && $0.radius == 25) }
    // 예전 검집 타격은 이미 피해를 정산했다. 재개할 때 남은 잔상만 제거한다.
    effects.removeAll { ($0.kind == "scabbard" || $0.kind == "breakout") && $0.damage == 0 }
    if tactics?.firstCasts?["scabbard"] == "팔방 격퇴" {
      tactics?.firstCasts?["scabbard"] = Self.skillName("breakout")
    }
    delayed.removeAll { retired.contains($0.kind) || $0.kind == "lionClash" || $0.kind == "spiralStep" }
    effects.removeAll { $0.kind == "spiralBurn" || ($0.kind == "ripple" && $0.lifetime == 3 && $0.id != orbitAuraID) }
    if let id = orbitAuraID, let index = effects.firstIndex(where:{ $0.id == id && $0.kind == "ripple" }) {
      effects[index].radius = Self.orbitAuraRadius
    }
    nextSkill.removeValue(forKey:"triangle")
    nextSkill.removeValue(forKey:"chain")
    cards = cards.map { card in
      let id = card.id
      if id == "stake" || id == "scabbard" {
        return HaesolCard(id:id,title:Self.skillName(id)+" "+String((skills[id] ?? 0)+1)+"단계",
                          detail:Self.skillDescription(id,hasFlame:hasFlame) ?? card.detail)
      }
      if ["awaken.ripple","awaken.triangle","awaken.chain","awaken.quake","awaken.snare","awaken.starfall","awaken.corona","awaken.breakout"].contains(id) {
        let form = String(id.dropFirst(7))
        return HaesolCard(id:id,title:Self.skillName(form,hasFlame:hasFlame),detail:"각성 · "+(Self.skillDescription(form,hasFlame:hasFlame) ?? card.detail))
      }
      if id == "resonance", card.detail.contains("검집 치기 → 팔방 격퇴") {
        let hint = Self.skillName("scabbard") + " → " + Self.skillName("breakout")
        return HaesolCard(id:id, title:card.title, detail:card.detail.replacingOccurrences(of:"검집 치기 → 팔방 격퇴",with:hint))
      }
      if Self.passiveIDs.contains(id), ["태양로","삼각 화로","도화선","잿불 말뚝"].contains(where:card.detail.contains),
         let divider = card.detail.range(of:" · "),
         let recipe = Self.recipes.first(where:{ $0.passive == id && skills[$0.skill] != nil && awakenings[$0.skill] == nil }) {
        let hint = Self.skillName(recipe.skill,hasFlame:hasFlame)+" → "+Self.skillName(recipe.result,hasFlame:hasFlame)
        return HaesolCard(id:id,title:card.title,detail:String(card.detail[..<divider.lowerBound])+" · "+hint)
      }
      return card
    }
    for (skill,old,replacement) in [("draw","duel","echo"),("orbit","twin","ripple")] {
      if awakenings[skill] == old { awakenings[skill] = replacement }
      if cards.contains(where:{ $0.id == "awaken."+old }) {
        guard let recipe = Self.recipes.first(where:{ $0.result == replacement }) else { continue }
        carriedOffers = Array(Set((carriedOffers ?? [])+[replacement])).sorted()
        let updated = HaesolCard(id:"awaken."+replacement,title:Self.skillName(replacement,hasFlame:hasFlame),
                                 detail:"각성 · "+(Self.skillDescription(replacement,hasFlame:hasFlame) ?? recipe.detail))
        if cards.contains(where:{ $0.id == updated.id }) {
          cards.removeAll { $0.id == "awaken."+old }
        } else if let index = cards.firstIndex(where:{ $0.id == "awaken."+old }) { cards[index] = updated }
      }
    }
    if cards.contains(where: { $0.id.hasPrefix("awaken.") }), !cards.contains(where: { $0.id == "hold" }) {
      cards.append(Self.holdCard)
    }
    for i in effects.indices where effects[i].flame == nil { effects[i].flame = hasFlame }
  }
}

extension HaesolBattle {
  private mutating func identifier() -> Int {
    defer { nextID += 1 }
    return nextID
  }
  private mutating func emit(
    _ kind: String, _ from: HaesolPoint, _ to: HaesolPoint, radius: Double, damage: Double = 0,
    life: Double = 0.24, targetID: Int? = nil, knotAnchorID: Int? = nil, swordWaveContact: Bool? = nil,
    bossStrike: HaesolBossStrike? = nil, struckSpecies: Int? = nil
  ) {
    let id = identifier()
    effects.append(
      HaesolHit(
        id: id, kind: kind, from: from, to: to, radius: radius, damage: Int(damage.rounded()),
        remaining: life, lifetime: life, targetID: targetID, flame: hasFlame, swordWaveContact: swordWaveContact,
        knotAnchorID: knotAnchorID, bossStrike: bossStrike,
        strikeSource: kind == "kill" || kind == "hit" || kind == "break" ? damageSource : nil,
        struckSpecies: struckSpecies))
  }
  private func bound(_ point: HaesolPoint, margin: Double) -> HaesolPoint {
    .init(
      x: min(worldWidth - margin, max(margin, point.x)),
      y: min(worldHeight - margin, max(margin, point.y)))
  }
  private func obstructed(_ point: HaesolPoint, radius: Double) -> Bool {
    terrain.contains { $0.closed && $0.contains(point, margin: radius) }
  }
  private func walk(from start: HaesolPoint, delta: HaesolPoint, radius: Double) -> HaesolPoint {
    var p = start
    let x = bound(p.offset(delta.x, 0), margin: radius)
    if !obstructed(x, radius: radius) { p = x }
    let y = bound(p.offset(0, delta.y), margin: radius)
    if !obstructed(y, radius: radius) { p = y }
    return p
  }
  /// 백그라운드 경과 시간은 재생하지 않는다. 카드 및 일시정지 중에는 남은 프레임도 소비하지 않는다.
  @discardableResult public mutating func advance(seconds: Double, moveX: Double, moveY: Double, viewport: HaesolViewport = .init())
    -> [HaesolHit]
  {
    guard !paused, cards.isEmpty, outcome == "playing", seconds.isFinite, seconds > 0 else {
      return []
    }
    let firstID = nextID
    let x = moveX.isFinite ? max(-1, min(1, moveX)) : 0
    let y = moveY.isFinite ? max(-1, min(1, moveY)) : 0
    let norm = max(1, hypot(x, y))
    fixedTime += min(seconds, 0.25)
    let tick = 1.0 / 30
    while fixedTime + 1e-10 >= tick {
      fixedTime = max(0, fixedTime - tick)
      step(tick, .init(x: x / norm, y: y / norm), viewport)
      if outcome != "playing" || !cards.isEmpty {
        fixedTime = 0
        break
      }
    }
    return effects.filter { $0.id >= firstID }
  }
  @discardableResult public mutating func castSun(at requested: HaesolPoint? = nil) -> [HaesolHit] {
    guard !paused, cards.isEmpty, outcome == "playing", sunReady else { return [] }
    let blastRadius = 1134.0
    let aim: HaesolPoint
    if let requested, requested.x.isFinite, requested.y.isFinite {
      aim = requested
    } else {
      var best = player.offset(direction.x * 100, direction.y * 100)
      var bestCount = 0
      for candidate in enemies where candidate.position.distance(to: player) <= 425 {
        let center = candidate.position
        let count = enemies.filter { $0.position.distance(to: center) <= blastRadius + $0.radius }.count
        if count > bestCount { best = center; bestCount = count }
      }
      aim = best
    }
    let center = bound(player.toward(aim, by: min(425, player.distance(to: aim))), margin: 0)
    sunUsed = true
    emit("sunBeam", center.offset(0, -350), center, radius: blastRadius, life: 0.46)
    delayed.append(
      .init(
        kind: "sun", start: center, end: center, due: elapsed + 0.46,
        damage: 350 + Double(training) * 8, radius: blastRadius))
    return Array(effects.suffix(1))
  }
  private mutating func step(_ dt: Double, _ input: HaesolPoint, _ viewport: HaesolViewport) {
    elapsed = min(duration, elapsed + dt)
    for i in effects.indices {
      effects[i].remaining -= dt
      if effects[i].id == orbitAuraID, effects[i].remaining <= 0 {
        effects[i].remaining += effects[i].lifetime
      }
      if effects[i].kind == "thread", let anchor = effects[i].knotAnchorID {
        if let boundEnemy = enemies.first(where: { $0.id == effects[i].targetID }) {
          effects[i].to = boundEnemy.position
          effects[i].from = enemies.first(where: { $0.id == anchor })?.position ?? boundEnemy.position
        } else { effects[i].remaining = 0 }
      }
      if effects[i].kind == "knife", let target = effects[i].targetID,
        let enemy = enemies.first(where: { $0.id == target })
      {
        effects[i].to = enemy.position
        if effects[i].lifetime - effects[i].remaining < HaesolKnifeFlight.windup {
          effects[i].from = player
        }
      }
    }
    // 비행의 마지막 한 프레임도 이동 중인 해솔과 충돌 검사한 뒤 제거한다.
    effects.removeAll { $0.remaining <= 0 && $0.kind != "hostileBolt" }
    if effects.count > 140 {
      var excess = effects.count - 140
      effects.removeAll { effect in
        guard excess > 0, effect.kind == "hit" || effect.kind == "kill" else { return false }
        excess -= 1
        return true
      }
      effects.removeAll { effect in
        guard excess > 0 else { return false }
        switch effect.kind {
        case "guardblade","sun","sunBeam","ripple","lure","crosswind","worldRoll","quakeBed","lionCharge","lionFlank",
             "lionRoar","thread","solarDrop","mark","lanceFall",
             "allyShield","allyArrow","allyMage","allyHeal","fieldMagnet","fieldChest",
             "dangerZone","bossTell","bossImpact","hostileBolt","bossArrival","eliteArrival","revive","relicDrop","riftSeal","riftOpen": return false
        default: break
        }
        excess -= 1
        return true
      }
    }
    let previous = player
    let rest = hypot(input.x, input.y) < 0.02
    if rest {
      lastRestPoint = player
    } else {
      direction = .zero.toward(input, by: 1)
      player = walk(
        from: player, delta: .init(x: input.x * moveSpeed * dt, y: input.y * moveSpeed * dt), radius: 13)
      walked += previous.distance(to: player)
    }
    damageSource = "lure"
    updateWisps(dt)
    damageSource = "지형"
    updateTerrain()
    activateTraps(from: previous)
    advanceHostileBolts(dt, previousPlayer: previous)
    if elapsed >= nextSpawn { spawnWave() }
    if invasion == nil, frontStrength > 0, elapsed >= (nextFront ?? 0) { spawnFronts() }
    runDelayed()
    updateEnemies(dt,viewport:viewport)
    if hp <= 0 && canRevive {
      invasion?.secondWind = false
      hp = maxHP * (revised ? 0.35 : 0.45)
      safeUntil = elapsed + 3
      emit("revive", player, player, radius: 95, life: 0.8)
    }
    if hp <= 0 {
      outcome = "lost"
      return
    }
    damageSource = "orbit"
    updateOrbitAura()
    fireSkills(viewport)
    if stageID == 36 {
      // 각 통로를 순서대로 확보한다. 살아서 마지막 통로까지 버텨야 네 번째 신호가 넘어간다.
      let count = min(4, Int((elapsed + 0.00001) / (duration / 4)))
      if count > escortCount {
        escortCount = count
        emit("escort", player, player, radius: 80, life: 1)
      }
    }
    damageSource = "동료"
    support()
    damageSource = "폭발 결정"
    collect(from: previous)
    damageSource = nil
    if invasion != nil { advanceIncidents() }
    if elapsed >= duration - 1e-7 {
      elapsed = duration
      if invasion != nil && (targetDefeated || (stageID == 36 && escortCount == 4)) {
        recoveredCoins = salvageCollected + drops.reduce(0) { $0 + $1.currencyValue }
        xp += drops.reduce(0) { $0 + $1.value }
        drops.removeAll()
        let rewards = prizes.map(\.kind)
        invasion?.prizes.removeAll()
        for kind in rewards { pickUp(kind) }
      }
      outcome = (stageID == 36 ? escortCount == 4 : targetDefeated) ? "won" : "lost"
      return
    }
    if cards.isEmpty { proposeCards() }
  }
  private mutating func updateTerrain() {
    for i in terrain.indices where terrain[i].kind == "shutter" {
      let piece = terrain[i]
      if piece.warning && elapsed >= piece.nextChange {
        // 해솔이 문 아래에 있을 때는 통과 후 닫는다.
        if piece.contains(player, margin: 18) { continue }
        terrain[i].warning = false
        terrain[i].closed = true
        terrain[i].nextChange = elapsed + 5
        emit(
          "shutter", piece.center, piece.center, radius: max(piece.width, piece.height) / 2,
          life: 0.6)
        let targets = enemies.filter { piece.contains($0.position, margin: $0.radius) }.map(\.id)
        for id in targets {
          if let j = enemies.firstIndex(where: { $0.id == id }) {
            enemies[j].position =
              piece.width > piece.height
              ? enemies[j].position.offset(0, piece.height / 2 + enemies[j].radius + 4)
              : enemies[j].position.offset(piece.width / 2 + enemies[j].radius + 4, 0)
          }
          hit(id, damage: 42, source: piece.center, stun: 0.8)
        }
      } else if piece.closed && elapsed >= piece.nextChange {
        terrain[i].closed = false
        terrain[i].nextChange = elapsed + 9
      } else if !piece.warning && !piece.closed && elapsed >= piece.nextChange
        && piece.contains(player, margin: 35)
      {
        terrain[i].warning = true
        terrain[i].nextChange = elapsed + 0.65
      }
    }
  }
  // 첫 장은 검술로 버틴다. 6번 작전 이후 불꽃, 12번 이후 원거리,
  // 24번 이후 광역기가 열리는 순서에 맞춰 같은 시간대의 압박을 넓힌다.
  // 이번 판의 카드 선택이나 처치 속도에 따라 적이 강해지지는 않는다.
  var invasionProgress: Double {
    if stageID <= 6 { return Double(stageID - 1) * 0.04 }
    if stageID <= 12 { return 0.32 + Double(stageID - 7) * 0.04 }
    return min(1, 0.60 + Double(stageID - 13) / 30)
  }

  func invasionTarget(at time: Double, final: Bool) -> Int {
    let full = final ? Self.maximumHordeSize : HaesolInvasion.population(at: time)
    let ramp = min(1, max(0, (time - 60) / 120))
    return Int((Double(full) * (1 - 0.26 * (1 - invasionProgress) * ramp)).rounded())
  }

  private mutating func spawnInvasion() {
    let time = elapsed * 600 / duration
    nextSpawn = elapsed + max(0.28, 1.4 - time / 240)
    let eliteTimes = duration == 600 ? [90, 180, 360, 480] : [90, 180, 360, 495, 675, 780]
    if eliteCount < eliteTimes.count, elapsed >= Double(eliteTimes[eliteCount]) {
      eliteCount += 1
      spawn("elite")
    }
    let middle = invasion?.midbossCount ?? 0
    if (middle == 0 && elapsed >= 270) || (middle == 1 && duration == 900 && elapsed >= 585) {
      invasion?.midbossCount = middle + 1
      spawn("midboss")
    }
    if !bossSpawned && elapsed >= duration - 60 {
      bossSpawned = true
      spawn("boss")
    }
    let target = invasionTarget(at: time, final: collapsing) + Int(challengePressure * 8)
    // 광역기로 비운 공간을 즉시 메우지 않고 다음 무리가 들어올 틈을 둔다.
    let batch = min(3 + Int(time / 14), 17 + Int(20 * invasionProgress))
    let regular = min(target - enemies.count, currentFormation == nil ? batch : 2)
    guard regular > 0 else { return }
    let formation = currentFormation
    let door = terrain.filter { $0.kind == "shutter" }.min { $0.center.distance(to: player) < $1.center.distance(to: player) }
    let axis = formation.flatMap { _ in door }.map { atan2($0.center.y - player.y, $0.center.x - player.x) } ?? atan2(direction.y, direction.x)
    let opening = elapsed < 0.1
    let surge = (148..<154).contains(time) || (414..<421).contains(time) || (505..<512).contains(time)
    if surge && elapsed >= (invasion?.nextPack ?? 0) {
      invasion?.nextPack = elapsed + 3
      spawnCrossingPack()
    }
    var guards = enemies.lazy.filter { $0.kind == "guard" }.count
    var mages = enemies.lazy.filter { $0.kind == "mage" }.count
    for slot in 0..<regular where enemies.count < target {
      let roll = random.fraction()
      var type = "wolf"
      if time > 50 && roll < 0.18 { type = "scout" }
      if time > 90 && roll < 0.018 && stageID >= 3 { type = "guard" }
      if time > 110 && roll > 0.96 && stageID >= 5 && mages < 3 { type = "mage" }
      var bearing: Double? = nil
      if opening {
        bearing = Double(slot) * 2 * .pi / 3
      } else if let formation {
        let member = formation.member(slot: slot, wave: Int(elapsed / 4))
        type = member.kind == "mage" && (stageID < 5 || mages >= 3) ? "scout" : member.kind
        bearing = axis + member.turn
      } else if slot % 6 == 1 {
        bearing = axis + (random.fraction() - 0.5) * 1.8
      }
      if type == "guard" && (stageID < 3 || guards >= 3) { type = "wolf" }
      if type == "guard" { guards += 1 }
      if type == "mage" { mages += 1 }
      spawn(type, bearing: bearing)
    }
  }

  private mutating func spawnWave() {
    if invasion != nil { spawnInvasion(); return }
    nextSpawn = elapsed + max(0.72, 2.25 - elapsed / duration - challengePressure * 0.20)
    if !bossSpawned && elapsed >= duration - 110 {
      bossSpawned = true
      spawn("boss")
    }
    let dueElite =
      eliteCount == 0 ? 215.0 : (stageID % 6 == 0 && eliteCount == 1 ? 505.0 : Double.infinity)
    if elapsed >= dueElite {
      eliteCount += 1
      spawn("elite")
    }
    let formation = currentFormation
    // 측면 공세 중에는 일반 추격대를 한 무리씩 보낸다. 사방에서 모두 접근해 길이 막히지 않게 한다.
    let regular = elapsed / duration >= 0.31 && formation == nil ? 1 : (elapsed / duration > 0.7 ? 3 : 2)
    let n = regular + Int(challengePressure)
    let shutter = formation.flatMap { _ in terrain.filter { $0.kind == "shutter" }.min {
      $0.center.distance(to: player) < $1.center.distance(to: player)
    } }
    let axis = shutter.map { atan2($0.center.y - player.y, $0.center.x - player.x) } ?? 0
    let pursuitSlots = frontStrength > 0 ? max(0, 22 + difficulty * 3 - enemies.lazy.filter { $0.crossingExit == nil }.count) : n
    for slot in 0..<min(n, pursuitSlots) where enemies.count < fieldCapacity {
      if let formation {
        let member = formation.member(slot: slot, wave: Int(elapsed / 4))
        let kind = member.kind == "mage" && stageID < 5 ? "scout"
          : member.kind == "guard" && stageID < 3 ? "wolf" : member.kind
        spawn(kind, bearing: axis + member.turn)
        continue
      }
      let roll = random.fraction()
      let type =
        roll < 0.19 && stageID >= 3
        ? "guard" : (roll < 0.36 && stageID >= 5 ? "mage" : (roll > 0.76 ? "scout" : "wolf"))
      spawn(type)
    }
    spawnCrossingPack()
    if frontStrength < 0.16 && formation == nil { spawnFlanks() }
  }
  /// 선두는 첫 화면 안에서 출발한다. 후속 분대는 양측에서 비스듬히 접근해 중앙에 회피 공간을 남긴다.
  private mutating func spawnFlanks() {
    let opening = elapsed < 0.1
    let target = 50 + min(6, Int(elapsed / 20))
    let count = min(opening ? 38 : 18, target - enemies.count)
    guard count > 0 else { return }
    let wave = Int(elapsed / 2)
    for slot in 0..<count {
      let side = (wave + slot).isMultiple(of: 2) ? 1.0 : -1.0
      let rank = slot / 2
      let lane = Double((rank * 53 + wave * 19) % 295 - 147)
      let depth = (opening ? 142.0 : 275.0) + Double(rank % 4) * 29
      let start = player.offset(side * depth, lane)
      let exitLane = lane >= 0 ? 85.0 : -85.0
      let exit = bound(player.offset(-side * 360, exitLane), margin: 25)
      guard start == bound(start, margin: 25), !obstructed(start, radius: 16) else { continue }
      // 분대에 섞인 추격병은 해솔이 방향을 바꿔도 계속 따라온다.
      spawn(rank.isMultiple(of: 4) ? "scout" : "wolf", crossingFrom: start, exit: slot % 8 == 1 ? nil : exit)
    }
  }
  /// 서로 다른 가장자리에서 전장을 가로질러 이동한다. 대열 사이로 이동하거나 직접 길을 벨 수 있다.
  private mutating func spawnFronts() {
    let intensity = frontStrength
    nextFront = elapsed + 1.2 - intensity * 0.72
    let count = min(Int(54 * intensity) + 4, fieldCapacity - 10 - enemies.count)
    guard count > 0 else { return }
    let heading = Int(random.fraction() * 4)
    for slot in 0..<count {
      let side = (slot + heading) % 4
      let vertical = side.isMultiple(of: 2)
      let sign = side < 2 ? -1.0 : 1.0
      let width = vertical ? 370.0 : 205.0
      let depth = (vertical ? 238.0 : 405.0) + 34 * random.fraction()
      let lane = (slot / 4).isMultiple(of: 2) ? 48 + random.fraction() * (width - 48) : -48 - random.fraction() * (width - 48)
      let drift = (random.fraction() - 0.5) * 100
      let start = player.offset(vertical ? lane : sign * depth, vertical ? sign * depth : lane)
      let exit = bound(player.offset(vertical ? lane + drift : -sign * depth,
                                    vertical ? -sign * depth : lane + drift), margin: 25)
      guard start == bound(start, margin: 25), !obstructed(start, radius: 16) else { continue }
      spawn(slot.isMultiple(of: 4) ? "scout" : "wolf", crossingFrom: start, exit: exit)
    }
  }
  /// 통과 대열은 해솔 양옆으로 길을 남긴다. 기존 추격대는 그 틈으로 직접 접근한다.
  private mutating func spawnCrossingPack() {
    let fraction = elapsed / duration
    guard invasion != nil || (fraction >= 0.31 && elapsed >= (nextCrossing ?? 0)) else { return }
    let intensity = max(0, min(1,(fraction-0.31)/0.36))
    nextCrossing = elapsed + 5.2 - 3.3*intensity
    let wave = Int(elapsed / 11) + currentChapter
    var side = wave.isMultiple(of: 2) ? -1.0 : 1.0
    if player.x < 415 { side = 1 }
    if player.x > worldWidth-415 { side = -1 }
    let lane = (wave % 3 == 0 ? -1.0 : 1.0) * Double(58 + (wave % 4)*24)
    let drift = Double(wave % 5 - 2)*28
    let members = 3 + Int(intensity * Double(4 + currentChapter))
    let budget = (invasion == nil ? 50 : Self.maximumHordeSize) + difficulty*8 - enemies.count
    guard budget > 0 else { return }
    for i in 0..<min(members,budget) {
      let spread = (Double(i%3)-1)*24 + Double((i/3)%2)*9
      let start = bound(player.offset(side * Double(287 + (i/3)*30 + i%2*11),lane+spread), margin:25)
      let end = bound(player.offset(-side*385,lane+spread+drift),margin:25)
      guard start.distance(to:player)>185, start.distance(to:end)>190, !obstructed(start,radius:16) else { continue }
      spawn((i+wave)%3 == 0 ? "scout":"wolf", crossingFrom:start, exit:end)
    }
  }
  /// 일반 의뢰에서는 셔터를 기준으로 정해진 방향에서 무리가 진입한다.
  /// 첫 의뢰와 승급전은 기존 공세를 유지한다. 두 구간 모두 기존 출현 수를 나눠 쓴다.
  private enum Formation: Int {
    case pursuit, crossfire, charge, encircle, vanguard

    var title: String {
      switch self {
      case .pursuit: return "추격 무리"
      case .crossfire: return "양면 사격"
      case .charge: return "돌진 대열"
      case .encircle: return "측면 포위"
      case .vanguard: return "혼성 공세"
      }
    }

    func member(slot: Int, wave: Int) -> (kind: String, turn: Double) {
      let lead = slot.isMultiple(of: 2)
      let side: Double = lead ? 1 : -1
      switch self {
      case .pursuit: return (lead ? "scout" : "wolf", .pi + side * 0.12)
      case .crossfire: return (lead || wave.isMultiple(of: 2) ? "mage" : "scout", side * .pi / 2)
      case .charge: return (lead ? "guard" : "wolf", side * 0.14)
      case .encircle: return (lead ? "scout" : "wolf", side * 1.05)
      case .vanguard: return (lead ? "guard" : "mage", lead ? 0 : .pi)
      }
    }
  }

  private var currentFormation: Formation? {
    let slot = (stageID - 1) % 6
    guard stageID != 1, slot < 5 else { return nil }
    let rotation: Int
    switch elapsed {
    case 120..<150: rotation = 0
    case 340..<370: rotation = 2
    default: return nil
    }
    return Formation(rawValue: (slot + currentChapter - 1 + rotation) % 5)
  }

  public var formationTitle: String? { currentFormation?.title }

  // 새 판에서는 영구 훈련만 남는다. 첫 카드들을 갖출 때까지 도전 난도의 증원과 위력을 서서히 올린다.
  private var challengePressure: Double { Double(difficulty) * min(1, elapsed / 160) }
  // 첫 검날 정비는 초반 도망 동선을 벗어나 직접 약한 적을 돌파할 수 있게 한다.
  private var bladeTrainingBonus: Double {
    Self.startingStrikeBonus(training: training)
  }
  public static func startingHealth(training: Int) -> Double {
    100 + Double(min(100, max(0, training))) * 2.5
  }
  public static func startingStrikeBonus(training: Int) -> Double {
    training > 0 ? 3.5 + Double(min(100, training) - 1) * 2 : 0
  }
  // 처치 수나 장착한 기술을 읽지 않고 작전 시간에 따라 일반 적을 강화한다.
  func enemyHealthFactor(_ kind: String) -> Double {
    guard revised else { return 1 }
    switch kind {
    case "boss":
      if stageID % 6 == 0 { return 2.45 }
      if stageID == 1 { return 3.15 }
      return stageID < 6 ? 3.65 : 2.15
    case "midboss": return 2.8
    case "elite": return 1.8
    default: return 1.06 + 0.22 * frontStrength
    }
  }

  private mutating func spawn(_ kind: String, bearing: Double? = nil, crossingFrom: HaesolPoint? = nil, exit: HaesolPoint? = nil) {
    var p = player
    if let crossingFrom { p = crossingFrom } else {
      for attempt in 0..<16 {
        let turn = random.fraction()
        // 벽이나 지도 끝에서 같은 방향이 막히면 후반 탐색은 사방으로 넓힌다.
        let a = bearing.flatMap { attempt < 8 ? $0 + (turn - 0.5) * 0.38 : nil } ?? turn * Double.pi * 2
        let distance = invasion != nil && elapsed < 0.1 ? 198 : 330 + random.fraction() * 125
        p = bound(player.offset(cos(a) * distance, sin(a) * distance), margin: 35)
        if p.distance(to: player) > 185 && !obstructed(p, radius: 25) { break }
      }
      if p.distance(to: player) < 150 || obstructed(p, radius: 25) {
        p = reserveSpawnPoint()
      }
    }
    let major = kind == "boss" || kind == "elite" || kind == "midboss"
    let species = invasion.map { wave in
      HaesolSpecies.select(stage: stageID, kind: kind, roll: Int(random.fraction() * 1000),
        wave: kind == "elite" ? eliteCount : wave.midbossCount)
    }
    let radius: Double = kind == "midboss" ? 29 : kind == "boss" ? (invasion == nil ? 31 : 34) : (kind == "elite" ? 23 : (kind == "guard" ? 19 : 13))
    let raw: Double
    switch kind {
    case "boss":
      // 첫 다섯 관문은 검술만 쓴다. 첫 승급전부터 기존 보스 체력을 적용한다.
      if invasion == nil { raw = stageID % 6 == 0 ? 700 : 420 }
      else if stageID < 6 { raw = 1450 + Double(stageID - 1) * 190 }
      else { raw = stageID % 6 == 0 ? 3600 : 2400 }
    case "midboss": raw = 840
    case "elite": raw = invasion == nil ? 115 : 170 + elapsed * 0.65
    case "guard": raw = 31
    case "mage": raw = 18
    case "scout": raw = 12
    default: raw = 16
    }
    let scaledHealth =
      raw
      * (1 + Double(currentChapter - 1) * 0.12 + challengePressure * 0.32 + elapsed / duration
        * 0.22)
    // 첫 장의 추격 늑대는 새 검으로 두 번, 첫 정비 뒤에는 한 번에 뚫리는 적이다.
    let waveHealth = scaledHealth * (1 + (major ? 0.12 : 0.85) * frontStrength)
    // 중후반 일반 적 일부는 광역기 한 번을 견뎌 해솔에게 접근한다.
    let reinforcement = invasion != nil && !major
      ? 1 + 0.48 * invasionProgress * frontStrength : 1
    let duel = kind == "boss" && invasion != nil && stageID >= 6
      ? 1.4 + min(0.65, Double(stageID - 6) * 0.025) : 1
    let adjusted = waveHealth * (species?.vitality ?? 1) * reinforcement * duel
    let wolfLimit: Double = invasion == nil ? .infinity : (elapsed < 120 ? 20 : 40)
    // 첫 장의 늑대는 검날 정비 한 단계로 필요한 발도 횟수가 줄도록 마지막에 상한을 적용한다.
    let reinforced = adjusted * enemyHealthFactor(kind)
    let health = currentChapter == 1 && kind == "wolf" ? min(wolfLimit, max(18, reinforced)) : reinforced
    let id = identifier()
    enemies.append(
      .init(
        id: id, kind: kind, speciesID: species?.index, pulseAt: invasion != nil && major ? elapsed + (revised ? 2.5 : 5) : nil, position: p, hp: health, maxHP: health, radius: radius,
        warningTarget: nil, attackAt: elapsed + (major ? 3.5 : 2.2) + random.fraction() * 2,
        chargeUntil: 0, stunnedUntil: 0, mark: 0, phase: random.fraction() * 6.28,
        crossingExit:exit,crossingDeadline:exit == nil ? nil : elapsed+12))
    if major {
      if kind == "boss" { tactics?.bossStart = elapsed }
      let title = kind == "boss" ? "최종 보스" : kind == "midboss" ? "중간 보스" : "정예 출현"
      tactics?.announce(title + "  ·  " + (species?.name ?? "통솔자"), at: elapsed)
      emit(kind == "elite" ? "eliteArrival" : "bossArrival", p, p, radius: radius + 16, life: 1.0)
      if kind == "midboss" { effects[effects.count-1].midbossArrival = true }
    }
  }
  /// 무작위 진입로가 모두 막힌 경우에도 보스를 건물 안이나 해솔 발밑에 소환하지 않는다.
  private func reserveSpawnPoint() -> HaesolPoint {
    let inward = bound(player.toward(.init(x:worldWidth/2,y:worldHeight/2),by:260),margin:35)
    if inward.distance(to:player) >= 185 && !obstructed(inward,radius:25) { return inward }
    for distance in [280.0,400.0,520.0] {
      for spoke in 0..<16 {
        let a = Double(spoke) * .pi/8
        let p = bound(player.offset(cos(a)*distance,sin(a)*distance),margin:35)
        if p.distance(to:player) >= 185 && !obstructed(p,radius:25) { return p }
      }
    }
    // 구·신 전장 모두 네 모서리의 가장자리 통로를 비워 둔다.
    return .init(x:player.x < worldWidth/2 ? worldWidth-35 : 35,
                 y:player.y < worldHeight/2 ? worldHeight-35 : 35)
  }
  private mutating func hurt(_ amount: Double, from p: HaesolPoint, cause: String) {
    guard safeUntil <= elapsed, !shielded else { return }
    let loss = min(hp, amount * (1 + challengePressure * 0.18) * (1 - damageReduction) * (cursed ? 1.35 : 1))
    hp -= loss
    tactics?.report.taken += loss
    tactics?.report.lastHit = cause + "  ·  " + String(Int(ceil(loss))) + " 피해"
    safeUntil = elapsed + (invasion == nil ? 0.82 : (revised ? 1.38 : 1.55))
    // 접촉한 무리를 물려서 같은 적에게 연달아 피해를 받기 전에 빠져나갈 틈을 준다.
    if invasion != nil {
      for i in enemies.indices where !enemies[i].major {
        let point = enemies[i].position
        guard point.squaredDistance(to: player) < 82 * 82 else { continue }
        let displaced = bound(player.toward(point, by: 128), margin: 16)
        if !obstructed(displaced, radius: 12) { enemies[i].position = displaced }
        enemies[i].stunnedUntil = max(enemies[i].stunnedUntil, elapsed + 0.65)
      }
    }
    emit("hurt", p, player, radius: 20, damage: amount)
  }
  // 예고 순간의 위치를 고정한다. 세 갈래 사이에는 직선으로 빠져나갈 길이 남는다.
  private mutating func warnPulse(_ enemy: HaesolEnemy, enraged: Bool) {
    let advanced = enemy.kind == "boss" && stageID >= 19
    let radius = enraged ? 87.0 : 65.0
    warnEruption(at:player, radius:radius, delay:1.05, owner:enemy.id)
    guard advanced else { return }
    let forward = stageID >= 31 && enraged
    let axis = forward ? direction : HaesolPoint(x:-direction.y,y:direction.x)
    for sign in [-1.0,1.0] {
      let point = player.offset(axis.x * sign * 122, axis.y * sign * 122)
      warnEruption(at:point, radius:62, delay:1.05, owner:enemy.id)
    }
    tactics?.announce(forward ? "앞뒤 분출 · 옆으로 피하세요" : "세 갈래 분출 · 붉은 원을 벗어나세요", at:elapsed)
    if stageID >= 25 && enraged {
      delayed.append(.init(kind:"pulseRepeat",start:player,end:player,due:elapsed + 1.25,
                           damage:0,radius:74,targetID:enemy.id))
    }
  }

  private mutating func warnEruption(at point: HaesolPoint, radius: Double, delay: Double, owner: Int) {
    emit("dangerZone",point,point,radius:radius,life:delay,targetID:owner)
    delayed.append(.init(kind:"eruption",start:point,end:point,due:elapsed + delay,
                         damage:14,radius:radius,targetID:owner))
  }

  private mutating func advanceHostileBolts(_ dt: Double, previousPlayer: HaesolPoint) {
    var remove: [Int] = []
    for i in effects.indices where effects[i].kind == "hostileBolt" {
      let shot = effects[i]
      let a = min(1, max(0, 1 - (shot.remaining + dt) / shot.lifetime))
      let b = min(1, max(0, 1 - shot.remaining / shot.lifetime))
      let dx = shot.to.x-shot.from.x, dy = shot.to.y-shot.from.y
      let start = shot.from.offset(dx*a, dy*a), end = shot.from.offset(dx*b, dy*b)
      // 마지막 부분 프레임에서는 탄환이 사라지는 시각까지의 해솔 이동만 비교한다.
      let portion = min(1,max(0,1 + min(0,shot.remaining)/dt))
      let heroEnd = previousPlayer.offset((player.x-previousPlayer.x)*portion,(player.y-previousPlayer.y)*portion)
      let parry = (skills["guardblade"] ?? 0) > 0 && (nextSkill["parry"] ?? 0) <= elapsed
      let hit = Self.boltContact(start: start, end: end, playerStart: previousPlayer, playerEnd: heroEnd,
                                 radius: parry ? 35 : shot.radius + 13)
      let wall = terrain.lazy.filter(\.closed).compactMap { $0.firstIntersection(from:start,to:end,margin:shot.radius) }.min()
      if let hit, hit < (wall ?? .infinity) {
        remove.append(shot.id)
        if parry {
          let reflected = awakenings["guardblade"] == "mirror"
          let point = start.offset((end.x-start.x)*hit,(end.y-start.y)*hit)
          let caster = enemies.first { $0.id == shot.targetID }
          delayed.append(.init(kind:reflected ? "prismReturn" : "guardblade",start:point,end:caster?.position ?? shot.from,
                               due:elapsed + 0.08, damage:reflected ? 45 : 25, radius:20))
          nextSkill["parry"] = elapsed + max(1,3.8 - Double(skills["guardblade"] ?? 1)*0.45)
        } else {
          hurt(Double(shot.damage), from:start, cause:(enemies.first { $0.id == shot.targetID }?.species?.name ?? "마법사") + " · 원거리 공격")
        }
      } else if wall != nil || shot.remaining <= 0 { remove.append(shot.id) }
    }
    if !remove.isEmpty { effects.removeAll { remove.contains($0.id) } }
  }

  private static func boltContact(start: HaesolPoint, end: HaesolPoint, playerStart: HaesolPoint,
                                  playerEnd: HaesolPoint, radius: Double) -> Double? {
    let ox = start.x-playerStart.x, oy = start.y-playerStart.y
    let vx = end.x-start.x-playerEnd.x+playerStart.x, vy = end.y-start.y-playerEnd.y+playerStart.y
    let c = ox*ox+oy*oy-radius*radius
    if c <= 0 { return 0 }
    let a = vx*vx+vy*vy, b = ox*vx+oy*vy, disc = b*b-a*c
    guard a > 0, b < 0, disc >= 0 else { return nil }
    let t = (-b - sqrt(disc))/a
    return t <= 1 ? t : nil
  }

  private mutating func preparePackRush() {
    // 기존 무리에서 선발하므로 새로 소환하거나 화면의 적 수를 늘리지 않는다.
    guard invasion != nil, stageID >= 2, elapsed >= (nextPackRush ?? 75) else { return }
    nextPackRush = elapsed + 4
    let ready = enemies.indices.filter { i in
      let e = enemies[i], d = e.position.squaredDistance(to:player)
      return (e.kind == "wolf" || e.kind == "scout") && e.crossingExit == nil
        && e.stunnedUntil <= elapsed && e.id != tactics?.bountyID && d >= 125*125 && d <= 290*290
    }
    guard ready.count >= 3 else { return }
    for leader in ready.prefix(8) {
      let origin = enemies[leader].position
      let wing = ready.filter { $0 != leader && origin.squaredDistance(to:enemies[$0].position) < 85*85 }.prefix(2)
      guard wing.count == 2 else { continue }
      let beacon = fieldDevices?.first { $0.kind == .beacon && ($0.endsAt ?? 0) > elapsed && $0.contains(origin) }
      let aim = beacon?.point ?? lureTarget(for:origin) ?? player
      let distance = origin.distance(to:aim)
      guard distance > 75 else { continue }
      let exit = origin.toward(aim,by:distance+83)
      let members = [leader] + wing
      for i in members {
        let p = enemies[i].position
        let target = bound(p.offset(exit.x-origin.x,exit.y-origin.y),margin:enemies[i].radius)
        enemies[i].packRush = .init(target:target,starts:elapsed+0.95,ends:elapsed+2.1)
      }
      nextPackRush = elapsed + (revised ? (stageID >= 7 ? 29 : 40) : (stageID >= 7 ? 36 : 48))
      tactics?.announce("무리가 몸을 낮췄어요. 옆으로 비켜요!",at:elapsed)
      return
    }
  }

  private mutating func castBossTechnique(_ enemy: inout HaesolEnemy, loadout: HaesolBossLoadout, target: HaesolPoint) {
    let ultimate = enemy.bossNextUltimate == true
    let technique = ultimate ? loadout.ultimate : loadout.normal
    let zones = technique.blasts(origin:enemy.position,target:target)
    var lastImpact = elapsed
    for (beat, zone) in zones.enumerated() {
      let strike = HaesolBossStrike(speciesID:loadout.speciesID,beat:beat,ultimate:ultimate,innerRadius:zone.innerRadius)
      // 예고와 타격은 같은 예약 좌표를 쓴다. 다음 파동은 자기 준비 시간이 시작될 때 보인다.
      let due = elapsed + zone.delay
      let warningAt = due - technique.windup
      let hit = HaesolDelayedAttack(kind:"bossImpact",start:enemy.position,end:zone.center,due:due,
                                    damage:technique.damage * (revised ? 1.25 : 1),radius:zone.radius,targetID:enemy.id,bossStrike:strike)
      if warningAt > elapsed + 0.0001 {
        var tell = hit
        tell.kind = "bossTell"; tell.due = warningAt
        delayed.append(tell)
      } else {
        emit("bossTell",hit.start,hit.end,radius:hit.radius,life:zone.delay,targetID:enemy.id,bossStrike:strike)
      }
      delayed.append(hit)
      lastImpact = max(lastImpact,due)
    }
    enemy.bossNextUltimate = !ultimate
    enemy.stunnedUntil = lastImpact + technique.recovery
    enemy.attackAt = max(enemy.attackAt,enemy.stunnedUntil + 0.6)
    let enraged = enemy.hp < enemy.maxHP * 0.5
    let interval = revised ? (enraged ? 3.4 : 5.2) : (enraged ? 5.2 : 6.6)
    enemy.pulseAt = enemy.stunnedUntil + interval + (ultimate ? 2.0 : 0)
  }

  private mutating func maneuverBoss(_ enemy: inout HaesolEnemy, style: HaesolBossStyle,
                                     target: HaesolPoint, speed: Double, dt: Double, viewport:HaesolViewport) -> HaesolPoint {
    let p = enemy.position, distance = p.distance(to:target)
    let axis = distance > 0.01 ? HaesolPoint(x:(target.x-p.x)/distance,y:(target.y-p.y)/distance) : direction
    let enraged = enemy.hp < enemy.maxHP * 0.5
    if let locked = enemy.bossCastTarget {
      if elapsed >= enemy.attackAt {
        let angle = atan2(locked.y-p.y,locked.x-p.x)
        for spread in [-0.38, 0, 0.38] {
          let end = p.offset(cos(angle+spread)*370,sin(angle+spread)*370)
          emit("hostileBolt",p,end,radius:8,damage:10,life:370/220.0,targetID:enemy.id)
        }
        enemy.bossCastTarget = nil
        enemy.stunnedUntil = elapsed + 0.85
        enemy.attackAt = elapsed + (enraged ? 4.4 : 5.5)
        enemy.bossAdvanceUntil = enemy.attackAt - 0.55
      }
      return p
    }

    if let due = enemy.pulseAt, elapsed >= due, distance <= 330,
       HaesolRadiantCut.visible(p,in:viewport.bounds(in:self)),
       let loadout = HaesolBossArsenal.loadout(speciesID:enemy.speciesID) {
      // 보스 두 마리가 살아 있을 때 필살기와 다른 보스의 고유기가 포개지지 않게 한다.
      if delayed.contains(where:{ $0.bossStrike != nil && $0.targetID != enemy.id }) ||
         effects.contains(where:{ $0.kind == "hostileBolt" && $0.targetID == enemy.id }) {
        enemy.pulseAt = elapsed + 0.55
      } else {
        castBossTechnique(&enemy,loadout:loadout,target:target)
        return p
      }
    }
    var forward = 1.0, lateral = 0.0
    switch style {
    case .flanker:
      if elapsed >= enemy.attackAt && distance <= 210 {
        enemy.warningTarget = bound(p.offset(axis.x*245,axis.y*245),margin:enemy.radius)
        enemy.attackAt = elapsed + (enemy.kind == "boss" ? 1.05 : 0.72)
        return p
      }
      if distance < 320 {
        forward = min(0.65,max(-0.65,(distance-145)/65))
        lateral = 0.95
      }
    case .breaker:
      if elapsed >= enemy.attackAt && distance <= 137 {
        warnEruption(at:p,radius:145,delay:1.05,owner:enemy.id)
        enemy.stunnedUntil = elapsed + 2.2
        enemy.attackAt = elapsed + (enraged ? 4.2 : 5.4)
        return p
      }
      forward = min(1,max(0,(distance-79)/45))
    case .caster:
      if elapsed < (enemy.bossAdvanceUntil ?? 0) {
        // 일제 사격 뒤에는 전진해 자리를 바꾼다. 검술 사용자가 반격할 거리까지 들어온다.
        let stride = min(max(0,distance-65),speed * 1.7 * dt)
        return walk(from:p,delta:.init(x:axis.x*stride,y:axis.y*stride),radius:enemy.radius*0.72)
      }
      if elapsed >= enemy.attackAt && distance <= 295 {
        enemy.bossCastTarget = target
        enemy.attackAt = elapsed + 0.95
        return p
      }
      forward = min(1,max(-1,(distance-175)/55))
      if distance < 310 { lateral = 0.65 }
    }
    let side = enemy.id.isMultiple(of:2) ? 1.0 : -1.0
    let stride = speed * dt / max(1,hypot(forward,lateral))
    let next = walk(from:p,delta:.init(x:(axis.x*forward-axis.y*lateral*side)*stride,
                                       y:(axis.y*forward+axis.x*lateral*side)*stride),radius:enemy.radius*0.72)
    if hypot(forward,lateral) > 0.5 && next.distance(to:p) < stride*0.22 && distance > 45 {
      return walk(from:p,delta:.init(x:axis.y*side*stride,y:-axis.x*side*stride),radius:enemy.radius*0.72)
    }
    return next
  }

  private mutating func updateEnemies(_ dt: Double, viewport:HaesolViewport) {
    preparePackRush()
    let massAssault = invasion != nil || frontStrength > 0
    let beacon = fieldDevices?.first { $0.kind == .beacon && ($0.endsAt ?? 0) > elapsed }
    let frost = fieldDevices?.first { $0.kind == .frost && ($0.endsAt ?? 0) > elapsed }
    // 한 무리의 폭만큼 벗어나면 포위가 풀린다. 잠시 멈춰 전리품을 줍는 시간은 허용한다.
    // 작은 원을 그리며 회피해도 출발점을 중심으로 영구 포위 판정이 남지 않게 한다.
    let escapeDistance: Double = invasion == nil ? 150 : 80
    if massAssault && (crowdAnchor?.distance(to: player) ?? .infinity) > escapeDistance {
      crowdAnchor = player
      crowdAnchorTime = elapsed
    }
    var contactCount = 0
    var firstContact = 0.0, heavyContact = 0.0
    var strongestContact = 0.0
    var contactPoint = player
    var attacker: HaesolEnemy?
    var attackerRushed = false
    var occupied: [Int: HaesolPoint] = [:]
    if invasion != nil { occupied.reserveCapacity(enemies.count) }
    for i in enemies.indices {
      var enemy = enemies[i]
      if enemy.stunnedUntil > elapsed { continue }
      let fleeing = enemy.id == tactics?.bountyID
      let diversion = !enemy.major && beacon?.contains(enemy.position) == true ? beacon?.point : nil
      let speedScale = !enemy.major && frost?.contains(enemy.position) == true ? 0.5 : 1.0
      let target = fleeing ? bound(enemy.position.offset(enemy.position.x-player.x,enemy.position.y-player.y),margin:25)
        : diversion ?? lureTarget(for: enemy.position) ?? pursuitTarget(for: enemy, massAssault: massAssault)
      let d = enemy.position.distance(to: target)
      var speed: Double
      switch enemy.kind {
      case "boss", "midboss": speed = invasion == nil ? 61 : 77
      case "elite": speed = 69
      case "guard": speed = 50
      case "scout": speed = 99
      case "mage": speed = d < 190 ? 0 : 54
      default: speed = 76
      }
      speed *= (1 + challengePressure * 0.05) * (enemy.species?.pace ?? 1)
      if enemy.speciesID != nil && !enemy.major && enemy.kind != "mage" {
        let sprint = (elapsed + enemy.phase).truncatingRemainder(dividingBy: 5)
        if enemy.kind == "scout" && sprint < 1.1 { speed *= 1.7 }
        speed *= 0.52 + 0.42 * min(1, elapsed / 310)
        if d > 180 { speed *= 1.14 }
      }
      if revised && !enemy.major { speed *= 1.04 + 0.04 * frontStrength }
      if collapsing && !enemy.major { speed *= 1.14 }
      if fleeing { speed = 90 }
      speed *= speedScale
      var next = enemy.position
      let heavy = enemy.kind == "guard" || enemy.major
      let bossStyle = HaesolBossStyle.forEnemy(enemy)
      if bossStyle == nil, let due = enemy.pulseAt, elapsed >= due, enemy.kind != "elite" {
        let enraged = enemy.hp < enemy.maxHP * 0.5
        enemy.pulseAt = elapsed + (enraged ? 4.8 : 7.5)
        warnPulse(enemy, enraged: enraged)
      }
      let rushing = enemy.packRush != nil
      let rushingContact = enemy.packRush.map { elapsed >= $0.starts && elapsed <= $0.ends } ?? false
      if let rush = enemy.packRush {
        if elapsed >= rush.starts {
          let remain = enemy.position.distance(to:rush.target)
          let step = min(remain, 355 * dt * speedScale)
          let dest = enemy.position.toward(rush.target,by:step)
          let wall = obstructed(dest,radius:enemy.radius*0.72)
          if !wall && elapsed <= rush.ends { next = dest }
          if wall || remain <= step || elapsed >= rush.ends {
            enemy.packRush = nil
            enemy.stunnedUntil = elapsed + 0.9
          }
        }
      } else if let aim = enemy.warningTarget {
        if elapsed >= enemy.attackAt {
          if enemy.kind == "mage" {
            if effects.lazy.filter({ $0.kind == "hostileBolt" }).count < 3 {
              emit("hostileBolt",enemy.position,aim,radius:7,damage:9,
                   life:max(1.0/30,enemy.position.distance(to:aim)/(revised ? 265 : 240)),targetID:enemy.id)
            }
            enemy.warningTarget = nil
            enemy.attackAt = elapsed + (revised ? 4.1 : 4.7)
          } else if enemy.chargeUntil == 0 {
            enemy.chargeUntil = elapsed + 0.7
            if enemy.embedded > 0 {
              delayed.append(
                .init(
                  kind: "pursuit", start: enemy.position, end: enemy.position, due: elapsed + dt,
                  damage: Double(enemy.embedded) * 14, radius: enemy.radius + 12))
              enemy.embedded = 0
            }
          } else {
            next = enemy.position.toward(aim, by: min(enemy.position.distance(to: aim), 385 * dt * speedScale))
            if obstructed(next, radius: enemy.radius) || next.distance(to: aim) < 1
              || elapsed >= enemy.chargeUntil
            {
              enemy.chargeUntil = 0
              enemy.warningTarget = nil
              enemy.attackAt = elapsed + 4.2
              enemy.stunnedUntil = elapsed + 0.80
              emit("slam", enemy.position, enemy.position, radius: 38, life: 0.35)
              next = enemy.position
            }
          }
        }
      } else if let bossStyle {
        next = maneuverBoss(&enemy,style:bossStyle,target:target,speed:speed,dt:dt,viewport:viewport)
      } else if elapsed >= enemy.attackAt
        && ((heavy && d < 190) || (enemy.kind == "mage" && d < 270))
      {
        let aim =
          enemy.kind == "mage" ? target : bound(enemy.position.toward(target, by: 245), margin: 15)
        enemy.warningTarget = aim
        enemy.attackAt = elapsed + (enemy.kind == "boss" ? 1.05 : 0.72)
        if enemy.embedded > 0 && enemy.kind == "mage" {
          delayed.append(
            .init(
              kind: "pursuit", start: enemy.position, end: enemy.position, due: elapsed + dt,
              damage: Double(enemy.embedded) * 14, radius: enemy.radius + 12))
          enemy.embedded = 0
        }
      } else if speed > 0 {
        let delta = enemy.position.toward(target, by: min(speed * dt, d))
        next = walk(
          from: enemy.position,
          delta: .init(x: delta.x - enemy.position.x, y: delta.y - enemy.position.y),
          radius: enemy.radius * 0.72)
        if next.distance(to: enemy.position) < speed * dt * 0.3 && d > 40 {
          let sign: Double = enemy.id % 2 == 0 ? 1 : -1
          let sidestep = HaesolPoint(
            x: -(delta.y - enemy.position.y) * sign, y: (delta.x - enemy.position.x) * sign)
          next = walk(from: enemy.position, delta: sidestep, radius: enemy.radius * 0.72)
        }
      }
      // 같은 칸에 몰린 추격병은 앞 개체의 옆으로 조금씩 비켜 간다.
      if invasion != nil && !heavy && !rushing && speed > 0 && enemy.crossingExit == nil {
        let cell = Int(next.y / 23) * 4096 + Int(next.x / 23)
        if let other = occupied[cell], next.squaredDistance(to: other) < 400 {
          let angle = enemy.phase + elapsed * 0.12
          let spread = next == other ? next.offset(cos(angle), sin(angle)) : other.toward(next, by: other.distance(to: next) + dt * 38)
          let candidate = bound(spread, margin: enemy.radius)
          if !obstructed(candidate, radius: enemy.radius * 0.72) { next = candidate }
        }
        occupied[cell] = next
      }
      enemy.position = next
      if !fleeing && next.distance(to: player) < enemy.radius + 13 {
        // 첫 의뢰의 일반 적은 첫 1분 뒤부터 90초 동안 접촉 피해가 서서히 커진다.
        var contact: Double
        if enemy.crossingExit != nil { contact = 0.65 + 0.45 * frontStrength }
        else if enemy.kind == "boss" { contact = invasion != nil && stageID < 6 ? 8 + 2 * Double(stageID - 1) : 18 }
        else if enemy.major && invasion != nil { contact = 12 }
        else if enemy.chargeUntil > 0 { contact = 13 }
        else if rushingContact { contact = 6 }
        else if enemy.speciesID != nil {
          contact = (stageID == 1 ? 1.25 : 1.85) + 1.4 * frontStrength
        }
        else { contact = stageID == 1 ? min(5, 2.5 + max(0, elapsed - 60) / 90 * 2.5) : 7 }
        if revised && !enemy.major { contact *= 1.10 + 0.12 * frontStrength }
        if massAssault {
          if contactCount == 0 { firstContact = contact }
          if heavy { heavyContact = max(heavyContact, contact) }
          contactCount += 1
          if contact > strongestContact {
            strongestContact = contact; contactPoint = next; attacker = enemy
            attackerRushed = rushingContact || enemy.chargeUntil > 0
          }
        } else {
          hurt(contact, from: next, cause: "접촉")
        }
        if enemy.embedded > 0 {
          delayed.append(
            .init(
              kind: "pursuit", start: next, end: next, due: elapsed + dt,
              damage: Double(enemy.embedded) * 14, radius: enemy.radius + 10))
          enemy.embedded = 0
        }
      }
      enemies[i] = enemy
    }
    // 약한 측면 병사가 먼저 닿아 보스 타격을 상쇄하지 않게 한다. 포위 피해는 한 번만 적용한다.
    if contactCount > 0 {
      let blockedFor = elapsed - (crowdAnchorTime ?? elapsed)
      let pinned = invasion == nil ? min(1, max(0, blockedFor - 14) / 3) : min(1, max(0, blockedFor - 3) / 2)
      let crowd = Double(min(6, contactCount - 1))
      let pressure = invasion == nil ? crowd * 0.65 * frontStrength
        : crowd * 0.55 + (pinned > 0 && contactCount > 1 ? 1.5 : 0)
      // 포위권에서 빠져나가는 동안 스친 일반 적과, 갇혀서 맞는 피해를 구분한다.
      let glance = invasion != nil && stageID == 1 ? 0.54 + 0.46 * pinned : 1
      // 이동 중에도 여러 마리가 한꺼번에 닿으면 일부 압박을 받고, 포위가 길어지면 전부 받는다.
      let overlap = revised ? min(0.55, 0.14 * crowd) : 0
      let contact = firstContact + (strongestContact - firstContact + pressure) * max(pinned, overlap)
      let cause = (attacker?.species?.name ?? "몬스터") + (attackerRushed ? " · 돌진" : " · 접촉")
      hurt(max(heavyContact, contact * glance), from: contactPoint, cause: cause)
    }
    // 문 반대편에 장시간 남은 일반 적이 전체 웨이브 한도를 점유하지 않게 한다.
    let incomingSun = delayed.first { $0.kind == "sun" }
    enemies.removeAll { enemy in
      if let exit = enemy.crossingExit,
         enemy.position.distance(to:exit) < 12 || elapsed >= (enemy.crossingDeadline ?? .infinity) {
        if let incomingSun, enemy.position.distance(to:incomingSun.end) <= incomingSun.radius + enemy.radius {
          return false
        }
        return true
      }
      guard !enemy.major, enemy.position.distance(to: player) > 800 else {
        return false
      }
      // 해오름의 피해권이 일반 적 정리 거리보다 넓다. 착탄 직전 사라져 토벌이 누락되는 것을 막는다.
      if let incomingSun, enemy.position.distance(to: incomingSun.end) <= incomingSun.radius + enemy.radius {
        return false
      }
      return true
    }
  }

  private func pursuitTarget(for enemy: HaesolEnemy, massAssault: Bool) -> HaesolPoint {
    guard let exit = enemy.crossingExit else {
      if enemy.speciesID != nil && !enemy.major && enemy.id.isMultiple(of: 6)
          && enemy.position.squaredDistance(to: player) > 95 * 95 {
        return bound(player.offset(direction.x * 72, direction.y * 72), margin: 18)
      }
      return player
    }
    // 측면 분대는 퇴로를 가로지르고, 주력은 해솔이 방향을 바꾸면 다시 꺾어 들어온다.
    guard massAssault, !enemy.id.isMultiple(of: 4) else { return exit }
    let dx = player.x - enemy.position.x, dy = player.y - enemy.position.y
    let distance = hypot(dx, dy)
    guard distance > 68 else { return player }
    // 원거리에서는 한 점에 포개지지 않도록 진입 각을 나눈다. 접촉 거리에서는 해솔을 직접 겨눈다.
    let flank = Double(enemy.id % 7 - 3) * min(10, (distance - 68) / 10) / distance
    return player.offset(-dy * flank, dx * flank)
  }
}

extension HaesolBattle {
  private mutating func bindFlamingKnots(at anchor: HaesolEnemy, damage: Double) {
    let candidates = enemies.filter {
      ($0.burningKnotUntil ?? 0) <= elapsed && $0.position.distance(to: anchor.position) <= 132 + $0.radius
    }.sorted {
      let left = $0.position.distance(to: anchor.position), right = $1.position.distance(to: anchor.position)
      return left == right ? $0.id < $1.id : left < right
    }.prefix(7)
    let duration = 1.24
    for target in candidates {
      guard let index = enemies.firstIndex(where: { $0.id == target.id }) else { continue }
      enemies[index].burningKnotUntil = elapsed + duration
      emit("thread", anchor.position, target.position, radius: target.radius + 8,
           life: duration, targetID: target.id, knotAnchorID: anchor.id)
      hit(target.id, damage: damage * 0.18, source: anchor.position, stun: duration)
      for tick in 1...4 {
        delayed.append(.init(kind: "threadBurn", start: anchor.position, end: target.position,
                             due: elapsed + Double(tick) * 0.29, damage: damage * 0.27,
                             radius: target.radius, targetID: target.id))
      }
    }
  }

  private mutating func hit(_ id: Int, damage: Double, source: HaesolPoint, stun: Double = 0, swordWave: Bool = false) {
    guard let i = enemies.firstIndex(where: { $0.id == id }) else { return }
    let enemy = enemies[i]
    let normal = !enemy.major
    var value = damage
    if enemy.kind == "boss" { value *= Double(100 - bossBarrier) / 100 }
    // 정면 방어 중인 파수병은 벽에 충돌하거나 속박되면 방어가 풀린다.
    if enemy.kind == "guard" && enemy.warningTarget != nil && enemy.stunnedUntil < elapsed {
      value *= 0.65
    }
    if lastPriorityID == id {
      lastPriorityHit += 1
    } else {
      lastPriorityID = id
      lastPriorityHit = 1
    }
    var focusedHit: Bool?
    if lastPriorityHit >= 3, let focus = passives["focus"] {
      value *= 1 + 0.22 * Double(focus)
      focusedHit = true
      lastPriorityHit = 0
    }
    let sourceName = damageSource ?? "기타"
    let actual = min(value,enemy.hp)
    tactics?.report.dealt[sourceName, default: 0] += actual
    enemies[i].hitAt = elapsed
    enemies[i].hp -= value
    if enemy.major && enemy.kind != "elite" && enemies[i].hp > 0 && enemies[i].hp <= enemy.maxHP * 0.5
      && enemy.hp > enemy.maxHP * 0.5 {
      if enemy.bossNextUltimate == true, let due = enemy.pulseAt {
        enemies[i].pulseAt = min(due,max(elapsed + 0.9,enemy.stunnedUntil + 1.0))
      }
      tactics?.announce("2단계  ·  보스의 체력이 절반 남았어요", at: elapsed)
      emit("bossArrival", enemy.position, enemy.position, radius: 90, life: 0.75)
    }
    if stun > 0 {
      let duration = stun * (1 + 0.25 * Double(passives["silk"] ?? 0)) * (normal ? 1 : 0.35)
      enemies[i].stunnedUntil = max(enemies[i].stunnedUntil, elapsed + duration)
    }
    if enemies[i].hp > 0 {
      emit("hit", source, enemy.position, radius: enemy.radius, damage: value,
           life: swordWave ? 0.22 : 0.12, targetID: id, swordWaveContact: swordWave ? true : nil,
           struckSpecies: enemy.speciesID)
      effects[effects.count-1].focusedHit = focusedHit
      return
    }
    kills += 1
    enemies.remove(at: i)
    if enemy.major {
      delayed.removeAll { $0.targetID == id && ($0.bossStrike != nil || $0.kind == "eruption" || $0.kind == "pulseRepeat") }
      effects.removeAll { $0.targetID == id && ($0.kind == "bossTell" || $0.kind == "dangerZone") }
    }
    if enemy.burningKnotUntil != nil {
      effects.removeAll { $0.kind == "thread" && $0.targetID == id }
    }
    let boss = enemy.kind == "boss"
    if boss {
      targetDefeated = true
      if let start = tactics?.bossStart { tactics?.report.bossSeconds = elapsed - start }
      tactics?.announce("게이트 붕괴  ·  마지막 공세", at: elapsed)
    } else if enemy.kind == "midboss" { tactics?.report.midbosses += 1 }
    else if enemy.kind == "elite" { tactics?.report.elites += 1 }
    if id == tactics?.bountyID {
      tactics?.bountyID = nil
      recoveredCoins = salvageCollected + 8
      tactics?.announce("현상금 회수  ·  수당 +8", at: elapsed)
      emit("relicDrop",enemy.position,enemy.position,radius:55,life:0.7)
    }
    if !normal {
      eliteKills += 1
      if !boss {
        if invasion == nil { stones += 1 }
        else {
          if enemy.kind == "midboss" || eliteKills > 1 {
            let loot: HaesolFieldSupply.Kind = enemy.kind == "midboss" ? .vault : .stone
            invasion?.prizes.append(.init(kind: loot, position: enemy.position))
          }
          if enemy.kind == "elite" {
            let bonus: HaesolFieldSupply.Kind = random.fraction() < 0.18 && !canRevive ? .revive : .fury
            invasion?.prizes.append(.init(kind: bonus, position: enemy.position.offset(34, 0)))
          }
          emit("relicDrop", enemy.position, enemy.position, radius: 48, life: 0.75)
        }
      }
      hp = min(maxHP, hp + maxHP * (invasion == nil ? 0.18 : (revised ? 0.06 : 0.1)))
    }
    emit(
      normal ? "kill" : "break", source, enemy.position, radius: normal ? 17 : 48, damage: value,
      life: normal ? 0.30 : 0.60, swordWaveContact: swordWave ? true : nil, struckSpecies: enemy.speciesID)
    effects[effects.count-1].focusedHit = focusedHit
    if boss { effects[effects.count-1].fallenBoss = true }
    let worth = boss ? 18 : (normal ? 1 : 8)
    // 측면 병력의 결정과 일반 금화는 무리 단위로 지급해 증원이 급성장으로 이어지지 않게 한다.
    if invasion != nil {
      // 한꺼번에 처치해도 결정이 폭증하지 않는다. 전리품을 놓치면 다음 처치 때 다시 기회가 온다.
      if elapsed >= (invasion?.nextCrystal ?? 0) || !normal {
        let amount = normal ? max(1, nextXP / 7) : max(3, nextXP / 3)
        depositLoot(at: enemy.position, experience: amount, coins: 0)
        // 기본 검술이 한 가지 늘어도 기존 초반 결정 지급 속도는 유지한다.
        let earlyPool = pool.count - (pool.contains("scabbard") ? 1 : 0) < 4
        let seconds = (earlyPool ? 10.7 : 9.2) * (duration == 900 ? 1.16 : 1)
        let next = elapsed + seconds * Double(amount) / Double(nextXP)
        invasion?.nextCrystal = next
      }
    } else if enemy.crossingExit == nil || enemy.id.isMultiple(of: 6) {
      depositLoot(at: enemy.position, experience: worth, coins: 0)
    }
    var coins = boss ? 9 : !normal ? 4 : kills == 1 ? 3 : kills.isMultiple(of: 8) ? 1 : 0
    if normal, coins > 0 {
      if elapsed >= (nextHordeCoin ?? 0) { nextHordeCoin = elapsed + (frontStrength > 0 ? 10 : 15) }
      else { coins = 0 }
    }
    if coins > 0 {
      let beside = bound(enemy.position.offset(enemy.id.isMultiple(of: 2) ? 14 : -14, 4), margin: 8)
      depositLoot(at: obstructed(beside, radius: 6) ? enemy.position : beside, experience: 0, coins: coins)
    }
  }
  private mutating func depositLoot(at point: HaesolPoint, experience: Int, coins: Int) {
    if drops.count < 90 {
      let key = identifier()
      drops.append(.init(id: key, position: point, value: experience, coins: coins > 0 ? coins : nil))
      return
    }
    // 바닥 한도에 도달하면 같은 종류의 가장 가까운 더미에 합친다. 기존 보상의 가치는 보존한다.
    let sameKind = drops.indices.filter { (drops[$0].currencyValue > 0) == (coins > 0) }
    let index: Int?
    if sameKind.isEmpty && frontStrength > 0 {
      // 새 금화가 발밑의 경험치 결정을 밀어내지 않게 먼 더미부터 합친다.
      index = drops.indices.max { drops[$0].position.distance(to: point) < drops[$1].position.distance(to: point) }
    } else {
      let candidates = sameKind.isEmpty ? Array(drops.indices) : sameKind
      index = candidates.min { drops[$0].position.distance(to: point) < drops[$1].position.distance(to: point) }
    }
    if let index {
      // 초기에 떨어진 결정이 슬롯을 모두 차지해도, 지금 쓰러진 적 곁에는 전리품이 남아야 한다.
      if frontStrength > 0, drops[index].position.distance(to: point) > 60 || sameKind.isEmpty,
         let neighbor = drops.indices.filter({ $0 != index && (drops[$0].currencyValue > 0) == (drops[index].currencyValue > 0) })
          .min(by: { drops[$0].position.distance(to: drops[index].position) < drops[$1].position.distance(to: drops[index].position) }) {
        let old = drops[index]
        drops[neighbor].value += old.value
        if old.currencyValue > 0 { drops[neighbor].coins = drops[neighbor].currencyValue + old.currencyValue }
        let key = identifier()
        drops[index] = .init(id: key, position: point, value: experience, coins: coins > 0 ? coins : nil)
        return
      }
      let previousCoins = drops[index].currencyValue
      drops[index].value += experience
      if coins > 0 { drops[index].coins = previousCoins + coins }
    }
  }
  private mutating func area(
    _ center: HaesolPoint, _ radius: Double, _ damage: Double, stun: Double = 0
  ) {
    let ids = enemies.filter { $0.position.distance(to: center) <= radius + $0.radius }.map(\.id)
    for id in ids { hit(id, damage: damage, source: center, stun: stun) }
  }
  @discardableResult private mutating func line(
    _ kind: String, _ start: HaesolPoint, _ end: HaesolPoint, width: Double, damage: Double,
    stun: Double = 0, life: Double = 0.24
  ) -> [Int] {
    let victims = enemies.filter { $0.position.distanceToLine(start, end) < width + $0.radius }
    emit(kind, start, end, radius: width, damage: damage, life: life)
    for victim in victims { hit(victim.id, damage: damage, source: start, stun: stun) }
    return victims.map(\.id)
  }
  // 불덩이가 실제로 지난 구간에서만 피격 처리한다. 중단 후에도 같은 적을 두 번 때리지 않는다.
  private mutating func launchFireball(_ kind: String, from start: HaesolPoint, to end: HaesolPoint,
                                       width: Double, damage: Double) {
    let visualID = nextID
    emit(kind, start, end, radius: width, damage: damage, life: 0.25)
    delayed.append(.init(kind: hasFlame && kind == "solarReturn" ? "homingReturn" : "solarFlight",
                         start:start,end:end,due:elapsed+1.0/30,damage:damage,radius:width,
                         flightStep:1,visualID:visualID))
  }

  func lureTarget(for point: HaesolPoint) -> HaesolPoint? {
    guard elapsed < decoyUntil else { return nil }
    guard let wisps, !wisps.isEmpty else { return decoy }
    return wisps.min { $0.squaredDistance(to:point) < $1.squaredDistance(to:point) }
  }

  private func edgePoint(from p:HaesolPoint,towards target:HaesolPoint) -> HaesolPoint {
    let d = HaesolPoint.zero.toward(.init(x:target.x-p.x,y:target.y-p.y),by:1)
    var distance = hypot(worldWidth,worldHeight)
    if d.x > 0 { distance = min(distance,(worldWidth-p.x)/d.x) }
    if d.x < 0 { distance = min(distance,-p.x/d.x) }
    if d.y > 0 { distance = min(distance,(worldHeight-p.y)/d.y) }
    if d.y < 0 { distance = min(distance,-p.y/d.y) }
    return bound(p.offset(distance*d.x,distance*d.y),margin:0)
  }
  private func trailSpeed(_ kind:String) -> Double {
    switch kind {
    case "lionFlank": return 900
    case "worldRoll": return 430
    case "scabbard", "breakout": return 660
    case "splitKnife": return 710
    default: return 480
    }
  }
  private mutating func launchTrail(_ kind:String,from:HaesolPoint,to:HaesolPoint,width:Double,damage:Double) {
    let length = from.distance(to:to)
    guard length > 0.01 else { return }
    if ["worldRoll", "splitKnife", "lionCharge", "lionFlank", "scabbard", "breakout"].contains(kind) {
      emit(kind,from,to,radius:width,damage:damage,life:length/trailSpeed(kind))
    }
    delayed.append(.init(kind:"sweptTrail",start:from,end:to,due:elapsed+1.0/30,
                         damage:damage,radius:width,flightStep:1,traceKind:kind))
  }
  private mutating func summonCrossingLions(damage: Double) {
    let center = player, halfLength = hypot(490.0,232.0)
    let speed = trailSpeed("lionFlank")
    for side in [-1.0,1.0] {
      // 월드 끝에서는 축별 좌표를 잘라 대각을 꺾지 않고 같은 직선과 시전 중심을 보존한다.
      let top = center.offset(side*490,-232), bottom = center.offset(-side*490,232)
      let from = bound(top,margin:0) == top ? top : edgePoint(from:center,towards:top)
      let to = bound(bottom,margin:0) == bottom ? bottom : edgePoint(from:center,towards:bottom)
      let entryDelay = (halfLength-center.distance(to:from))/speed
      if entryDelay > 0.0001 {
        delayed.append(.init(kind:"enterLionFlank",start:from,end:to,due:elapsed+entryDelay,damage:damage,radius:90))
      } else { launchTrail("lionFlank",from:from,to:to,width:90,damage:damage) }
    }
  }
  private mutating func sweepTrail(_ attack:HaesolDelayedAttack) {
    guard let kind = attack.traceKind else { return }
    let fissure = kind == "smash" || kind == "quake"
    let speed = trailSpeed(kind), length = attack.start.distance(to:attack.end)
    let step = attack.flightStep ?? 1, span = fissure ? 36 : speed/30
    let previous = attack.lastPoint ?? attack.start
    let distance = min(length,Double(step)*span)
    let front = attack.start.toward(attack.end,by:distance)
    if fissure { emit(kind,previous,front,radius:attack.radius,damage:attack.damage,life:0.47) }
    let earlier = Set(attack.struck ?? [])
    let contacts = enemies.filter { !earlier.contains($0.id) && $0.position.distanceToLine(previous,front) <= attack.radius+$0.radius }
    let swordWave = kind == "scabbard" || kind == "breakout"
    for enemy in contacts {
      hit(enemy.id, damage:attack.damage, source:previous, stun:kind == "lionFlank" ? 0.36 : 0, swordWave:swordWave)
    }
    // 하나의 검기가 두 번째 적까지 관통한 순간에만 공명석 파문을 일으킨다.
    if swordWave, earlier.count < 2,
       earlier.count + contacts.count >= 2, let last = contacts.last {
      resonate(count: earlier.count + contacts.count, at: last.position, damage: attack.damage)
    }
    if distance < length {
      var next = attack
      next.flightStep = step+1; next.struck = (attack.struck ?? [])+contacts.map(\.id)
      next.lastPoint = front; next.due += span/speed
      delayed.append(next)
    } else if kind == "quake" {
      emit("quakeBed",attack.start,attack.end,radius:attack.radius,life:2)
      delayed.append(.init(kind:"quakeBurn",start:attack.start,end:attack.end,due:elapsed+0.4,
                           damage:attack.damage*0.17,radius:attack.radius,flightStep:1))
    }
  }

  private mutating func updateWisps(_ dt:Double) {
    guard let ids = wispIDs, var shots = nextWispShot, var sites = wisps,
          shots.count == sites.count, ids.count == sites.count, !sites.isEmpty else { return }
    let level = skills["lure"] ?? 1, net = awakenings["lure"] == "snare"
    if elapsed >= decoyUntil {
      for p in sites {
        let size = net ? 108.0 : 54.0
        emit(net ? "snare" : "lureBurst",p,p,radius:size,life:0.38)
        let damage = (14+Double(level)*3+strikeBonus)/sqrt(Double(sites.count))
        if net { netImpact(p,radius:size,damage:damage,stun:0.7) }
        else { area(p,size,damage) }
      }
      wispIDs = nil; nextWispShot = nil; wisps = nil
      return
    }
    for i in sites.indices {
      let site = sites[i]
      let nearest = enemies.min { $0.position.squaredDistance(to:site) < $1.position.squaredDistance(to:site) }
      let angle = elapsed*1.23+Double(i)*2 * .pi/Double(sites.count)
      let focus = nearest.flatMap { $0.position.distance(to:player) < 400 ? $0.position : nil } ?? player
      let destination = focus.offset(cos(angle)*Double(46+i*3),sin(angle)*Double(35+i*3))
      let previous = sites[i]
      let p = bound(previous.toward(destination,by:min(116*dt,previous.distance(to:destination))),margin:3)
      sites[i] = p
      if let n = effects.firstIndex(where:{ $0.id == ids[i] }) {
        effects[n].from = previous
        effects[n].to = p
      }
      if elapsed >= shots[i], let enemy = nearest, enemy.position.distance(to:p) < 175 {
        let travel = max(0.10,p.distance(to:enemy.position)/420)
        emit("wispBolt",p,enemy.position,radius:net ? 11 : 7,life:travel)
        delayed.append(.init(kind:net ? "snare" : "wispImpact",start:p,end:enemy.position,due:elapsed+travel,
                             damage:(12+strikeBonus*0.35)/sqrt(Double(sites.count)),radius:net ? 108 : 35))
        shots[i] = elapsed+0.78
      }
    }
    wisps = sites; nextWispShot = shots
  }

  private mutating func netImpact(_ center:HaesolPoint,radius:Double,damage:Double,stun:Double) {
    let victims = enemies.filter { ($0.emberNetUntil ?? 0) <= elapsed && $0.position.distance(to:center) <= radius+$0.radius }
    for foe in victims {
      if let i = enemies.firstIndex(where:{ $0.id == foe.id }) { enemies[i].emberNetUntil = elapsed+0.22 }
      hit(foe.id,damage:damage,source:center,stun:stun)
    }
  }

  // 한 사분면의 무리가 모든 렌즈를 차지하지 않게 방향을 돌며 서로 다른 적부터 고른다.
  private mutating func lensSites(_ candidates:[HaesolEnemy], primary:HaesolPoint) -> [HaesolPoint] {
    var groups = [[HaesolPoint]](repeating:[],count:4)
    let angle = random.fraction()*2 * .pi
    for enemy in candidates {
      let a = atan2(enemy.position.y-player.y,enemy.position.x-player.x)-angle
      let sector = ((Int(floor(a/(.pi/2)))%4)+4)%4
      groups[sector].append(enemy.position)
    }
    var sites:[HaesolPoint] = []
    while sites.count < 5 && groups.contains(where:{ !$0.isEmpty }) {
      for i in groups.indices where !groups[i].isEmpty && sites.count < 5 {
        let index = Int(random.fraction()*Double(groups[i].count))
        let site = groups[i].remove(at:index)
        if sites.allSatisfy({ $0.distance(to:site)>18 }) { sites.append(site) }
      }
    }
    let shortfall = 5-sites.count
    for i in 0..<shortfall {
      let a = angle+Double(i)*2 * .pi/Double(shortfall)
      sites.append(bound(primary.offset(cos(a)*131,sin(a)*131),margin:2))
    }
    return sites
  }

  private mutating func announceFirstCast(_ skill: String) {
    guard let title = tactics?.firstCasts?[skill] else { return }
    tactics?.firstCasts?[skill] = nil
    tactics?.announce("각성  ·  " + title, at: elapsed)
  }

  private mutating func updateOrbitAura() {
    guard hasFlame, awakenings["orbit"] == "ripple", let level = skills["orbit"] else { return }
    announceFirstCast("orbit")
    let radius = Self.orbitAuraRadius
    if let id = orbitAuraID, let index = effects.firstIndex(where:{ $0.id == id }) {
      effects[index].from = player
      effects[index].to = player
      effects[index].radius = radius
    } else {
      effects.removeAll { $0.kind == "spiralBurn" || ($0.kind == "ripple" && $0.lifetime == 3) }
      orbitAuraID = nextID
      emit("ripple",player,player,radius:radius,life:1.80)
    }
    let interval = 0.64/(1+0.025*Double(min(12,speedTraining))+(overcharged ? 0.4 : 0))
    guard let due = orbitBurnDue else { orbitBurnDue = elapsed+interval; return }
    if elapsed + 1e-8 >= due {
      let damage = 17+Double(level-1)*6+strikeBonus
      let target = passives["afterimage"] == nil ? nil : enemies
        .filter { $0.position.distance(to:player) <= radius+$0.radius }
        .min { $0.position.squaredDistance(to:player) < $1.position.squaredDistance(to:player) }
      area(player,radius,damage*0.53)
      if let target { applyAfterimage(target:target,damage:damage) }
      orbitBurnDue = due + interval
    }
  }

  static func drawReach(_ level: Int) -> Int { 155 + level * 6 }
  static func orbitRadius(_ level: Int, flame: Bool) -> Int { 66 + level * 7 + (flame ? level * 9 / 2 : 0) }

  static func swordWaveReach(_ level: Int) -> Int { 240 + 22 * level }

  private mutating func castSwordWave(level: Int, damage: Double, awakened: Bool) {
    let reach = Double(Self.swordWaveReach(level))
    let width = Double(15 + 3 * level)
    let heading = atan2(direction.y, direction.x)
    let spread = 28 * Double.pi / 180
    for offset in awakened ? [-spread, 0, spread] : [0] {
      let end = player.offset(reach * cos(heading + offset), reach * sin(heading + offset))
      launchTrail(awakened ? "breakout" : "scabbard", from: player, to: end,
                  width: width, damage: damage)
    }
  }

  private static let orbTravel = 225.0
  private func orbRadius(_ level: Int) -> Double { hasFlame ? 18 + 4 * Double(level) : 20 }

  private mutating func fireSkills(_ viewport: HaesolViewport) {
    for skill in Self.skillIDs {
      if skill == "orbit", hasFlame, awakenings[skill] == "ripple" { continue }
      guard let level = skills[skill], (nextSkill[skill] ?? 0) <= elapsed else { continue }
      if skill == "lure", wispIDs?.isEmpty == false, elapsed < decoyUntil {
        nextSkill[skill] = decoyUntil
        continue
      }
      let range: Double
      switch skill {
      case "draw": range = Double(Self.drawReach(level))
      case "orbit": range = Double(Self.orbitRadius(level, flame: hasFlame))
      case "crescent" where awakenings[skill] == nil: range = min(250, Self.orbTravel + orbRadius(level))
      case "scabbard": range = Double(Self.swordWaveReach(level))
      case "smash": range = 100
      case "knife", "sunpin", "sunset": range = awakenings[skill] == "corona" ? 510 : 365
      default: range = 250
      }
      // 4단계 시절 저장된 출격은 재개해도 기존 발동 타이밍을 유지한다.
      let trigger = invasion == nil ? (skill == "draw" ? 156 : skill == "orbit" ? 100 : range) : range
      let field = skill == "guardblade" ? viewport.bounds(in: self) : nil
      let nearby = enemies.filter { enemy in
        if let field { return HaesolRadiantCut.visible(enemy.position, in: field) }
        return enemy.position.distance(to: player) <= trigger + enemy.radius
      }
      let priority = invasion != nil || frontStrength > 0 ? nearby.first { $0.major } : nil
      let target = priority ?? nearby.min {
        $0.position.distance(to: player) < $1.position.distance(to: player)
      }
      if target == nil && skill != "lure" && skill != "scabbard" {
        nextSkill[skill] = elapsed + 0.14
        continue
      }
      announceFirstCast(skill)
      damageSource = skill
      let form = awakenings[skill] ?? skill
      let damage = 17 + Double(level - 1) * 6 + strikeBonus
      let cooldown: Double
      switch skill {
      case "scabbard":
        // 한 방향으로만 날아가는 검기는 첫 보조 공격을 얻기 전까지 초반 적을 관통할 위력을 보장한다.
        let solo = revised && skills.count == 1
        cooldown = solo ? 1.05 : 1.65
        castSwordWave(level: level, damage: solo ? damage + 8 : damage, awakened: form == "breakout")
      case "draw":
        guard let target else { continue }
        cooldown = 1.05
        let start = player
        let end = start.toward(target.position, by: range)
        let baseWidth = 12 + Double(level) + (invasion == nil ? 0 : min(3, bladeTrainingBonus) + Double(level - 1) * 1.5)
        let width = hasFlame ? min(40, baseWidth + Double(level) * 2.5) : baseWidth
        let ids = line("draw", start, end, width: width, damage: damage, life: 0.29)
        if form == "echo" && hasFlame {
          // 최초 표적에서 사선을 교차하고 마지막에는 반대편으로 길게 벤다.
          let pivot = target.position
          let aim = start.distance(to:pivot)>0.001 ? start.toward(pivot,by:1) : start.offset(direction.x,direction.y)
          let facing = atan2(aim.y-start.y,aim.x-start.x)
          let reach = range
          let strokes = [(angle:-0.86,halfLength:0.44),(angle:0.79,halfLength:0.46),
                         (angle:Double.pi+0.04,halfLength:0.57)]
          for (i,stroke) in strokes.enumerated() {
            let angle = facing + stroke.angle, halfLength = reach * stroke.halfLength
            let dx = cos(angle)*halfLength, dy = sin(angle)*halfLength
            let from = pivot.offset(-dx,-dy), to = pivot.offset(dx,dy)
            delayed.append(.init(kind:"echo",start:from,end:to,
                                 due:elapsed+Double(i+1)*0.095,damage:damage*0.54,radius:i == 2 ? 42.5 : 17))
          }
        } else if form == "echo" {
          delayed.append(.init(kind:"echo",start:end,end:start,due:elapsed+0.20,damage:damage*1.25,radius:19))
        }
        resonate(count: ids.count, at: end, damage: damage)
      case "orbit":
        cooldown = 1.5
        let rad = range
        let count = enemies.filter { $0.position.distance(to: player) < rad + $0.radius }.count
        emit("orbit", player, player, radius: rad)
        area(player, rad, damage)
        if form == "ripple" && count >= 2 {
          delayed.append(
            .init(
              kind: "ripple", start: player, end: player, due: elapsed + 0.20, damage: damage,
              radius: rad * 1.85))
        }
        resonate(count: count, at: player, damage: damage)
      case "knife":
        cooldown = 0.97
        guard let best = nearby.max(by: { $0.hp < $1.hp }) else { continue }
        if form == "pursuit" && hasFlame {
          let axis = atan2(best.position.y-player.y,best.position.x-player.x)
          for i in -3...3 {
            let angle = axis + Double(i)*0.16
            let end = bound(player.offset(cos(angle)*385,sin(angle)*385),margin:0)
            launchTrail("splitKnife",from:player,to:end,width:7,damage:damage*0.49)
          }
          break
        }
        if invasion != nil && form == "knife" && level >= 2 {
          let extra = level == 6 ? 4 : level / 2
          for other in nearby.lazy.filter({ $0.id != best.id }).prefix(extra) {
            let delay = HaesolKnifeFlight.lifetime(distance: player.distance(to: other.position))
            emit("knife", player, other.position, radius: other.radius, life: delay, targetID: other.id)
            delayed.append(.init(kind: "knifeImpact", start: player, end: other.position,
              due: elapsed + delay, damage: damage * 0.75, radius: other.radius, targetID: other.id, knifeForm: form))
          }
        }
        let flight = HaesolKnifeFlight.lifetime(distance: player.distance(to: best.position))
        let link = form == "thread" && !hasFlame
          ? nearby.filter { $0.id != best.id }.max(by: { $0.hp < $1.hp })?.id : nil
        emit("knife", player, best.position, radius: best.radius, life: flight, targetID: best.id)
        delayed.append(.init(kind: "knifeImpact", start: player, end: best.position,
          due: elapsed + flight, damage: damage, radius: best.radius, targetID: best.id,
          linkedID: link, knifeForm: form))
      case "stake":
        guard let target else { continue }
        cooldown = form == "stake" ? 2.0 : 2.6
        let aim = target.position.distance(to:player)>0.01 ? target.position : player.offset(direction.x,direction.y)
        let angle = atan2(aim.y-player.y,aim.x-player.x), dx = cos(angle), dy = sin(angle)
        let origin = bound(player.offset(-8*dx-14*dy,-8*dy+14*dx),margin:3)
        if form == "triangle" {
          summonCrossingLions(damage:damage*1.40)
        } else if form == "chain" {
          let end = origin.toward(aim,by:269)
          emit("lionRoar",origin,end,radius:269,life:0.55)
          delayed.append(.init(kind:"roarHit",start:origin,end:end,due:elapsed+0.16,damage:damage*1.90,radius:269))
        } else {
          let end = bound(origin.toward(aim,by:Double(290+level*38)),margin:2)
          launchTrail("lionCharge",from:origin,to:end,width:16.5 + Double(level)*6,damage:damage*1.55)
        }
      case "crescent":
        cooldown = 1.9
        guard let target else { continue }
        let aim = player.distance(to:target.position) > 0.01 ? target.position : player.offset(direction.x,direction.y)
        let end = player.toward(aim, by: Self.orbTravel)
        if form == "crosswind" && hasFlame {
          let nozzle = player
          let tip = player.toward(aim,by:HaesolFlameStream.reach)
          emit("crosswind",nozzle,tip,radius:HaesolFlameStream.reach,life:HaesolFlameStream.lifetime)
          for tick in 1...HaesolFlameStream.ticks {
            delayed.append(.init(kind:"streamTick",start:nozzle,end:tip,due:elapsed+Double(tick)*HaesolFlameStream.interval,
                                 damage:damage*0.45,radius:HaesolFlameStream.reach,flightStep:tick))
          }
          break
        }
        if hasFlame && form == "moonpierce" {
          launchTrail("worldRoll",from:player,to:edgePoint(from:player,towards:aim),width:50,damage:damage*2.15)
          break
        }
        let orbRadius = self.orbRadius(level)
        launchFireball("crescent", from: player, to: end, width: orbRadius, damage: damage)
        if form == "crosswind" {
          let waveEnd = player.toward(target.position, by: hasFlame ? HaesolFlameWave.reach : 225)
          delayed.append(.init(kind: "igniteFan", start: player, end: waveEnd, due: elapsed + 0.30,
                               damage: damage * 0.70, radius: player.distance(to: waveEnd)))
        } else {
          delayed.append(.init(kind: hasFlame && form == "moonpierce" ? "splitReturn" : "return", start: end, end: previousAttack,
                               due: elapsed + (hasFlame ? 0.22 : 0.52),
                               damage: damage * (form == "moonpierce" ? 2.5 : 1.05),
                               radius: hasFlame ? orbRadius + (form == "moonpierce" ? 18 : 3) : 23))
        }
      case "smash":
        cooldown = form == "quake" ? 2.10 : 1.85
        guard let target else { continue }
        let length = form == "quake" ? 382.0 : Double(128+level*27)
        let aim = player.distance(to:target.position) > 0.01 ? target.position : player.offset(direction.x,direction.y)
        let tip = bound(player.toward(aim,by:length),margin:2)
        launchTrail(form == "quake" ? "quake" : "smash",from:player,to:tip,
                    width:form == "quake" ? 68 : Double(15+3*level),damage:damage*(form == "quake" ? 2.4 : 1.75))
      case "lure":
        cooldown = 6.0
        decoy =
          lastRestPoint.distance(to: player) < 190 && lastRestPoint.distance(to: player) > 20
          ? lastRestPoint : player.offset(-direction.x * 48, -direction.y * 48)
        decoyUntil = elapsed + 2.5 + Double(level) * 0.24
        if let decoy {
          let count = hasFlame && form == "snare" ? 10 : hasFlame ? min(level, 5) : 1
          let spread = count == 1 ? 0.0 : Double(22 + 7 * count)
          let heading = atan2(direction.y,direction.x)
          let sites = (0..<count).map { i in
            let angle = heading + Double(i) * 2 * .pi / Double(count)
            return bound(decoy.offset(cos(angle) * spread, sin(angle) * spread), margin:16)
          }
          wisps = sites
          wispIDs = []; nextWispShot = []
          for (i,point) in sites.enumerated() {
            wispIDs?.append(nextID)
            nextWispShot?.append(elapsed+0.40+Double(i)*0.11)
            emit("lure",point,point,radius:22,life:decoyUntil-elapsed)
          }
        }
      case "sunpin", "sunset":
        cooldown = skill == "sunset" ? 3.2 : 2.45
        guard let marked = (skill == "sunset" ? nearby.min(by: { $0.id < $1.id }) : target) else {
          continue
        }
        if skill == "sunset" {
          let count = form == "corona" ? 12 : level
          let salvo = form == "corona" ? identifier() : nil
          let radius = form == "corona" ? 112.0 : Double(52+level*10)
          for i in 0..<count {
            let angle = Double(i)*2.39996
            let spread = i == 0 ? 0 : (form == "corona" ? 50+sqrt(Double(i))*35 : 36+Double(i)*10)
            let impact = bound(marked.position.offset(cos(angle)*spread,sin(angle)*spread),margin:1)
            let delay = Double(i)*(form == "corona" ? 0.064 : 0.14)
            let start = impact.offset(-70-Double(i%2)*26,-175-Double(i%3)*24)
            if i == 0 { emit("solarDrop",start,impact,radius:radius,life:0.58) }
            else { delayed.append(.init(kind:"meteorWarn",start:start,end:impact,due:elapsed+delay,damage:0,radius:radius)) }
            delayed.append(.init(kind:salvo == nil ? "sunset" : "coronaImpact",start:start,end:impact,due:elapsed+delay+0.58,
                                 damage:damage*(form == "corona" ? 0.92 : 1.35/sqrt(Double(count))),radius:radius,linkedID:salvo))
          }
          break
        }
        let radius = Double(30+20*(form == "starfall" ? max(3,level-1) : level-1))
        let lens = marked.position.offset(-18,-95)
        emit("mark",lens,marked.position,radius:radius,life:0.58)
        delayed.append(.init(kind:"sunpin",start:lens,end:marked.position,due:elapsed+0.58,
                             damage:damage*1.85,radius:radius))
        if form == "starfall" {
          let sites = lensSites(nearby,primary:marked.position)
          let showerRadius = 171.0, salvo = identifier()
          for (i,site) in sites.enumerated() {
            let localLens = site.offset(-18,-95)
            delayed.append(.init(kind:"lanceFall",start:localLens,end:site,
                                 due:elapsed+0.67+Double(i)*0.085,damage:0,radius:showerRadius))
            delayed.append(.init(kind:"sunLance",start:localLens,end:site,
                                 due:elapsed+0.87+Double(i)*0.085,damage:damage*0.81,radius:showerRadius,linkedID:salvo))
          }
        }
      case "guardblade":
        cooldown = 1.7
        guard let target, let field else { continue }
        let sweep = radiantSweep ?? 0
        var anchor = target.position
        if sweep % 2 == 1 && priority == nil {
          // 외곽의 무리도 번갈아 노린다. 보스를 발견하면 우선권을 유지한다.
          let angle = Double(sweep)*2.4
          let focus = player.offset(cos(angle)*field.width*0.26,sin(angle)*field.height*0.32)
          anchor = nearby.min { $0.position.squaredDistance(to:focus) < $1.position.squaredDistance(to:focus) }?.position ?? anchor
        }
        let cut = HaesolRadiantCut(through: anchor, in: field, rank: level, sweep: sweep)
        radiantSweep = (sweep+1)%6
        emit("guardblade", cut.start, cut.end, radius: cut.halfWidth, life: 0.40)
        for enemy in nearby where cut.touches(enemy) {
          hit(enemy.id, damage: damage * 0.78, source: player)
        }
      default: continue
      }
      applyAfterimage(target:target,damage:damage)
      nextSkill[skill] =
        elapsed + cooldown
        / (1 + Double(level - 1) * 0.075 + attackSpeedBonus)
    }
  }
  private mutating func applyAfterimage(target:HaesolEnemy?,damage:Double) {
    if let after = passives["afterimage"], walked >= 115, let target {
      walked = 0
      damageSource = "잔상 보법"
      line("afterimage",previousAttack,previousAttack.toward(target.position,by:130),
           width:11,damage:damage*0.30*Double(after))
    }
    if player.distance(to:previousAttack) > 62 { previousAttack=player }
  }
  private mutating func resonate(count: Int, at point: HaesolPoint, damage: Double) {
    guard count >= 2, let tier = passives["resonance"] else { return }
    damageSource = "공명석"
    emit("resonance", point, point, radius: 44)
    area(point, 44, damage * Double(tier) * 0.23)
  }
  private mutating func runDelayed() {
    guard !delayed.isEmpty else { return }
    let due = delayed.filter { $0.due <= elapsed }
    delayed.removeAll { $0.due <= elapsed }
    for a in due {
      damageSource = Self.damageOwner(a.traceKind ?? a.kind)
      switch a.kind {
      case "bossTell","bossImpact":
        guard let owner = a.targetID, let strike = a.bossStrike,
              enemies.contains(where:{ $0.id == owner && $0.hp > 0 }),
              let loadout = HaesolBossArsenal.loadout(speciesID:strike.speciesID) else { continue }
        let technique = strike.ultimate ? loadout.ultimate : loadout.normal
        if a.kind == "bossTell" {
          emit("bossTell",a.start,a.end,radius:a.radius,life:technique.windup,targetID:owner,bossStrike:strike)
        } else {
          emit("bossImpact",a.start,a.end,radius:a.radius,damage:a.damage,life:strike.ultimate ? 0.7 : 0.46,
               targetID:owner,bossStrike:strike)
          let distance = a.end.distance(to:player)
          if distance >= strike.innerRadius && distance < a.radius {
            hurt(a.damage,from:a.end,cause:technique.name)
          }
        }
      case "pulseRepeat":
        guard let owner = a.targetID, enemies.contains(where:{ $0.id == owner }) else { continue }
        tactics?.announce("추가 분출 · 한 번 더 피하세요",at:elapsed)
        warnEruption(at:player,radius:a.radius,delay:1.0,owner:owner)
      case "eruption":
        if let owner = a.targetID, !enemies.contains(where:{ $0.id == owner }) { continue }
        emit("eruption", a.end, a.end, radius: a.radius, life: 0.45)
        if player.distance(to: a.end) < a.radius { hurt(a.damage, from: a.end, cause: "보스 · 지면 분출") }
      case "sweptTrail": sweepTrail(a)
      case "enterLionFlank":
        launchTrail("lionFlank",from:a.start,to:a.end,width:a.radius,damage:a.damage)
      case "meteorWarn": emit("solarDrop",a.start,a.end,radius:a.radius,life:0.58)
      case "coronaImpact":
        emit("sunset",a.start,a.end,radius:a.radius,damage:a.damage,life:0.40)
        let victims = enemies.filter { $0.position.distance(to:a.end) <= a.radius+$0.radius }
        for foe in victims {
          guard let i = enemies.firstIndex(where:{ $0.id == foe.id }) else { continue }
          let hits = foe.lastMeteorSalvo == a.linkedID ? foe.meteorSalvoHits ?? 0 : 0
          guard hits < 4 else { continue }
          enemies[i].lastMeteorSalvo = a.linkedID; enemies[i].meteorSalvoHits = hits+1
          hit(foe.id,damage:a.damage,source:a.end)
        }
      case "spiralStep": continue // 이전 버전의 고정 나선 예약
      case "heatRing","chain": continue // 이전 저장의 설치물 예약 공격
      case "lionClash": continue // 이전 저장에 남은 옛 원형 공격 예약
      case "sunLance":
        emit(a.kind,a.start,a.end,radius:a.radius,damage:a.damage,life:0.40)
        guard let salvo = a.linkedID else { area(a.end,a.radius,a.damage); continue }
        let victims = enemies.filter { $0.position.distance(to:a.end) <= a.radius+$0.radius }
        for foe in victims {
          guard let i=enemies.firstIndex(where:{ $0.id == foe.id }) else { continue }
          let hits = foe.lastLensSalvo == salvo ? foe.lensSalvoHits ?? 0 : 0
          guard hits < 2 else { continue }
          enemies[i].lastLensSalvo=salvo; enemies[i].lensSalvoHits=hits+1
          hit(foe.id,damage:a.damage,source:a.end)
        }
      case "roarHit":
        let angle = atan2(a.end.y-a.start.y,a.end.x-a.start.x), dx = cos(angle), dy = sin(angle)
        let victims = enemies.filter { foe in
          let x = foe.position.x-a.start.x, y = foe.position.y-a.start.y
          let axial = x*dx+y*dy
          return axial >= 0 && hypot(x,y) <= a.radius+foe.radius && abs(x*dy-y*dx) <= axial*tan(.pi/4)+foe.radius
        }
        for foe in victims {
          if let i = enemies.firstIndex(where:{ $0.id == foe.id }) {
            let strength = foe.kind == "boss" ? 10.0 : foe.kind == "elite" ? 23.0 : 48.0
            let away = a.start.toward(foe.position,by:strength)
            enemies[i].position = walk(from:foe.position,delta:.init(x:away.x-a.start.x,y:away.y-a.start.y),radius:foe.radius)
          }
          hit(foe.id,damage:a.damage,source:a.start)
        }
        if let last = victims.last { resonate(count:victims.count,at:last.position,damage:a.damage) }
      case "quakeBurn":
        let caught = enemies.filter {
          ($0.quakeBurnUntil ?? 0) <= elapsed && $0.position.distanceToLine(a.start,a.end) <= a.radius+$0.radius
        }
        for foe in caught {
          if let i = enemies.firstIndex(where:{ $0.id == foe.id }) { enemies[i].quakeBurnUntil = elapsed+0.38 }
          hit(foe.id,damage:a.damage,source:a.start)
        }
        if (a.flightStep ?? 1) < 5 {
          var next = a; next.flightStep = (a.flightStep ?? 1)+1; next.due += 0.40; delayed.append(next)
        }
      case "snare":
        emit("snare",a.start,a.end,radius:a.radius,damage:a.damage,life:0.40)
        netImpact(a.end,radius:a.radius,damage:a.damage,stun:1.5)
      case "lanceFall":
        emit(a.kind,a.start,a.end,radius:a.radius,life:0.20)
      case "knifeImpact":
        guard let id = a.targetID, let i = enemies.firstIndex(where: { $0.id == id }) else { continue }
        let target = enemies[i]
        emit("knifeImpact", a.start, target.position, radius: target.radius, life: 0.22)
        if a.knifeForm == "pursuit" {
          enemies[i].embedded = min(8, enemies[i].embedded + 1)
        } else if a.knifeForm == "thread" && hasFlame {
          bindFlamingKnots(at: target, damage: a.damage)
        } else if let link = a.linkedID, let other = enemies.first(where: { $0.id == link }) {
          line("thread", target.position, other.position, width: 9, damage: a.damage * 0.55, stun: 0.9)
        }
        hit(id, damage: a.damage * 1.15, source: a.start)
      case "threadBurn":
        guard let id = a.targetID, let enemy = enemies.first(where: { $0.id == id }) else { continue }
        emit("threadBurn", enemy.position, enemy.position, radius: enemy.radius + 10,
             damage: a.damage, life: 0.27, targetID: id)
        hit(id, damage: a.damage, source: enemy.position)
      case "guardblade":
        // 일반 반격은 탄이 날아온 지점 하나에서 끝난다. 프리즘은 그 사이 무리를 관통한다.
        emit("guardblade",a.start,a.end,radius:a.radius,damage:a.damage)
        if let victim = enemies.min(by:{ $0.position.distance(to:a.end) < $1.position.distance(to:a.end) }),
           victim.position.distance(to:a.end) <= a.radius + victim.radius {
          hit(victim.id,damage:a.damage,source:a.start)
        }
      case "echo", "prismReturn":
        line(a.kind,a.start,a.end,width:a.radius,damage:a.damage,
             life:a.kind == "echo" && hasFlame ? 0.40 : 0.24)
      case "igniteFan", "fanPulse":
        if a.kind == "igniteFan" {
          emit("crosswind", a.start, a.end, radius: a.radius, life: 2 * HaesolFlameWave.spacing + HaesolFlameWave.travel)
          for delay in [HaesolFlameWave.spacing, 2 * HaesolFlameWave.spacing] {
            delayed.append(.init(kind: "fanPulse", start: a.start, end: a.end, due: elapsed + delay,
                                 damage: a.damage, radius: a.radius))
          }
        }
        let step = a.flightStep ?? 1
        let previous = Set(a.struck ?? [])
        let caught = enemies.filter {
          !previous.contains($0.id) && HaesolFlameWave.touches($0, from: a.start, to: a.end, step: step)
        }
        for foe in caught { hit(foe.id, damage: a.damage, source: a.start) }
        if step < HaesolFlameWave.steps {
          var next = a
          next.kind = "fanPulse"; next.flightStep = step + 1
          next.struck = (a.struck ?? []) + caught.map(\.id)
          next.due = a.due + HaesolFlameWave.travel / Double(HaesolFlameWave.steps)
          delayed.append(next)
        }
      case "streamTick":
        let age = Double(a.flightStep ?? 1)*HaesolFlameStream.interval
        let vector = HaesolPoint.zero.toward(.init(x:a.end.x-a.start.x,y:a.end.y-a.start.y),by:1)
        let ids = enemies.filter { HaesolFlameStream.touches($0,from:a.start,to:a.end,age:age) }.map(\.id)
        for id in ids {
          if let i = enemies.firstIndex(where:{ $0.id == id }) {
            let foe = enemies[i]
            let push = foe.kind == "boss" ? 1.5 : 6.0
            enemies[i].position = walk(from:foe.position,delta:.init(x:vector.x*push,y:vector.y*push),radius:foe.radius)
          }
          hit(id,damage:a.damage,source:a.start)
        }
      case "return", "splitReturn", "crosswind":
        if hasFlame { effects.removeAll { $0.kind == "crescent" && $0.to == a.start } }
        if a.kind == "crosswind" { line(a.kind, a.start, a.end, width: a.radius, damage: a.damage) }
        launchFireball("solarReturn", from: a.kind == "crosswind" ? a.end : a.start, to: player,
                       width: a.radius, damage: a.damage)
        if a.kind == "splitReturn" {
          let dx = player.x-a.start.x, dy = player.y-a.start.y, distance = max(1,hypot(dx,dy))
          for side in [-1.0,1.0] {
            let wing = bound(player.offset(-dy/distance*72*side,dx/distance*72*side),margin:6)
            launchFireball("returnWing",from:a.start,to:wing,width:12,damage:a.damage*0.30)
          }
        }
      case "solarFlight", "homingReturn":
        let step = a.flightStep ?? 1
        let end = a.kind == "homingReturn" ? player : a.end
        if a.kind == "homingReturn",let i = effects.firstIndex(where:{ $0.id == a.visualID }) { effects[i].to = end }
        let distance = a.start.distance(to:end)
        let from = a.lastPoint ?? a.start.toward(end, by: distance * Double(step - 1) / 6)
        let to = a.start.toward(end, by: distance * Double(step) / 6)
        var struck = a.struck ?? []
        let caught = enemies.filter {
          $0.position.distanceToLine(from,to) <= a.radius + $0.radius && !struck.contains($0.id)
        }
        for foe in caught {
          struck.append(foe.id)
          hit(foe.id, damage:a.damage, source:a.start)
        }
        if step < 6 {
          var next = a
          next.flightStep = step + 1
          next.struck = struck
          next.lastPoint = to
          next.due = a.due + 1.0/30
          delayed.append(next)
        }
      default:
        emit(
          a.kind, a.start, a.end, radius: a.radius, damage: a.damage,
          life: a.kind == "sun" ? 2 : 0.40)
        area(a.end, a.radius, a.damage, stun: a.kind == "sun" || a.kind == "snare" ? 1.5 : 0)
      }
    }
  }
  private mutating func support() {
    // 만남 이후 합류하는 네 동료. 멀찍이 떨어진 투사체와 보호/치유 신호도 독립적으로 보인다.
    let departed = stageID == 36 ? escortCount : 0
    let count = [3, 8, 14, 19].filter { stageID >= $0 }.count - departed
    guard count > 0, elapsed >= nextAlly else { return }
    guard let ally = HaesolCompanion(rawValue: departed + allySequence % count) else { return }
    allySequence += 1
    nextAlly = elapsed + max(5, 12 - Double(count))
    let origin = ally.feet(in: self)
    if ally == .cleric {
      hp = min(maxHP, hp + 9)
      emit(ally.skill, origin, player, radius: 52, life: ally.duration)
    } else if let target = enemies.min(by: {
      $0.position.distance(to: player) < $1.position.distance(to: player)
    }), target.position.distance(to: player) < 340 {
      if ally == .warrior {
        emit(ally.skill, origin, player, radius: 68, life: ally.duration)
        area(player, 68, 20, stun: 1.5)
        safeUntil = max(safeUntil, elapsed + 0.7)
      } else if ally == .archer {
        line(ally.skill, origin, target.position, width: 7, damage: 28, life: ally.duration)
      } else {
        emit(ally.skill, origin, target.position, radius: 60, life: ally.duration)
        area(target.position, 60, 27, stun: 0.5)
      }
    }
  }
  // 캐릭터의 기준 좌표는 발끝이다. 아이콘이 상체에 걸치거나 두 프레임 사이를 지나도 받는다.
  static func touchesPickup(_ point: HaesolPoint, from start: HaesolPoint, to end: HaesolPoint) -> Bool {
    let middle = point.distanceToLine(start.offset(0, -18), end.offset(0, -18))
    return middle <= 46 || point.distanceToLine(end, end.offset(0, -40)) <= 36
  }
  private mutating func activateTraps(from previous: HaesolPoint) {
    guard let fieldDevices else { return }
    for (index, trap) in fieldDevices.enumerated() where trap.endsAt == nil {
      guard Self.touchesPickup(trap.point, from: previous, to: player) else { continue }
      self.fieldDevices?[index].endsAt = elapsed + trap.kind.duration
      let message = trap.kind == .beacon ? "송신기 가동 · 무리가 신호 쪽으로 향해요" : "서리 덫 가동 · 얼음 위에선 적이 느려져요"
      tactics?.announce(message, at: elapsed)
    }
  }
  private mutating func collect(from previous: HaesolPoint) {
    updateFieldSupply(from: previous)
    if let stations {
      for (index, site) in stations.enumerated() where !site.spent {
        guard Self.touchesPickup(site.point, from: previous, to: player) else { continue }
        if site.kind == .firstAid && hp >= maxHP { continue }
        self.stations?[index].spent = true
        pickUp(site.kind.effect)
        let result: String
        switch site.kind {
        case .firstAid: result = "상처를 치료했어요"
        case .charge: result = "6초 동안 보호막이 켜져요"
        case .winch: result = "흩어진 결정을 끌어와요"
        }
        tactics?.announce(site.kind.label + " · " + result, at: elapsed)
        emit("relicDrop", site.point, site.point, radius: 50, life: 0.5)
        effects[effects.count-1].stationUsed = true
      }
    }
    var pickedUp = 0
    for i in drops.indices.reversed() {
      let d = drops[i].position.distance(to: player)
      if d < 24 {
        xp += drops[i].value
        pickedUp += drops[i].currencyValue
        drops.remove(at: i)
      } else if drops[i].value > 0, elapsed < (magnetUntil ?? 0) {
        drops[i].position = drops[i].position.toward(player, by: min(36, d))
      } else if d < (drops[i].currencyValue > 0 ? 62 : 130) + reachBonus {
        drops[i].position = drops[i].position.toward(player, by: min(7.8, d))
      }
    }
    if pickedUp > 0 {
      recoveredCoins = salvageCollected + pickedUp
      emit("salvage", player, player, radius: 20, life: 0.29)
    }
  }
  private mutating func updateFieldSupply(from previous: HaesolPoint) {
    for i in prizes.indices.reversed() {
      let prize = prizes[i]
      let distance = prize.position.distance(to: player)
      if Self.touchesPickup(prize.position, from: previous, to: player) {
        invasion?.prizes.remove(at: i)
        pickUp(prize.kind)
      } else {
        let point = prize.position.toward(player, by: distance < 145 ? 11 : 6)
        invasion?.prizes[i] = .init(kind: prize.kind, position: point)
      }
    }
    guard elapsed >= 20 else { return }
    let modern = invasion != nil
    if modern, let item = fieldSupply, Self.touchesPickup(item.position, from: previous, to: player) {
      fieldSupply = nil
      pickUp(item.kind)
    }
    let wave = Int((elapsed - 20) / 45)
    // 새 보급 시각이 와도 플레이어가 막 다가간 물건을 눈앞에서 바꾸지 않는다.
    if supplyWave != wave && (!modern || (fieldSupply?.position.distance(to: player) ?? .infinity) > 83) {
      let heading = atan2(direction.y, direction.x)
      for offset in [0.0, 0.5, -0.5, 1, -1, 1.5, -1.5, .pi] {
        let dx = cos(heading + offset), dy = sin(heading + offset)
        let point = player.offset(dx * 92, dy * 92)
        guard point == bound(point, margin: 22),
              (1...5).allSatisfy({ !obstructed(player.offset(dx * Double($0) * 18.4, dy * Double($0) * 18.4), radius: 14) })
        else { continue }
        let kinds: [HaesolFieldSupply.Kind] = [.heal, .haste, .freeze, .blast, .shield, .gem, .magnet, .chest]
        let kind = invasion == nil ? (wave.isMultiple(of: 2) ? HaesolFieldSupply.Kind.magnet : .chest)
          : wave < 2 ? (wave == 0 ? HaesolFieldSupply.Kind.magnet : .chest)
          : kinds[(wave - 2 + stageID + Int(random.state % 3)) % kinds.count]
        fieldSupply = .init(kind: kind, position: point)
        supplyWave = wave
        break
      }
    }
    if !modern, let item = fieldSupply, player.distance(to: item.position) < 30 {
      fieldSupply = nil
      pickUp(item.kind)
    }
  }

  private mutating func pickUp(_ kind: HaesolFieldSupply.Kind) {
    tactics?.report.pickups += 1
    invasion?.lastPrize = kind
    invasion?.lastPrizeTime = elapsed
    switch kind {
    case .stone, .vault:
      stones += 1
      if kind == .vault { recoveredCoins = salvageCollected + 10 }
      emit("relicDrop", player, player, radius: 68, life: 0.6)
    case .revive: invasion?.secondWind = true
    case .fury: invasion?.furyUntil = elapsed + 12
    case .heal: hp = min(maxHP, hp + maxHP * (revised ? 0.18 : 0.25))
    case .haste: invasion?.hasteUntil = elapsed + 8
    case .shield: invasion?.shieldUntil = elapsed + 6
    case .gem: xp += max(2, nextXP / 2)
    case .freeze:
      for i in enemies.indices where !enemies[i].major {
        enemies[i].stunnedUntil = max(enemies[i].stunnedUntil, elapsed + 3)
      }
      emit("frost", player, player, radius: 270, life: 0.65)
    case .blast:
      area(player, 218, 110 + strikeBonus)
      emit("eruption", player, player, radius: 218, life: 0.48)
    case .magnet:
      magnetUntil = elapsed + 5
      emit("fieldMagnet", player, player, radius: 46, life: 1.25)
    case .chest:
      recoveredCoins = salvageCollected + HaesolFieldSupply.chestCoins
      let restored = min(maxHP - hp, maxHP * 0.15)
      hp += restored
      emit("fieldChest", player, player, radius: 40, damage: restored, life: 1.25)
    }
  }
}

extension HaesolBattle {
  private func canAwaken(_ r: Recipe) -> Bool {
    stones > 0 && (skills[r.skill] ?? 0) >= skillCap && ((passives[r.passive] ?? 0)>0 || carriedOffers?.contains(r.result)==true)
      && awakenings[r.skill] == nil
  }
  private static let holdCard = HaesolCard(id: "hold", title: "각성석 보관", detail: "다음 레벨에 다시 선택합니다.")
  private func passiveText(_ index: Int) -> String {
    if !revised && Self.passiveIDs[index] == "brace" { return "단계마다 받는 피해가 12% 줄어듭니다." }
    return Self.passiveDescriptions[index]
  }
  private mutating func proposeCards() {
    let recipes = Self.recipes.filter(canAwaken)
    if !recipes.isEmpty {
      xpChoice = false
      cards = recipes.map {
        .init(id: "awaken." + $0.result, title: Self.skillName($0.result, hasFlame: hasFlame),
              detail: "각성 · " + (Self.skillDescription($0.result, hasFlame: hasFlame) ?? $0.detail))
      }
      cards.append(Self.holdCard)
      if postponedLevel == battleLevel { cards = [] } else { return }
    }
    guard xp >= nextXP else { return }
    xpChoice = true
    var candidates: [HaesolCard] = []
    for skill in pool {
      let level = skills[skill] ?? 0
      if level >= skillCap || (level == 0 && skills.count >= slotCount) { continue }
      guard let i = Self.skillIDs.firstIndex(of: skill) else { continue }
      candidates.append(
        .init(
          id: skill, title: Self.skillName(skill, hasFlame: hasFlame) + " " + String(level + 1) + "단계",
          detail: Self.skillDescription(skill, hasFlame: hasFlame) ?? Self.descriptions[i]))
    }
    for (i, id) in Self.passiveIDs.enumerated() {
      if stageID == 1 && (id == "brace" || id == "magnet") { continue }
      let level = passives[id] ?? 0
      if level >= passiveCap || (level == 0 && passives.count >= slotCount) { continue }
      let matches = Self.recipes.filter {
        $0.passive == id && skills[$0.skill] != nil && awakenings[$0.skill] == nil
      }
      let hint = matches.first.map { " · " + Self.skillName($0.skill, hasFlame: hasFlame)
        + " → " + Self.skillName($0.result, hasFlame: hasFlame) } ?? ""
      candidates.append(
        .init(
          id: id, title: Self.passiveNames[i] + " " + String(level + 1) + "단계",
          detail: passiveText(i) + hint))
    }
    var chosen: [HaesolCard] = []
    if let first = candidates.filter({ skills[$0.id] != nil }).max(by: {
      (skills[$0.id] ?? 0) < (skills[$1.id] ?? 0)
    }) {
      chosen.append(first)
      candidates.removeAll { $0.id == first.id }
    }
    if !passiveHintShown, (skills[starter] ?? 0) >= skillCap - 1, passives.count < slotCount,
      let partner = candidates.first(where: { card in
        Self.recipes.contains { $0.skill == starter && $0.passive == card.id }
      })
    {
      chosen.append(partner)
      candidates.removeAll { $0.id == partner.id }
      passiveHintShown = true
    }
    while chosen.count < 3 && !candidates.isEmpty {
      let index = Int(random.fraction() * Double(candidates.count))
      chosen.append(candidates.remove(at: index))
    }
    if chosen.count < 3 {
      chosen.append(.init(id: "recover", title: "현장 처치", detail: "현재 체력을 최대치의 \(revised ? 22 : 28)%만큼 회복합니다."))
    }
    if chosen.count < 3 {
      chosen.append(.init(id: "sharpen", title: "날 세우기", detail: "이 작전 동안 검과 도구의 피해가 증가합니다."))
    }
    if chosen.count < 3 {
      chosen.append(.init(id: "fortify", title: "호흡 정돈", detail: "최대 체력과 현재 체력이 12 증가합니다."))
    }
    if hp < maxHP * 0.55, !chosen.contains(where: { $0.id == "recover" }) {
      chosen[chosen.count - 1] = .init(id: "recover", title: "현장 처치", detail: "현재 체력을 최대치의 \(revised ? 22 : 28)%만큼 회복합니다.")
    }
    cards = chosen
    if tactics?.auto == true && canAutoGrow {
      choose(hp < maxHP * 0.55 ? "recover" : "sharpen")
    }
  }
  /// 대기 중인 화면이 제안한 항목만 적용한다. 중복 탭, 오래된 카드 및 종료 후 입력은 무시한다.
  public mutating func choose(_ id: String) {
    guard !paused, outcome == "playing", cards.contains(where: { $0.id == id }) else { return }
    if id == "curse.open" || id == "curse.skip" {
      if id == "curse.open" { tactics?.curseEnd = elapsed + 30 }
      cards = []
      return
    }
    if !xpChoice {
      if id == "hold" {
        postponedLevel = battleLevel
        cards = []
        return
      }
      guard let recipe = Self.recipes.first(where: { "awaken." + $0.result == id && canAwaken($0) })
      else { return }
      stones -= 1
      awakenings[recipe.skill] = recipe.result
      let title = Self.skillName(recipe.result, hasFlame: hasFlame)
      if tactics?.firstCasts == nil { tactics?.firstCasts = [:] }
      tactics?.firstCasts?[recipe.skill] = title
      carriedOffers = nil
      emit("awakening", player, player, radius: 65, life: 0.55)
    } else {
      guard xp >= nextXP else { return }
      xp -= nextXP
      battleLevel += 1
      hp = min(maxHP, hp + levelRecovery)
      if Self.skillIDs.contains(id) {
        skills[id, default: 0] += 1
      } else if Self.passiveIDs.contains(id) {
        passives[id, default: 0] += 1
      } else if id == "recover" {
        hp = min(maxHP, hp + maxHP * (revised ? 0.22 : 0.28))
      } else if id == "fortify" {
        maxHP += 12
        hp += 12
      } else if id == "sharpen" {
        powerBonus += 1
      }
      emit("level", player, player, radius: 35, life: 0.45)
    }
    cards = []
    xpChoice = false
  }
}

extension HaesolBattle {
  var collapsing: Bool { invasion != nil && targetDefeated && elapsed < duration }
  var cursed: Bool { (tactics?.curseEnd ?? 0) > elapsed }
  var announcement: String? {
    // 줍기나 단계 전환 알림이 같은 프레임에 들어와도 살아 있는 공격의 이름이 먼저 보인다.
    if let strike = effects.last(where:{ $0.kind == "bossTell" })?.bossStrike,
       let kit = HaesolBossArsenal.loadout(speciesID:strike.speciesID) {
      return strike.ultimate ? "필살기 · " + kit.ultimate.name : "보스 기술 · " + kit.normal.name
    }
    guard let tactics, elapsed < tactics.noticeUntil else { return nil }
    return tactics.notice
  }
  var rerollsLeft: Int { (duration == 900 ? 3 : 2) - (tactics?.rerolls ?? 0) }
  var canAutoGrow: Bool {
    invasion != nil && tactics != nil && xpChoice && !cards.isEmpty &&
      cards.allSatisfy { ["recover","sharpen","fortify"].contains($0.id) }
  }
  var canReroll: Bool {
    guard invasion != nil, tactics != nil, xpChoice, !paused, !cards.isEmpty, rerollsLeft > 0 else { return false }
    return remainingChoices.contains { choice in !cards.contains { $0.id == choice } }
  }
  private var remainingChoices: [String] {
    pool.filter { (skills[$0] ?? 0) < skillCap && (skills[$0] != nil || skills.count < slotCount) }
      + Self.passiveIDs.filter {
        (stageID != 1 || !["brace","magnet"].contains($0)) &&
          (passives[$0] ?? 0) < passiveCap && (passives[$0] != nil || passives.count < slotCount)
      }
  }
  mutating func setAutoGrowth(_ enabled: Bool) {
    if !enabled { tactics?.auto = false; return }
    guard canAutoGrow, !paused else { return }
    tactics?.auto = true
    choose(hp < maxHP * 0.55 ? "recover" : "sharpen")
  }
  mutating func reroll() {
    guard canReroll else { return }
    let old = cards
    let alternatives = remainingChoices.filter { id in !old.contains { $0.id == id } }
    let fresh = alternatives[Int(random.fraction() * Double(alternatives.count))]
    cards = []
    proposeCards()
    if !cards.contains(where: { $0.id == fresh }) {
      let replacement: HaesolCard
      if let i = Self.passiveIDs.firstIndex(of: fresh) {
        let hint = Self.recipes.first { $0.passive == fresh && skills[$0.skill] != nil && awakenings[$0.skill] == nil }
        replacement = .init(id:fresh,title:Self.passiveName(fresh),detail:passiveText(i) + (hint == nil ? "" : " · 연계"))
      } else {
        replacement = .init(id:fresh,title:Self.skillName(fresh,hasFlame:hasFlame),
                            detail:Self.skillDescription(fresh,hasFlame:hasFlame) ?? "")
      }
      if let i = cards.lastIndex(where: { $0.id != "recover" }) { cards[i] = replacement }
    }
    if !cards.isEmpty { tactics?.rerolls += 1 }
  }

  private mutating func advanceIncidents() {
    guard let index = tactics?.eventIndex else { return }
    if let end = tactics?.curseEnd, elapsed >= end {
      tactics?.curseEnd = nil
      recoveredCoins = salvageCollected + 12
      pickUp(.stone)
      tactics?.announce("저주 해제  ·  각성석과 수당 +12", at: elapsed)
    }
    if let id = tactics?.bountyID, elapsed >= (tactics?.bountyEnd ?? 0) {
      enemies.removeAll { $0.id == id }
      tactics?.bountyID = nil
    }
    if let site = tactics?.landmark {
      if elapsed >= site.expires {
        tactics?.landmark = nil
        if site.kind == "rift", let count = site.ambushRemainder {
          spawnRiftWave(at: site.point, count: count, kind: site.ambushKind ?? "wolf")
          tactics?.announce("균열에서 마지막 무리가 나왔어요", at: elapsed)
        }
      } else if Self.touchesPickup(site.point, from: player, to: player) || player.distance(to: site.point) <= 50 {
        tactics?.landmark = nil
        if site.kind == "rift" {
          pickUp(.shield)
          emit("riftSeal",site.point,site.point,radius:76,life:0.65)
          tactics?.announce("균열 봉쇄 · 보호막 6초", at: elapsed)
        } else if site.kind == "curse" {
          xpChoice = false
          cards = [.init(id:"curse.skip",title:"지나가기",detail:"저주 없이 계속 싸웁니다."),
                   .init(id:"curse.open",title:"상자 열기",detail:"30초간 받는 피해 +35% · 생존하면 각성석 1개와 수당 12")]
        } else {
          pickUp(site.kind == "heal" ? .heal : site.kind == "freeze" ? .freeze : .fury)
          emit("relicDrop",site.point,site.point,radius:74,life:0.7)
        }
      }
    }
    let schedule = [75,135,205,310,395,455]
    guard index < schedule.count, elapsed >= Double(schedule[index]) * duration / 600 else { return }
    tactics?.eventIndex += 1
    guard elapsed - Double(schedule[index]) * duration / 600 < 0.1 else { return }
    let heading = atan2(direction.y,direction.x)
    let angle = heading + (index.isMultiple(of:2) ? 0.42 : -0.42)
    let spot = (0..<12).map { n -> HaesolPoint in
      let turn = angle + Double(n) * 0.52
      return bound(player.offset(cos(turn)*168,sin(turn)*168),margin:24)
    }.first { !obstructed($0,radius:20) && player.distance(to:$0)>95 } ?? player
    switch index {
    case 1,4:
      guard enemies.count < Self.maximumHordeSize else { return }
      spawn("scout", crossingFrom:spot)
      tactics?.bountyID = enemies.last?.id
      tactics?.bountyEnd = elapsed + 22
      tactics?.announce("현상금  ·  황금 표식을 쫓으세요",at:elapsed)
    case 2,5:
      let count = 8 + currentChapter
      let kind = index == 2 ? "wolf" : "scout"
      tactics?.landmark = .init(kind:"rift",point:spot,expires:elapsed+9,
                                ambushRemainder: count/2, ambushKind: kind)
      tactics?.announce("옆길에 균열이 열렸어요 · 다가가서 봉쇄",at:elapsed)
      emit("riftOpen",spot,spot,radius:80,life:1.2)
      spawnRiftWave(at: spot, count: count - count/2, kind: kind)
    default:
      let type = index == 3 ? "curse" : ["heal","freeze","fury"][Int(random.state % 3)]
      let site = HaesolTactics.Landmark(kind:type,point:spot,expires:elapsed+40)
      tactics?.landmark = site
      tactics?.announce(site.label + " · " + site.hint,at:elapsed)
    }
  }
  private mutating func spawnRiftWave(at spot: HaesolPoint, count: Int, kind: String) {
    for i in 0..<count where enemies.count < Self.maximumHordeSize {
      let angle = Double(i) * 2.4
      let point = bound(spot.offset(cos(angle)*30,sin(angle)*30),margin:20)
      if !obstructed(point,radius:12) { spawn(kind,crossingFrom:point) }
    }
  }
}
