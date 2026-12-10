import Foundation

struct HaesolRunReport: Codable {
  var dealt: [String: Double] = [:]
  var taken = 0.0
  var lastHit = ""
  var elites = 0, midbosses = 0, pickups = 0, level = 1, forms = 0
  var bossSeconds: Double?
  var kills = 0, seconds = 0.0
  var total: Double { dealt.values.reduce(0,+) }
  var ranking: [String] {
    dealt.keys.sorted { (dealt[$0]!, $0) > (dealt[$1]!, $1) }
  }
  var advice: String {
    if lastHit.contains("분출") { return "붉은 원이 보이면 중심에서 벗어나세요. 폭발 직전까지 따라오지 않아요." }
    if lastHit.contains("돌진") { return "돌진 예고가 보이면 진행 방향과 직각으로 피하세요." }
    if forms == 0 { return "기술을 끝까지 강화하고 짝이 되는 보조술과 각성석을 모아 보세요." }
    return "포위되기 전에 적이 적은 쪽으로 크게 원을 그려 보세요."
  }
  static func clock(_ s: Double) -> String { String(format: "%02d:%02d", Int(s)/60,Int(s)%60) }
}

struct HaesolStageHistory: Codable {
  var last: HaesolRunReport
  var prior: HaesolRunReport?
  var kills: Int
  var damage: Double
  var survival: Double
  var fastestBoss: Double?
  var leastTakenOnWin: Double?

  init(_ run: HaesolRunReport, won: Bool, previous: Self?) {
    last = run
    prior = previous?.last
    kills = max(previous?.kills ?? 0,run.kills)
    damage = max(previous?.damage ?? 0,run.total)
    survival = max(previous?.survival ?? 0,run.seconds)
    fastestBoss = [previous?.fastestBoss,run.bossSeconds].compactMap { $0 }.min()
    leastTakenOnWin = [previous?.leastTakenOnWin,won ? run.taken : nil].compactMap { $0 }.min()
  }
}

struct HaesolTactics: Codable {
  struct Landmark: Codable {
    let kind: String
    let point: HaesolPoint
    let expires: Double
    var ambushRemainder: Int?
    var ambushKind: String?
    var hint: String {
      switch kind {
      case "curse": return "다가가서 상자 조사"
      case "rift": return "다가가서 봉쇄"
      case "heal": return "다가가면 체력 회복"
      case "freeze": return "다가가면 적 빙결"
      default: return "다가가면 공격 가속"
      }
    }
    var label: String {
      switch kind {
      case "curse": return "저주 상자"
      case "rift": return "돌발 게이트"
      case "heal": return "생명의 제단"
      case "freeze": return "서리 제단"
      default: return "격노의 제단"
      }
    }
  }
  var report = HaesolRunReport()
  var rerolls = 0, auto = false
  var landmark: Landmark?
  var eventIndex = 0
  var curseEnd: Double?
  var bountyID: Int?
  var bountyEnd = 0.0
  var bossStart: Double?
  var firstCasts: [String: String]?
  var notice = "", noticeUntil = 0.0
  mutating func announce(_ text: String, at time: Double) {
    notice = text
    noticeUntil = time + 2.2
  }
}

extension HaesolBattle {
  var runReport: HaesolRunReport? {
    guard var result = tactics?.report else { return nil }
    result.dealt = Dictionary(result.dealt.map { (labelForDamage($0.key), $0.value) }, uniquingKeysWith: +)
    result.kills = kills
    result.seconds = elapsed
    result.level = battleLevel
    result.forms = awakenings.count
    return result
  }

  static func damageOwner(_ id: String) -> String {
    switch id {
    case "sun": return "해오름"
    case "coronaImpact", "solarDrop": return "sunset"
    case "roarHit", "enterLionFlank": return "stake"
    case "quakeBurn": return "smash"
    case "igniteFan", "fanPulse", "streamTick", "return", "splitReturn", "solarFlight", "homingReturn": return "crescent"
    case "threadBurn": return "knife"
    case "wispImpact", "snare": return "lure"
    case "afterimage", "resonance": return passiveName(id)
    default: return HaesolSkillEffect(event: id, skills: [:], awakenings: [:])?.skill ?? id
    }
  }

  func labelForDamage(_ id: String) -> String {
    if Self.skillIDs.contains(id) { return Self.skillName(awakenings[id] ?? id, hasFlame: hasFlame) }
    return id
  }
}
