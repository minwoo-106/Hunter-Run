import Foundation

/// 위치·반지름·타격 시각을 전투 판정과 화면 예고가 함께 사용한다. delay는 시전 시작 기준이다.
public struct HaesolBossBlast {
  public let center: HaesolPoint
  public let radius, innerRadius, delay: Double
}

/// along은 보스(0)와 조준 시점의 해솔(1) 사이의 위치다. 전후·좌우 오프셋은 그 전투 축 기준이다.
private struct BossFootprint {
  let forward, side, radius, beat, along, inner: Double
  init(_ forward: Double, _ side: Double, _ radius: Double, _ beat: Double = 0,
       along: Double = 1, inner: Double = 0) {
    self.forward = forward
    self.side = side
    self.radius = radius
    self.beat = beat
    self.along = along
    self.inner = inner
  }
}

public struct HaesolBossTechnique {
  public let name: String
  public let windup, recovery, damage: Double
  private let footprints: [BossFootprint]

  fileprivate init(_ name: String, _ windup: Double, _ recovery: Double, _ damage: Double,
                   _ footprints: [BossFootprint]) {
    self.name = name
    self.windup = windup
    self.recovery = recovery
    self.damage = damage
    self.footprints = footprints
  }

  public func blasts(origin: HaesolPoint, target: HaesolPoint) -> [HaesolBossBlast] {
    let dx = target.x - origin.x, dy = target.y - origin.y
    let length = hypot(dx,dy)
    let x = length > 0.001 ? dx/length : 1
    let y = length > 0.001 ? dy/length : 0
    return footprints.map { b in
      let center = origin.offset(dx*b.along + x*b.forward - y*b.side,
                                 dy*b.along + y*b.forward + x*b.side)
      return HaesolBossBlast(center:center, radius:b.radius, innerRadius:b.inner, delay:windup+b.beat)
    }
  }
}

public struct HaesolBossLoadout {
  public let speciesID: Int
  public let normal, ultimate: HaesolBossTechnique

  fileprivate init(_ speciesID: Int, _ normal: HaesolBossTechnique, _ ultimate: HaesolBossTechnique) {
    self.speciesID = speciesID
    self.normal = normal
    self.ultimate = ultimate
  }
}

public enum HaesolBossArsenal {
  public static func loadout(speciesID: Int?) -> HaesolBossLoadout? {
    speciesID.flatMap { catalog[$0] }
  }

  // 종마다 배치와 박자를 개별 작곡한다. 비슷한 소재라도 고리, 협공, 연쇄의 빈틈이 서로 다르다.
  private static let catalog: [Int:HaesolBossLoadout] = {
    let rosters = forestAndGateBosses + chapterChampions + rareBosses + veteranMidbosses
    return Dictionary(uniqueKeysWithValues: rosters.map { ($0.speciesID,$0) })
  }()

  private static let forestAndGateBosses: [HaesolBossLoadout] = [
    // 앞발 두 번 뒤, 돋아나는 가시가 사냥감 주변으로 말려 들어온다.
    .init(15,
      .init("앞발 후려치기",0.95,0.85,9,[.init(-12,-21,38),.init(10,25,39,0.27)]),
      .init("가시숲 몰이",1.35,1.4,14,[.init(-74,-67,49),.init(-74,67,49),.init(-21,-48,43,0.33),
                                .init(-21,48,43,0.33),.init(34,0,53,0.72)])),
    // 맞물리는 톱니 사이를 벗어난 뒤, 큰 태엽의 중심에 들어가는 역박.
    .init(31,
      .init("맞물린 톱니",1,0.9,9,[.init(0,-28,39),.init(0,38,42,0.24)]),
      .init("열두 시의 종",1.45,1.5,15,[.init(0,0,57),.init(0,-90,39,0.32),
                                .init(0,90,39,0.32),.init(0,0,139,0.88,inner:69)])),
    .init(47,
      .init("역류",0.95,0.9,10,[.init(62,0,45),.init(0,0,50,0.32),.init(-62,0,45,0.60)]),
      .init("소용돌이의 눈",1.4,1.4,15,[.init(0,0,142,inner:81),.init(0,0,95,0.54,inner:44),
                               .init(0,0,40,1.00)])),
    .init(63,
      .init("주춧돌 떨구기",1.03,1.1,11,[.init(0,0,61),.init(-48,50,31,0.36)]),
      .init("사구의 행진",1.4,1.6,16,[.init(-62,-66,53),.init(-62,42,53),
                              .init(0,-23,48,0.43),.init(0,90,48,0.43),.init(74,-74,55,0.87),
                              .init(74,36,55,0.87)])),
    .init(79,
      .init("틈새 물기",0.9,0.9,10,[.init(-48,-38,38),.init(0,0,44,0.26)]),
      .init("뒤집힌 균열",1.38,1.45,16,[.init(-57,-63,49),.init(57,63,49),.init(0,0,52,0.40),
                                .init(-57,63,49,0.84),.init(57,-63,49,0.84)])),
    .init(95,
      .init("용암 숨구멍",1.05,1,11,[.init(0,0,49),.init(0,0,78,0.48,inner:42)]),
      .init("분화구 붕괴",1.48,1.6,17,[.init(0,0,133,inner:76),.init(-25,-22,50,0.55),
                               .init(28,21,53,0.83),.init(0,0,89,1.20)]))
  ]

  private static let chapterChampions: [HaesolBossLoadout] = [
    .init(96,
      .init("두 뿔 받기",0.9,0.85,9,[.init(-25,-19,29),.init(-25,19,29),.init(23,0,35,0.28)]),
      .init("왕의 사냥길",1.26,1.35,14,[.init(0,0,45,along:0.45),.init(0,0,51,0.20,along:0.72),
                                .init(0,0,57,0.40),.init(73,0,61,0.66)])),
    .init(97,
      .init("철문 압착",1.04,1.1,11,[.init(0,-52,38),.init(0,52,38),.init(0,0,42,0.46)]),
      .init("성벽 일제 사격",1.42,1.6,16,[.init(0,-100,45),.init(0,0,45),.init(0,100,45),
                                .init(75,-50,46,0.65),.init(75,50,46,0.65)])),
    .init(98,
      .init("얼음 송곳니",0.92,0.85,10,[.init(6,-30,38),.init(6,30,38)]),
      .init("얼음턱 덮치기",1.34,1.4,15,[.init(-45,-78,55),.init(45,78,55),
                                 .init(-20,-34,43,0.37),.init(20,34,43,0.37),.init(0,0,57,0.72)])),
    .init(99,
      .init("모래갈퀴",0.96,0.9,10,[.init(-16,-54,30),.init(0,0,36,0.16),.init(16,54,30,0.32)]),
      .init("모래폭풍의 눈",1.46,1.5,16,[.init(-35,0,115,inner:55),.init(45,0,112,0.78,inner:57)])),
    .init(100,
      .init("날개가루 흩뿌리기",1.06,0.95,10,[.init(0,-52,35),.init(-12,0,40,0.25),.init(44,36,36,0.46)]),
      .init("한밤의 날갯짓",1.40,1.45,15,[.init(-56,-64,51),.init(-56,64,51),.init(18,-86,55,0.38),
                                .init(18,86,55,0.38),.init(52,0,45,0.82),.init(-40,0,45,1.08)])),
    .init(101,
      .init("불발굽",0.98,1.05,11,[.init(0,0,49),.init(52,-24,39,0.34)]),
      .init("불바다 질주",1.36,1.55,17,[.init(-80,-46,44),.init(-26,-13,49,0.19),.init(25,22,52,0.38),
                                .init(78,56,57,0.57),.init(-22,0,102,1.10,inner:52)]))
  ]

  private static let rareBosses: [HaesolBossLoadout] = [
    .init(102,
      .init("독니 세 쌍",1,0.85,9,[.init(-21,-37,32),.init(9,0,35,0.18),.init(-21,37,32,0.36)]),
      .init("황금 독늪",1.40,1.4,14,[.init(0,0,63),.init(39,-71,52,0.53),
                               .init(39,71,52,0.53),.init(-79,0,58,0.90)])),
    .init(103,
      .init("비취 낙인",1.10,1,10,[.init(0,0,51),.init(29,0,37,0.37)]),
      .init("옥좌의 네 기둥",1.48,1.5,16,[.init(-59,-59,42),.init(-59,59,42),.init(59,59,42),
                               .init(59,-59,42),.init(0,0,61,0.85)])),
    .init(104,
      .init("서리깃 세례",0.93,0.9,10,[.init(-39,45,31),.init(0,0,34,0.15),.init(39,-45,31,0.30)]),
      .init("흰 날개의 귀환",1.30,1.45,15,[.init(51,-78,43),.init(51,78,43),.init(7,-44,42,0.30),
                                .init(7,44,42,0.30),.init(-43,0,54,0.62),.init(7,0,76,1.10,inner:43)])),
    .init(105,
      .init("사행 독침",0.90,0.85,10,[.init(-40,-25,33),.init(0,0,34,0.18),.init(45,-24,36,0.36)]),
      .init("똬리 죄기",1.36,1.45,15,[.init(24,0,130,inner:77),.init(0,0,96,0.49,inner:57),
                                .init(-28,0,68,0.94,inner:37)])),
    .init(106,
      .init("검은 해",1.08,1,11,[.init(0,0,82,inner:37)]),
      .init("개기일식",1.54,1.65,17,[.init(0,0,48),.init(0,0,93,0.46,inner:52),
                              .init(0,0,151,0.89,inner:95)])),
    .init(107,
      .init("불비늘 털기",0.97,0.92,11,[.init(-34,0,43),.init(32,-37,38,0.29),.init(32,37,38,0.29)]),
      .init("이무기의 승천",1.42,1.6,16,[.init(-70,0,46),.init(-29,-63,47,0.20),
                                .init(45,-42,49,0.40),.init(60,35,50,0.60),.init(-17,54,52,0.80),
                                .init(0,0,60,1.10)]))
  ]

  private static let veteranMidbosses: [HaesolBossLoadout] = [
    .init(108,
      .init("뿌리 걸기",1.05,0.95,9,[.init(-30,-35,35),.init(0,0,42,0.28),.init(42,16,32,0.53)]),
      .init("천 년의 나이테",1.46,1.55,14,[.init(0,0,72,along:0.65,inner:34),
                                .init(0,0,124,0.56,along:0.65,inner:77),.init(0,0,173,0.99,along:0.65,inner:128)])),
    .init(109,
      .init("파도 채찍",0.96,0.87,10,[.init(0,57,40),.init(9,0,44,0.26),.init(0,-57,40,0.52)]),
      .init("해룡의 폭풍벽",1.38,1.5,15,[.init(-44,-85,51),.init(0,0,54,0.25),.init(44,85,51,0.50),
                                .init(71,-57,48,0.91),.init(-71,57,48,0.91)])),
    .init(110,
      .init("그림자 내려치기",0.93,0.87,10,[.init(-35,0,37),.init(17,0,44,0.23)]),
      .init("그림자 협공",1.32,1.46,15,[.init(-66,-42,41),.init(-18,-10,45,0.19),
                                .init(43,29,48,0.38),.init(65,-49,41,0.75),.init(16,-9,45,0.94),
                                .init(-46,36,48,1.13)])),
    .init(111,
      .init("심해 물거품",1.04,1,10,[.init(-21,13,44),.init(39,-20,46,0.42)]),
      .init("해구가 열리는 밤",1.48,1.6,16,[.init(0,-79,60),.init(0,79,60),.init(-53,0,45,0.47),
                                .init(48,0,53,0.74),.init(0,0,97,1.13,inner:49)]))
  ]
}
