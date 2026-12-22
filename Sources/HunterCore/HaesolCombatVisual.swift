import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// 입력 기준점은 손끝을 따라가되 화면 속 받침은 왼쪽 아래의 작은 타원 안에서만 움직인다.
struct HaesolThumbPad {
  let size: CGSize
  var diameter: CGFloat { min(164, min(size.width, size.height) * 0.78) }
  var travel: CGFloat { diameter * 0.29 }
  func center(for reference: CGPoint?) -> CGPoint {
    let rx = min(30, max(0, size.width - diameter - 8) / 2)
    let ry = min(24, max(0, size.height - diameter - 8) / 2)
    let home = CGPoint(x: diameter/2 + rx + min(8, rx), y: size.height - diameter/2 - ry - min(8, ry))
    guard let reference, rx > 0, ry > 0 else { return home }
    let dx = reference.x - home.x, dy = reference.y - home.y
    let scale = max(1, hypot(dx/rx, dy/ry))
    return CGPoint(x: home.x + dx/scale, y: home.y + dy/scale)
  }

  func track(from base: CGPoint, to point: CGPoint) -> (reference: CGPoint, knob: CGSize, axis: CGPoint) {
    let dx = point.x - base.x, dy = point.y - base.y
    let length = hypot(dx,dy)
    let extra = max(0,length - travel) / max(1,length)
    let reference = CGPoint(x: base.x + dx*extra, y: base.y + dy*extra)
    let scale = min(1,max(0,(length-5)/max(1,travel-5))) / max(1,length)
    let axis = CGPoint(x: dx*scale, y: dy*scale)
    return (reference, CGSize(width: axis.x*travel, height: axis.y*travel), axis)
  }
}

/// 적이 실제로 겨냥한 선분 내부에만 화살촉을 놓는다. 표적 바로 앞은 비워 둔다.
public struct HaesolWarningPath {
  public let source, target: HaesolPoint
  public let angle: Double
  public let markerCount: Int

  public init(source: HaesolPoint, target: HaesolPoint) {
    self.source = source
    self.target = target
    let distance = source.distance(to: target)
    angle = atan2(target.y - source.y, target.x - source.x)
    markerCount = min(9, max(0, Int((distance - 8) / 32)))
  }

  public func marker(at index: Int) -> HaesolPoint {
    let fraction = Double(index + 1) / Double(markerCount + 1)
    return source.offset((target.x - source.x) * fraction, (target.y - source.y) * fraction)
  }

  public func intersects(_ viewport: CGRect) -> Bool {
    // 선분이 수평·수직이거나 길이가 0이어도 끝의 조준 표시는 보일 수 있다.
    let bounds = CGRect(x: min(source.x, target.x), y: min(source.y, target.y),
                        width: abs(target.x - source.x), height: abs(target.y - source.y))
    return viewport.intersects(bounds.insetBy(dx: -14, dy: -14))
  }
}

/// 돌진 준비 시간에만 보이는 지면 먼지. 사격은 시전자 손의 빛과 실제 탄환으로 알린다.
struct HaesolRushWarning {
  let center: HaesolPoint
  let length, width, angle, opacity: Double

  init?(enemy: HaesolEnemy, time: Double, reduced: Bool, terrain: [HaesolTerrain] = []) {
    guard enemy.kind != "mage", enemy.stunnedUntil <= time else { return nil }
    let target: HaesolPoint
    let remaining, windup: Double
    if let pack = enemy.packRush {
      target = pack.target
      remaining = pack.starts - time
      windup = 0.95
    } else {
      guard let aim = enemy.warningTarget, enemy.chargeUntil == 0 else { return nil }
      target = aim
      remaining = enemy.attackAt - time
      windup = enemy.kind == "boss" ? 1.05 : 0.72
    }
    guard remaining > 0 else { return nil }
    let start = enemy.position
    let stop = terrain.lazy.filter(\.closed).compactMap {
      $0.firstIntersection(from:start, to:target, margin:enemy.radius * 0.72)
    }.min() ?? 1
    length = start.distance(to:target) * stop
    guard length > 1 else { return nil }
    angle = atan2(target.y-start.y,target.x-start.x)
    center = start.offset((target.x-start.x)*stop/2,(target.y-start.y)*stop/2)
    width = (enemy.radius + 13) * 2
    let progress = max(0, min(1, 1-remaining/windup))
    opacity = reduced ? 0.69 : 0.46 + 0.36*progress
  }

  func intersects(_ viewport: CGRect) -> Bool {
    let w = abs(cos(angle))*length + abs(sin(angle))*width
    let h = abs(sin(angle))*length + abs(cos(angle))*width
    return viewport.intersects(CGRect(x:center.x-w/2,y:center.y-h/2,width:w,height:h))
  }
}

/// 셀 좌표와 크기는 전장 기준, 회전은 화면의 시계 방향이다.
public struct HaesolCombatStamp: Codable {
  public static let impactFieldSheet = 76
  public static let combatCueSheet = 77
  public let sheet, frame: Int
  public let x, y, width, height, angle, opacity: Double
  public var whiteHeat: Bool? = nil
  public var mirrored: Bool? = nil
  public var foreground: Bool? = nil
}

extension HaesolCombatStamp {
  /// 장치 원화와 함께 구운 4×2 시트. 한 셀이 독립된 원화이고 시계는 위치·크기·잔광을 움직인다.
  static func impactField(_ cell: Int, at point: HaesolPoint, width: Double, height: Double,
                          angle: Double = 0, opacity: Double = 1) -> Self {
    .init(sheet: impactFieldSheet, frame: cell, x: point.x, y: point.y, width: width, height: height,
          angle: angle, opacity: opacity, foreground: true)
  }

  static func cue(_ cell:Int, at p:HaesolPoint, width:Double, height:Double,
                  angle:Double = 0, opacity:Double = 1) -> Self {
    .init(sheet:combatCueSheet,frame:cell,x:p.x,y:p.y,width:width,height:height,
          angle:angle,opacity:opacity)
  }
}

/// 사건의 현재 시각만으로 같은 그림을 복원한다. 피해 판정이나 전투 시계는 건드리지 않는다.
public struct HaesolCombatVisual {
  private enum Art: Int { case slash, spark, fire, bolt, blast, crystal, moonBlade, stone, flameEdge, fireOrb, jet, sunCore, eruption, amber, dagger, hotMetal, knot, flameWave, groundEruption, steelDraw, knifeBreak, returnOrb, prism, vortex, wisp, fissure, fuse, lance, aegis, binding, stream, sunCut, spiral, sunKnife, sundial, moltenOrb, fault, furnace, lens, meteor, heatwave, hotGround, tornado, lion, roaringLion, maneWave, fieldFireA, fieldFireB, sunlight, solarCrown, wardShield, shieldShock, jadeArrow, jadeBurst, amethystComet, amethystBurst, lifePetals, lifeCrown }
  private enum Motion {
    case growth, escort, hostileBolt, bossTechnique
    case swordWave, cut, flyingBlade, orbit, link, impact, pillar, sigil, fireball, fan, omen, contact, pickup, splinter, rollingSun, wispShot, lionRun, roar, clash, quakeBed
    case support(HaesolCompanion, hand: HaesolPoint)
  }
  private let motion: Motion
  private var event: HaesolHit
  private let rank: Int
  private let form: String?

  public init?(event: HaesolHit, technique: HaesolSkillEffect?) {
    switch event.kind {
    case "bossTell","bossImpact": motion = .bossTechnique
    case "level": motion = .growth
    case "escort": motion = .escort
    case "hostileBolt": motion = .hostileBolt
    case "draw", "echo", "duel", "afterimage": motion = .cut
    case "scabbard", "breakout": motion = .swordWave
    case "crosswind": motion = .fan
    case "splitKnife": motion = .splinter
    case "worldRoll": motion = .rollingSun
    case "spiralBurn": motion = .cut
    case "lionCharge", "lionFlank": motion = .lionRun
    case "lionRoar": motion = .roar
    case "lionClash": motion = .clash
    case "quakeBed": motion = .quakeBed
    case "wispBolt": motion = .wispShot
    case "mark", "solarDrop", "resonance": motion = .omen
    case "crescent", "solarReturn", "returnWing","prismReturn", "guardblade": motion = .flyingBlade
    case "orbit", "twin", "ripple": motion = .orbit
    case "thread": motion = .link
    case "smash", "quake", "slam", "pursuit", "snare", "lureBurst", "wispImpact", "threadBurn": motion = .impact
    case "sunpin", "sunset", "sunLance", "lanceFall": motion = .pillar
    case "lure": motion = .sigil
    case "shot": motion = .fireball
    case "salvage": motion = .pickup
    case "knifeImpact", "hit", "hurt", "kill", "break": motion = .contact
    default:
      guard let role = HaesolCompanion(skill:event.kind) else { return nil }
      motion = .support(role, hand:role.weapon(from:event.from,toward:event.to))
    }
    self.event = event
    rank = technique?.rank ?? 1
    form = technique?.awakening
  }

  public mutating func updatePath(from:HaesolPoint,to:HaesolPoint) {
    event.from = from
    event.to = to
  }

  /// 위협 표식은 적의 실제 예열·돌진 시계에 종속된다. 정지 화면에서도 같은 표식이 복원된다.
  static func enemyCues(_ enemy:HaesolEnemy, time:Double, reduced:Bool) -> [HaesolCombatStamp] {
    guard enemy.stunnedUntil <= time else { return [] }
    let p = enemy.position
    if let rush = enemy.packRush, time < rush.ends {
      let a = atan2(rush.target.y-p.y,rush.target.x-p.x)
      if time < rush.starts {
        let push = reduced ? 0.65 : max(0,1-(rush.starts-time)/0.85)
        let size = 13+11*push
        let tell = p.offset(cos(a)*(enemy.radius+9),sin(a)*(enemy.radius+9))
        return [.cue(6,at:tell,width:size*1.25,height:size,angle:a,opacity:0.60+0.38*push)]
      }
      let pulse = reduced ? 0.5 : (1-cos((time-rush.starts)*18))*0.5
      let tail = p.offset(-cos(a)*(enemy.radius+13),-sin(a)*(enemy.radius+13))
      let width = 36 + pulse*12
      return [.cue(6,at:tail,width:width,height:width*0.65,angle:a,opacity:0.77)]
    }
    if let target = enemy.bossCastTarget ?? (enemy.kind == "mage" ? enemy.warningTarget : nil) {
      let a = atan2(target.y-p.y,target.x-p.x)
      let boss = enemy.bossCastTarget != nil
      let glow = reduced ? 0.72 : max(0,min(1,1-(enemy.attackAt-time)/(boss ? 0.95 : 0.75)))
      let width = (23+16*glow) * (boss ? 1.6 : 1)
      return [.cue(7,at:p.offset(10*cos(a),-13+8*sin(a)),width:width,height:width,
                   angle:reduced ? 0 : glow*0.42,opacity:0.62+0.38*glow)]
    }
    return []
  }

  public func sample(progress: Double, reduced: Bool) -> [HaesolCombatStamp] {
    let t = min(1, max(0, progress))
    guard t < 1 else { return [] }
    let direction = atan2(event.to.y - event.from.y, event.to.x - event.from.x)
    let kind = event.kind, r = max(6, event.radius)
    let strength = 1 + 0.10 * Double(rank - 1)
    let start = event.from, end = event.to
    let turn = reduced ? 0 : t
    let power = rank >= 3 || form != nil
    let flame = event.flame ?? true
    var stamps: [HaesolCombatStamp] = []
    func along(_ fraction: Double, height: Double = 20) -> HaesolPoint {
      start.offset((end.x - start.x) * fraction, (end.y - start.y) * fraction - height)
    }
    // 작화의 발이나 입을 실제 사건의 좌표에 고정한다. 회전과 좌우 반전도 같은 기준이다.
    func center(of anchor: HaesolPoint, u: Double, v: Double, width: Double, height: Double,
                tilt: Double = 0, mirrored: Bool = false) -> HaesolPoint {
      let x = (0.5-u)*width*(mirrored ? -1 : 1), y = (0.5-v)*height
      return anchor.offset(x*cos(tilt)-y*sin(tilt),x*sin(tilt)+y*cos(tilt))
    }
    func paint(_ art: Art, _ point: HaesolPoint, _ size: Double, at phase: Double,
               tilt: Double = 0, aspect: Double = 1, opacity: Double = 1, whiteHeat: Bool? = nil,
               mirrored: Bool? = nil, foreground: Bool? = nil) {
      guard phase >= 0, phase < 1 else { return }
      let frames = art.rawValue >= Art.sunCut.rawValue ? 4 : (art.rawValue >= Art.flameWave.rawValue ? 5 : 6)
      let frame = art == .sunlight || art == .solarCrown ? 0 : (reduced ? 2 : min(frames - 1, Int(phase * Double(frames))))
      let fade = min(1, (1 - phase) * (reduced ? 2 : 6))
      stamps.append(.init(sheet: art.rawValue, frame: frame, x: point.x, y: point.y,
                          width: size, height: size * aspect, angle: tilt,
                          opacity: opacity * fade * (reduced ? 0.74 : 1), whiteHeat: whiteHeat,
                          mirrored: mirrored, foreground: foreground))
    }
    // 한 번의 타격 안에서 앞쪽은 빠르게 뻗고 뒤쪽은 늦게 걷힌다.
    let rush = 1 - pow(1 - min(1, t / 0.43), 2)
    let decay = min(1, (1-t)*2.6)
    func wake(_ art: Art, behind point: HaesolPoint, length: Double, breadth: Double, phase: Double) {
      let mid = point.offset(-cos(direction)*length*0.55, -sin(direction)*length*0.55)
      paint(art, mid, length, at:phase, tilt:direction, aspect:breadth/length, opacity:0.82*decay)
    }
    func focusLens(at phase: Double, opacity: Double) {
      // 렌즈 그림의 아래쪽 초점만 표적에 고정한다. 지면 표시는 실제 판정 지름을 유지한다.
      let width = 3*r
      let height = 96 + 1.15*r
      let tilt = start.distance(to:end) > 1 ? direction - .pi/2 : 0
      let point = center(of:end,u:0.5,v:0.90,width:width,height:height,tilt:tilt)
      paint(.lens,point,width,at:phase,tilt:tilt,aspect:height/width,opacity:opacity)
    }
    switch motion {
    case .bossTechnique:
      return HaesolBossVisual.sample(event:event,progress:t,reduced:reduced)
    case .growth:
      let core = end.offset(0,-27)
      if !reduced {
        let angles = [-2.86,-2.04,-1.28,-0.50,0.28,1.20,2.05]
        for (i,a) in angles.enumerated() {
          let u = min(1,max(0,(t-Double(i%3)*0.04)/0.84))
          guard u > 0 && u < 1 else { continue }
          // 파편이 바깥으로 튄 뒤 몸 쪽으로 휜다. 지면으로 떨어지는 단계와 흡수가 구분된다.
          let lift = sin(.pi*u), reach = 16*(1-u) + (39 + Double(i%3)*7)*lift
          let p = core.offset(cos(a)*reach,16*(1-u) + sin(a)*reach*0.72 - 34*lift)
          let size = 10 + 25*lift
          stamps.append(.cue(2,at:p,width:size,height:size*1.15,angle:a+u*0.85,opacity:0.40+0.60*lift))
        }
      }
      let glow = reduced ? 0.72 : 0.27+0.73*exp(-pow((t-0.73)/0.17,2))
      stamps.append(.cue(3,at:core,width:44+28*glow,height:44+28*glow,opacity:glow*decay))
    case .escort:
      let size = reduced ? 61 : 48+17*sin(.pi*t)
      let up = reduced ? 0 : 8*sin(.pi*t)
      let p = end.offset(0,-31-up)
      if !reduced {
        stamps.append(.cue(4,at:p.offset(0,4),width:size*(1.05+0.24*t),height:size*(1.05+0.24*t),
                           opacity:0.32*decay))
      }
      stamps.append(.cue(4,at:p,width:size,height:size,opacity:decay))
    case .hostileBolt:
      let point = along(t,height:0)
      if !reduced && t > 0.05 {
        let separation = min(15,start.distance(to:end)*t*0.5)
        let wake = point.offset(-cos(direction)*separation,-sin(direction)*separation)
        stamps.append(.cue(5,at:wake,width:34,height:18,angle:direction,opacity:0.36))
      }
      stamps.append(.cue(5,at:point,width:37,height:26,angle:direction))
    case .swordWave:
      let front = along(t, height: 12)
      let open = reduced ? 1 : 0.6 + 0.4 * sin(min(1, t / 0.16) * .pi/2)
      let bladeHeight = (42 + 2.15*r) * open
      let bladeWidth = bladeHeight * (kind == "breakout" ? 1.48 : 1.24)
      let blade = center(of:front,u:0.81,v:0.50,width:bladeWidth,height:bladeHeight,tilt:direction)
      let fade = min(1, (1-t)*9)
      if !reduced {
        // 잔류 기류는 이미 검기가 지나온 거리 안에서만 뒤로 길어진다.
        let wakeLength = min(start.distance(to:end)*t, bladeWidth*1.30)
        if wakeLength > 2 {
          let wakeCenter = front.offset(-cos(direction)*wakeLength*0.53,-sin(direction)*wakeLength*0.53)
          stamps.append(.init(sheet:HaesolSolarSheet.iceTail.rawValue,frame:min(11,Int(t*12)),
                              x:wakeCenter.x,y:wakeCenter.y,width:wakeLength,height:bladeHeight*0.64,
                              angle:direction,opacity:0.82*fade,foreground:true))
        }
        if t < 0.25 {
          let kick = t/0.25
          let size = bladeHeight*(0.48+0.44*kick)
          stamps.append(.impactField(1, at:start.offset(0,-12), width:size,height:size*0.84,
                                     angle:direction,opacity:0.80*(1-kick)))
        }
      }
      stamps.append(.impactField(0,at:blade,width:bladeWidth,height:bladeHeight,angle:direction,opacity:fade))
    case .support(let role, let hand):
      let target = role == .archer ? end.offset(0,-20) : end
      let dx = target.x-hand.x, dy = target.y-hand.y
      let bearing = atan2(dy,dx), distance = hypot(dx,dy)
      let decay = min(1,(1-t)*4)
      // 체력은 시전 순간 바뀐다. 작은 접촉점을 즉시 표시하고 주동작이 닿으면 전체 그림을 연다.
      switch role {
      case .warrior:
        let slam = min(1,t/0.16)
        let size = reduced ? 2*r : 2*r*(0.32+0.68*sin(.pi*slam/2))
        paint(.shieldShock,target,size,at:t,aspect:0.86,opacity:(reduced ? 0.80 : 0.40+0.50*slam)*decay)
        if !reduced {
          let brace = sin(.pi*min(1,t/0.58))
          let facing = target.x >= start.x ? 1.0 : -1.0
          paint(.wardShield,hand.offset(5*facing*brace,-2*brace),60,at:min(0.92,t*1.33),
                tilt:-facing*0.10*brace,aspect:1.08,opacity:decay,foreground:true)
        }
      case .archer:
        let arrival = 0.28
        let contact = min(1,t/arrival)
        let burst = max(0,(t-arrival)/(1-arrival))
        paint(.jadeBurst,target,reduced ? 42 : 18+30*contact,at:burst,tilt:bearing,
              opacity:(reduced ? 0.88 : 0.26+0.68*contact)*decay,foreground:true)
        if !reduced && t < 0.78 {
          let over = min(1,max(0,(t-arrival)/0.50))
          let extensionLength = min(44,distance*0.35)*over
          let tip = hand.offset(dx*contact+cos(bearing)*extensionLength,dy*contact+sin(bearing)*extensionLength)
          let size = min(95,max(47,distance*0.64))
          let arrow = center(of:tip,u:0.91,v:0.50,width:size,height:size,tilt:bearing)
          paint(.jadeArrow,arrow,size,at:0.12+0.50*contact+0.20*over,tilt:bearing,
                opacity:1-over*over,foreground:true)
        }
      case .mage:
        let arrival = 0.21
        let flight = min(1,t/arrival)
        let burst = max(0,(t-arrival)/(1-arrival))
        let bloom = reduced ? 1 : 0.26+0.74*min(1,burst/0.22)
        paint(.amethystBurst,target,2*r*bloom,at:burst,opacity:(reduced ? 0.84 : 0.24+0.70*flight)*decay)
        if !reduced && t < arrival {
          let arc = sin(.pi*flight)*min(20,distance*0.12)
          let tip = hand.offset(dx*flight,dy*flight-arc)
          let pitch = atan2(dy - .pi*cos(.pi*flight)*min(20,distance*0.12),dx)
          let size = min(83,max(44,distance*0.56))
          let comet = center(of:tip,u:0.83,v:0.50,width:size,height:size,tilt:pitch)
          paint(.amethystComet,comet,size,at:0.14+0.54*flight,tilt:pitch,foreground:true)
        }
      case .cleric:
        let bloom = reduced ? 1 : 0.44+0.56*sin(.pi*min(1,t/0.45)/2)
        paint(.lifeCrown,target,2*r*bloom,at:t,aspect:0.83,opacity:0.85*decay)
        if !reduced {
          for i in 0..<2 {
            let travel = (t-Double(i)*0.14)/0.45
            guard travel >= 0 && travel < 1 else { continue }
            let crest = Double(12+i*11), lift = sin(.pi*travel)*crest
            let point = hand.offset(dx*travel,(dy-15)*travel-lift)
            let pitch = atan2(dy-15 - .pi*crest*cos(.pi*travel),dx)
            paint(.lifePetals,point,46-Double(i)*9,at:0.15+0.52*travel,tilt:pitch,
                  opacity:0.87*min(1,(1-travel)*6),foreground:true)
          }
        }
      }
    case .splinter:
      let tip = along(t, height: 15)
      if !reduced { wake(flame ? .flameEdge : .steelDraw, behind:tip, length:36+34*rush, breadth:20, phase:0.25+0.4*t) }
      paint(flame ? .sunKnife : .dagger, tip, max(55, r*3.2), at: 0.28 + 0.45*t,
            tilt: direction, opacity: min(1,(1-t)*12))
    case .rollingSun:
      let center = along(t, height: r*0.59)
      let pulse = reduced ? 0.48 : 0.49 + 0.28*sin(t*event.lifetime*12)
      if !reduced {
        paint(.hotMetal, along(t,height:2), 1.84*r, at:0.54, tilt:direction, aspect:0.31, opacity:0.74)
      }
      paint(.moltenOrb,center,2*r,at:pulse,tilt:turn*event.lifetime*2.7)
      if !reduced {
        wake(.flameWave, behind:center, length:r*(1.8+0.32*pulse), breadth:r*1.5, phase:pulse)
        paint(.hotMetal,along(t,height:3),1.6*r,at:0.28+0.38*t,tilt:direction,aspect:0.52,opacity:0.72,whiteHeat:true)
      }
    case .wispShot:
      let tip = along(t,height:16)
      paint(.wisp,tip,max(34,2.1*r),at:0.28+0.45*t,tilt:direction)
      if !reduced { wake(.wisp,behind:tip,length:44,breadth:17,phase:0.45) }
    case .lionRun:
      let left = end.x < start.x
      let stride = Int(t*event.lifetime*11)%4
      let phase = 0.10+0.24*Double(stride)
      let size = kind == "lionFlank" ? 310 : max(124,r*4.1)
      let pitch = sin(direction)*(left ? -0.22 : 0.22)
      let body = center(of:along(t,height:0),u:0.5,v:0.82,width:size,height:size,tilt:pitch,mirrored:left)
      paint(.lion,body,size,at:phase,tilt:pitch,
            opacity:min(1,(1-t)*10),mirrored:left)
      if !reduced {
        let paw = along(t,height:4)
        wake(.hotGround,behind:paw,length:size*0.79,breadth:size*0.24,phase:phase)
        let kick = (t*event.lifetime*5.5).truncatingRemainder(dividingBy:1)
        let dust = paw.offset(-cos(direction)*size*0.33*kick,-sin(direction)*size*0.33*kick-size*0.19*kick)
        paint(.hotMetal,dust,size*0.38,at:kick,tilt:direction,opacity:0.78*(1-kick))
      }
    case .roar:
      let distance = max(1,start.distance(to:end))
      let left = end.x < start.x
      let front = max(0.02,min(1,t*event.lifetime/0.16))
      let mouth = start.offset(0,-20), width = distance*front/0.94, height = distance*front*1.32
      // 한쪽으로 휘는 갈기를 축 양옆으로 펼쳐 실제 90도 부채꼴을 읽을 수 있게 한다.
      for lower in [false,true] {
        let angle = direction + (lower ? .pi : 0)
        let wave = center(of:mouth,u:0.05,v:0.70,width:width,height:height,tilt:angle,mirrored:lower)
        paint(.maneWave,wave,width,at:min(0.77,t),tilt:angle,aspect:height/width,
              opacity:min(1,(1-t)*4)*0.68,mirrored:lower)
      }
      let lion = center(of:mouth,u:0.89,v:0.54,width:119,height:119,mirrored:left)
      paint(.roaringLion,lion,119,
            at:min(0.78,0.15+t),opacity:min(1,(1-t)*6),mirrored:left)
    case .clash:
      paint(.heatwave,end,2*r*max(0.12,min(1,t*1.45)),at:t)
      if !reduced {
        paint(.hotMetal,end.offset(0,-6),1.8*r,at:t,aspect:0.61)
        paint(.groundEruption,end.offset(0,-r*0.54*rush),r*(0.8+0.9*rush),at:t,aspect:1.25,opacity:decay)
      }
    case .quakeBed:
      let length = max(1,start.distance(to:end))
      let span = length + 2*r
      let fade = min(1,(1-t)*4)
      paint(.hotGround,along(0.5,height:0),span,at:0.12+0.40*t,tilt:direction,aspect:2*r/span,opacity:0.93*fade)
      if !reduced {
        // 길게 펴진 그림 한 장의 중앙만 빛나지 않도록 타격띠 양편에 잔불 지대를 남긴다.
        let size = length/3+r
        for (i,side) in [-1.0,1.0,-1.0].enumerated() {
          let point = along((Double(i)+0.5)/3,height:0).offset(-sin(direction)*side*r*0.22,cos(direction)*side*r*0.22)
          paint(.hotGround,point,size,at:0.08+0.49*t,tilt:direction+side*0.20,
                aspect:1.82*r/size,opacity:0.92*fade)
        }
      }
      paint(.fault,along(0.5,height:1),span,at:0.38+0.39*t,tilt:direction,aspect:4*r/span,opacity:fade)
    case .cut:
      let reach = max(1, start.distance(to: end))
      let center = along(0.50, height: 12)
      if kind == "spiralBurn" {
        paint(.sunCut,along(0.50,height:3),reach+1.3*r,at:t,tilt:direction,
              aspect:2.4*r/(reach+1.3*r))
        break
      }
      if flame && kind == "duel" {
        paint(.spark,end.offset(0,-18),2.5*r,at:0.34+0.65*t)
        if !reduced {
          for i in 0..<4 {
            let a = direction + Double(i) * .pi/2 + 0.32
            paint(.flameEdge,end.offset(cos(a)*r*t,sin(a)*r*t-18),1.28*r,
                  at:(t-0.05)/0.95,tilt:a,aspect:0.48)
          }
        }
      } else if flame && kind == "echo" {
        // 판정은 각 검로에서 즉시 끝난다. 두 사선과 긴 횡선은 다음 타격 동안도 자리에 남는다.
        let edge = min(1,t/0.32)
        let phase = 0.29 + 0.40*edge
        let linger = min(1,(1-t)/0.30)
        paint(.sunCut,center,reach,at:phase,tilt:direction,aspect:0.73,opacity:linger)
        if !reduced {
          let hot = max(0,1-t/0.86)
          paint(.sunCut,along(0.47+0.04*edge,height:13),reach*0.89,at:phase,tilt:direction,
                aspect:0.63,opacity:hot*0.77,whiteHeat:true)
          let ember = min(1,max(0,(t-0.23)/0.77))
          paint(.flameEdge,along(0.83-0.57*ember,height:11),0.48*reach,at:0.53,tilt:direction,
                aspect:0.18,opacity:sin(.pi*ember)*0.70)
          // 세 번째 검로만 길다. 검 끝을 지나 이어지는 불꽃 조각에는 추가 판정이 없다.
          if reach > 176 {
            let follow = min(1,max(0,(t-0.22)/0.78))
            let opacity = sin(.pi*follow)
            for side in [-1.0,1.0] {
              let angle = direction + side*(0.12 + 0.16*follow)
              let point = end.offset(cos(angle)*r*1.28*follow,sin(angle)*r*1.28*follow-12)
              paint(.sunCut,point,reach*(0.29-0.12*follow),at:0.47+0.27*follow,
                    tilt:angle,aspect:0.41,opacity:opacity)
            }
          }
        }
      } else if kind == "duel" {
        paint(.spark, end.offset(0,-18), 2*r, at: t)
      } else {
        let blade: Art = flame ? .sunCut : .steelDraw
        let height = min(reach*0.74, max(62, r*(flame ? 5.1 : 6.2)))
        if reduced {
          paint(blade,center,reach,at:t,tilt:direction,aspect:height/reach)
          break
        }
        // 검광의 길이와 두께를 고정하고 손을 축으로 회전한다. 잔상도 같은 궤적을 늦게 지난다.
        let hand = start.offset(0,-22)
        if kind == "draw" {
          // 칼집의 섬광 → 한 번의 직선 통과 → 뒤늦게 흩어지는 잔불. 검광은 회전하거나 늘어나지 않는다.
          if t < 0.15 {
            let hilt = along(0.075,height:24)
            let gleam = 0.45 + 0.55*t/0.15
            paint(.spark,hilt,46,at:0.04,tilt:direction,aspect:0.56,opacity:gleam,whiteHeat:true)
            paint(.spark,hilt,34,at:0.04,tilt:direction + .pi/2,aspect:0.51,opacity:gleam)
            break
          }
          let pass = min(1,(t-0.15)/0.27)
          let release = max(0,(t-0.42)/0.58)
          let fade = pow(1-release,1.45)
          let axis = direction - 0.085
          let point = along(0.5-0.19*(1-pass)+0.045*release,height:21)
          let depth = height*(flame ? 0.57 : 0.41)
          paint(blade,point,reach,at:flame ? 0.36+0.55*release : 0.43+0.32*release,
                tilt:axis,aspect:depth/reach,opacity:fade)
          let front = along(0.10+0.86*pass,height:17+pass*9)
          paint(.spark,front,reach*0.55,at:0.06,tilt:axis,aspect:0.32,
                opacity:fade*fade,whiteHeat:true)
          if power {
            paint(blade,point.offset(0,5),reach,at:0.52,tilt:axis,
                  aspect:depth*0.65/reach,opacity:0.67*fade,whiteHeat:true)
            let burst = front.offset(cos(axis)*release*24,sin(axis)*release*24-12*release)
            paint(flame ? .hotMetal : .spark,burst,reach*0.35,at:0.36+0.55*release,
                  tilt:axis,aspect:0.74,opacity:pass*fade)
          }
          break
        }
        let side: Double = event.id.isMultiple(of: 2) ? 1 : -1
        func sweep(_ time: Double) -> Double {
          let u = max(0, min(1, time / 0.54))
          return direction + side*(0.78*pow(1-u,2) - 0.26*max(0,(time-0.54)/0.46))
        }
        func arc(_ time: Double, alpha: Double, hot: Bool) {
          let angle = sweep(time)
          let pivot = hand.offset(cos(angle)*reach/2,sin(angle)*reach/2)
          let frame = flame ? 0.08+0.84*time : 0.41+0.36*max(0,(time-0.47)/0.53)
          paint(blade,pivot,reach,at:frame,tilt:angle,aspect:height/reach,
                opacity:alpha,whiteHeat:hot)
        }
        let fade = min(1,(1-t)*2.1)
        arc(t,alpha:fade,hot:false)
        let lag = max(0,t-0.13)
        arc(lag,alpha:0.48*fade,hot:true)
        if power {
          arc(max(0,t-0.23),alpha:0.31*fade,hot:false)
          let a = sweep(t)
          let tip = hand.offset(cos(a)*reach*0.9,sin(a)*reach*0.9)
          paint(flame ? .hotMetal : .spark,tip,reach*0.32,at:0.36+0.52*t,
                tilt:a+side*0.8,aspect:0.64,opacity:fade,whiteHeat:true)
        }
      }
    case .flyingBlade:
      let returning = kind == "solarReturn"
      let prism = kind == "prismReturn"
      let light = kind == "guardblade" || prism
      if light {
        if kind == "guardblade" && event.damage == 0 {
          // 검광의 중심선은 판정에 사용한 양 끝점을 그대로 잇는다. 바깥 파편은 장식이다.
          let frame = reduced ? 2 : min(7, Int(t * 8))
          let center = along(0.5, height: 0)
          stamps.append(.init(sheet: 58, frame: frame, x: center.x, y: center.y,
                              width: max(1, start.distance(to: end)), height: r * 160 / 14,
                              angle: direction, opacity: decay * (reduced ? 0.74 : 1)))
          break
        }
        let distance = max(1, start.distance(to: end))
        let length = distance * (reduced ? 1 : 0.3+0.7*rush)
        paint(.prism, along(length/distance*0.5), length, at:t, tilt:direction, aspect:3.1*r/length)
        if !reduced {
          paint(.aegis,start.offset(0,-19),r*(prism ? 3.4 : 2.1),at:t,tilt:direction)
          if prism {
            for i in 1...3 {
              paint(.aegis,along(Double(i)*0.25,height:18),r*(2.0-0.25*Double(i)),
                    at:(t-Double(i)*0.09)/(1-Double(i)*0.09),tilt:direction + Double(i)*0.4)
            }
          }
        }
        break
      }
      let center = along(min(1, t / 0.80))
      if kind == "returnWing" {
        paint(.flameEdge,center,2.8*r,at:t,tilt:direction,aspect:0.70)
        break
      }
      let blade: Art = flame ? .returnOrb : .moonBlade
      let size = 2 * r
      // 끝점에서 돌아설 때 작아졌다 다시 태어나지 않도록 불덩이의 핵을 계속 보여준다.
      let orbFrame = flame ? 0.46 + 0.10*sin(t * .pi*2) : t
      paint(blade, center, size, at:orbFrame, tilt: direction,
            opacity:flame && returning ? min(1,(1-t)*8) : 1)
      if flame && !reduced {
        wake(.flameWave,behind:center,length:size*(power ? 1.54 : 1.08),breadth:size,phase:orbFrame)
        paint(.hotMetal,center,size*0.72,at:orbFrame,tilt:direction+turn*4,opacity:0.64*decay,whiteHeat:true)
        if returning && form == "moonpierce" {
          for sign in [-1.0,1.0] {
            let fin = center.offset(-sin(direction)*sign*r*0.47,cos(direction)*sign*r*0.47)
            paint(.flameEdge,fin,size*0.96,at:t,tilt:direction+sign*0.4,aspect:0.42)
          }
        }
      }
    case .fan:
      let length = start.distance(to:end)
      let seconds = t * event.lifetime
      if flame && event.lifetime > 0.9 {
        let front = max(1,min(length,HaesolFlameStream.length(at:seconds)))
        let u = min(1,front/max(1,length))
        let thickness = 2 * HaesolFlameStream.halfWidth(at:front)
        let roar = reduced ? 0.55 : 0.48 + 0.16*sin(seconds*19)
        let fade = min(1,(1-t)*5)
        paint(.stream,along(u*0.5,height:12),front,at:roar,tilt:direction,
              aspect:thickness*(reduced ? 1.22 : 1.49+0.13*sin(seconds*29))/front,opacity:fade)
        paint(.sundial,start.offset(0,-11),82,at:0.43,tilt:direction + .pi/2,aspect:0.57,opacity:fade)
        break
      }
      for pulse in 0..<3 {
        let progress = (seconds - Double(pulse) * HaesolFlameWave.spacing) / HaesolFlameWave.travel
        guard progress >= 0, progress < 1 else { continue }
        let front = Double(min(HaesolFlameWave.steps, 1 + Int(progress * Double(HaesolFlameWave.steps))))
          / Double(HaesolFlameWave.steps)
        let width = max(1, length * front)
        // 불꽃의 첫 두 셀은 잔광이 원화 하단에 있다. 실제 진행축으로 중심을 옮겨
        // 쏠려 보이지 않게 하고, 투명 상하 여백만큼 두께를 보정한다.
        let artHeight = width * 2 * HaesolFlameWave.spread * (flame ? 1.35 : 1)
        let cell = reduced ? 2 : min(4, Int(progress * 5))
        let centerY: Double
        switch cell {
        case 0: centerY = 0.67
        case 1: centerY = 0.60
        default: centerY = 0.50
        }
        let correction = flame ? (centerY - 0.5) * artHeight : 0
        let center = along(front * 0.5, height: 4).offset(sin(direction)*correction, -cos(direction)*correction)
        paint(flame ? .flameWave : .steelDraw, center, width,
              at: progress, tilt: direction, aspect: artHeight/width,
              opacity: reduced ? 0.82 : 1)
        if reduced { break }
      }
    case .omen:
      if kind == "solarDrop" {
        let plunge = reduced ? 0.70 + 0.30*t : t*(0.48+0.52*t)
        let size = r*(0.62 + 0.035*Double(rank) + 0.29*t)
        let incoming = form == "corona"
        let point = start.distance(to:end) > 1 ? along(plunge,height:0) : end.offset(0,-100*(1-plunge))
        let body = incoming ? point.offset(-cos(direction)*size*0.30,-sin(direction)*size*0.30) : point
        paint(incoming ? .meteor : .moltenOrb,body,size*(incoming ? 1.55 : 1),at:0.22+t*0.53,
              tilt:incoming ? direction - 3 * .pi/4 : 0)
        if !reduced {
          paint(.hotMetal,end,size,at:t,aspect:0.39,opacity:0.72)
          wake(.flameEdge,behind:body,length:size*(1+plunge),breadth:size*0.8,phase:0.34+0.28*t)
        }
      } else if kind == "mark" {
        paint(.sundial,end,2*r,at:0.2+0.55*t,aspect:0.70,opacity:0.56)
        focusLens(at:0.07+t*0.66,opacity:0.55+0.45*t)
      } else {
        paint(flame ? .hotMetal : .spark, end.offset(0,-12), r*(0.75+0.6*t), at:t)
      }
    case .orbit:
      if flame {
        if kind == "ripple" {
          let cell = reduced ? 2 : Int(t*16) % 8
          paint(cell < 4 ? .fieldFireA : .fieldFireB,end,2*r,at:0.10+0.24*Double(cell%4),
                tilt:turn*2 * .pi,aspect:0.93,opacity:0.90)
          if !reduced {
            // 넓은 잿바닥의 틈에서 짧은 불길이 엇박으로 살아난다. 바깥 불티만 인물을 스쳐 간다.
            for i in 0..<2 {
              let offset = Double(i)*0.50
              let ebb = (t*2+Double(i)*0.39).truncatingRemainder(dividingBy:1)
              let warmth = sin(ebb * .pi)
              let bend = (t+offset)*2 * .pi - 0.76 + 0.85*ebb
              let reach = r*(0.57-0.2*ebb)
              let bed = end.offset(cos(bend)*reach,sin(bend)*reach*0.93)
              paint(i == 1 ? .hotGround : .flameEdge,bed,r*(0.37+0.18*warmth),
                    at:0.19+0.48*ebb,tilt:bend + .pi/2,aspect:i == 1 ? 0.51 : 0.47,
                    opacity:(i == 1 ? 0.50 : 0.65)*warmth)
              let spiral = (t*2+offset).truncatingRemainder(dividingBy:1)
              let angle = (t+offset)*2 * .pi + 0.59*spiral
              let radius = r*(0.91-0.42*spiral)
              let lift = sin(spiral * .pi)
              let point = end.offset(cos(angle)*radius,sin(angle)*radius*0.93-5*lift)
              paint(i.isMultiple(of:2) ? .flameEdge : .hotMetal,point,r*(0.22+0.12*lift),
                    at:0.26+0.39*spiral,tilt:angle + .pi/2,aspect:0.32,
                    opacity:0.72*lift,foreground:sin(angle)>0)
            }
          }
        } else {
          let spin = kind == "twin" ? -1.0 : 1.0
          paint(.vortex,end.offset(0,-5),2*r,at:t,tilt:spin*(rush*1.45+turn*0.83))
          if !reduced {
            let n = min(3,1+rank/2)
            for i in 0..<n {
              let a = spin*(2*rush+turn*4.6 + Double(i)*2 * .pi/Double(n))
              paint(.flameEdge,end.offset(cos(a)*r*0.70,sin(a)*r*0.70-5),r*0.96,
                    at:0.18+0.64*t,tilt:a + spin * .pi/2,aspect:0.68,opacity:decay)
            }
          }
        }
        break
      }
      let angle = Double(event.id % 8) * .pi / 4 + (reduced ? 0 : 2.1*rush + turn*4.5)
      let count = reduced ? 1 : (kind == "ripple" ? 4 : 2)
      for i in 0..<count {
        let phase = Double(i) / Double(count)
        let a = kind == "ripple" ? Double(event.id % 8) * .pi/4 + phase * 2 * .pi : angle + phase * 2 * .pi
        let point = end.offset(cos(a)*r*0.66, sin(a)*r*0.55-12)
        if kind == "ripple" {
          let age = reduced ? t : (t - phase*0.44)/(1-phase*0.44)
          paint(flame ? (i.isMultiple(of:2) ? .eruption : .flameEdge) : .moonBlade, point, r*(0.44+0.35*t),
                at:age, tilt:cos(a)*0.30, aspect:0.42+0.80*t)
        } else {
          paint(.slash,point,r*1.22,at:t,tilt:a + .pi/2,aspect:0.82)
          if !reduced {
            let edge = end.offset(cos(a+0.52)*r*0.88,sin(a+0.52)*r*0.76-12)
            paint(.spark,edge,r*0.45,at:0.26+0.46*t,tilt:a,opacity:decay,whiteHeat:true)
          }
        }
      }
    case .link:
      if flame {
        let close = reduced ? 1 : min(1,t/0.32)
        let beat = reduced ? 0 : (1-cos(4 * .pi*t))*0.5
        let width = max(42,r*2.45)*(1.35-0.39*close+0.08*beat)
        stamps.append(.cue(0,at:end.offset(0,-18),width:width,height:width*(0.72+0.10*close),
                           angle:reduced ? 0 : 0.42*(1-close)-0.16,opacity:decay))
        if !reduced && start.distance(to:end) > 20 {
          for i in 0..<3 {
            let u = t*2.65 - Double(i)*0.24
            guard u > 0 && u < 1 else { continue }
            let arc = sin(.pi*u)
            let p = along(u,height:18+arc*(15+Double(i)*6))
            let size = 12+10*arc
            stamps.append(.cue(1,at:p,width:size,height:size,angle:direction,opacity:0.92*arc))
          }
        }
      } else {
        let count = reduced ? 2 : 4
        for i in 0..<count {
          let u = Double(i)/Double(count-1)
          paint(.crystal,along(u,height:17),39*strength,at:(t-0.31*u)/0.69,tilt:direction+u*0.8)
        }
      }
    case .impact:
      let center = kind == "quake" ? start : end
      if kind == "wispImpact" {
        paint(.wisp,end.offset(0,-9),max(34,2.4*r),at:t)
        if !reduced { paint(.wisp,end.offset(0,-9-19*rush),max(25,r),at:t,opacity:decay,whiteHeat:true) }
        break
      }
      if kind == "threadBurn" {
        paint(.jet,center.offset(0,-15),34,at:t,aspect:1.38)
        if !reduced { paint(.hotMetal,center.offset(0,-6),26,at:t,tilt:Double(event.id%5)*0.55) }
        break
      }
      if flame && (kind == "smash" || kind == "quake") {
        let length = max(1,start.distance(to:end))
        let width = length + 1.1*r
        // 원화에서 빛나는 균열은 셀 높이의 약 1/3을 차지한다.
        paint(.fault,along(0.5,height:0),width,at:t,tilt:direction,aspect:4.8*r/width)
        if !reduced {
          paint(.hotMetal,along(rush,height:1),1.9*r,at:t,tilt:direction,aspect:0.72)
          for i in 0..<2 {
            let onset = 0.12+Double(i)*0.21
            let lift = (t-onset)/(1-onset)
            guard lift >= 0 else { continue }
            let site = along(0.32+Double(i)*0.54,height:r*0.85*sqrt(lift))
            paint(.hotMetal,site,r*(kind == "quake" ? 2.2 : 1.58),at:lift,
                  tilt:Double(i)*0.63-0.31,aspect:1.45,opacity:decay,whiteHeat:i==0)
          }
          if kind == "quake" { paint(.fissure,end,2.1*r,at:(t-0.18)/0.82,tilt:direction,aspect:0.70) }
        }
        break
      }
      if flame && kind == "snare" {
        let fade = min(1,(1-t)*5)
        paint(.wisp,center.offset(0,-12),0.74*r,at:t)
        let lanes = reduced ? [0.0] : [-0.22,0.22]
        for slope in [-0.57,0.57] {
          for lane in lanes {
            let spread = reduced ? r : r*(1.42-0.42*rush)
          let point = center.offset(-sin(slope)*spread*lane,cos(slope)*spread*lane-7)
            paint(.wisp,point,1.93*r,at:0.38+0.40*t,tilt:slope,aspect:0.19,opacity:fade)
          }
        }
        break
      }
      if flame && ["pursuit","lureBurst"].contains(kind) {
        paint(kind == "pursuit" ? .spark : .wisp,center.offset(0,-9),2*r,at:t)
        if !reduced && kind == "pursuit" {
          for i in 0..<3 {
            let a = Double(i)*2 * .pi/3 + 0.3
            paint(.dagger,center.offset(cos(a)*r*turn,sin(a)*r*turn-13),1.08*r,at:t,tilt:a)
          }
        }
        break
      }
      let shatters = ["pursuit", "snare", "lureBurst"].contains(kind)
      let size = 2 * r
      let impact: Art = kind == "snare" ? .knot : (kind == "slam" ? .stone : (kind == "pursuit" ? .hotMetal : .eruption))
      paint(flame || kind == "slam" ? impact : .stone, center.offset(0, -r * 0.22), size, at: t)
      if !reduced && (power || kind == "quake" || kind == "slam") {
        for side in [-1.0, 1.0] {
          paint(shatters && flame ? .hotMetal : .stone, center.offset(side * r * 0.53, -0.08 * r),
                size * 0.58, at: (t - 0.2) / 0.8, tilt: side * 0.36, opacity: 0.86)
        }
      }
    case .pillar:
      if kind == "lanceFall" {
        let height = 1.39*r
        let plunge = reduced ? 0.80 : 0.12+0.88*t*t
        let shaft = height*plunge
        paint(.solarCrown,end,2*r,at:0.32,aspect:0.83,opacity:0.20+0.32*t)
        paint(.sunlight,end.offset(0,-height+shaft/2),1.18*r,at:0.50,
              aspect:shaft/(1.18*r),opacity:0.50+0.49*t)
      } else if kind == "sunLance" {
        let height = 1.39*r, beam = max(0,1-t/0.84), rim = min(1,(1-t)*3.5)
        if !reduced { paint(.hotGround,end,r*1.53,at:0.13+0.49*t,aspect:0.74,opacity:0.54*rim) }
        paint(.solarCrown,end,2*r,at:0.54,aspect:0.83,opacity:rim*0.95)
        if beam > 0 {
          paint(.sunlight,end.offset(0,-height/2),1.40*r,at:0.50,aspect:height/(1.40*r),opacity:beam)
          if !reduced {
            paint(.sunlight,end.offset(0,-height/2),0.58*r,at:0.50,
                  aspect:height/(0.58*r),opacity:0.76*beam,whiteHeat:true)
          }
        }
      } else if kind == "sunpin" {
        focusLens(at:0.79,opacity:min(1,(1-t)*1.65))
        if !reduced { paint(.hotMetal,end,2*r,at:t,aspect:0.72)
          paint(.heatwave,end,r*(0.48+1.52*rush),at:t,aspect:0.65,opacity:decay) }
      } else {
        paint(.groundEruption, end.offset(0, -r * 0.35), 2*r, at: t)
        if !reduced {
          paint(.heatwave,end,r*(0.34+1.66*rush),at:t,aspect:0.71,opacity:decay)
          paint(.hotMetal,end.offset(0,-r*0.65*rush),r*1.44,at:t,aspect:1.42,opacity:decay,whiteHeat:true)
        }
        if !reduced && form == "corona" {
          paint(.fissure,end,2*r,at:(t-0.16)/0.84,aspect:0.72,opacity:0.83)
        }
      }
    case .sigil:
      let breath = reduced ? 0 : sin(t * event.lifetime * 3 + Double(event.id%5))
      let core = end.offset(0,-18-breath*4)
      paint(.wisp,core,2.3*r+breath*3,at:0.45+breath*0.20,
            tilt:direction+breath*0.12,opacity:min(1,(1-t)*7))
      if !reduced {
        paint(.wisp,core.offset(0,-r*0.25),r*(1.26+breath*0.22),at:0.43,opacity:0.62*decay,whiteHeat:true)
      }
    case .fireball:
      let center = along(min(1, t / 0.85))
      paint(.fire, center, 44, at: t < 0.85 ? 0.23 + t * 0.48 : t,
            tilt: direction + .pi / 2)
    case .contact:
      if event.swordWaveContact == true {
        let point = end.offset(0,-min(r,20))
        let bloom = reduced ? 0.74 : 0.46 + 0.54*sin(min(1,t/0.27) * .pi/2)
        let size = min(131,64 + 1.7*r) * bloom
        let fade = min(1,(1-t)*1.8)
        stamps.append(.impactField(1,at:point,width:size,height:size*0.96,
                                   angle:direction + Double(event.id%5)*0.16,opacity:fade))
        if !reduced {
          for side in [-1.0,1.0] {
            let a = direction + side*(0.54+0.28*Double(event.id%3))
            let shard = point.offset(cos(a)*size*0.62*rush,sin(a)*size*0.62*rush)
            paint(.spark,shard,size*(0.48-0.22*t),at:0.23+0.70*t,tilt:a,aspect:0.35,opacity:fade,
                  foreground:true)
          }
        }
        break
      }
      let size = min(102, max(28, r * (kind == "knifeImpact" ? 3.6 : kind == "break" ? 2.9 : 2.22)))
      if kind == "knifeImpact" {
        // 바닥 사각형이 남는 착탄 그림 대신 중심 섬광과 진행 방향으로 튀는 파편을 분리한다.
        let point = end.offset(0,-r*0.95)
        paint(.spark,point,size,at:0.34+0.65*t,tilt:direction,whiteHeat:true)
        if !reduced {
          for sign in [-1.0,1.0] {
            let a = direction + sign*0.72
            let shard = point.offset(cos(a)*size*0.48*rush,sin(a)*size*0.48*rush)
            paint(flame ? .hotMetal : .spark,shard,size*0.74,at:0.35+0.62*t,
                  tilt:a+0.36,aspect:0.43,opacity:decay,whiteHeat:true)
          }
        }
        break
      }
      paint(kind == "break" ? .crystal : .spark, end.offset(0, kind == "break" ? -18 : -r * 0.95),
            size, at: t, tilt: Double(event.id % 7) * 0.37)
      if !reduced && kind == "break" {
        for sign in [-1.0,1.0] {
          let a = direction + sign*0.86
          let shard = end.offset(cos(a)*size*0.61*rush,sin(a)*size*0.61*rush-r)
          paint(.spark,shard,size*0.58,at:t,tilt:a,aspect:0.62,opacity:decay,whiteHeat:true)
        }
      }
    case .pickup:
      paint(.spark, end.offset(0, -15 - 20 * turn), 27, at: t, opacity: 0.85)
    }
    return stamps
  }
}

/// 4열 3행으로 구운 효과. 고정된 셀 순서로 일시정지와 재개 시 같은 프레임을 쓴다.
public enum HaesolSolarSheet: Int, CaseIterable {
  case steel = 59, ember, wheel, vortex, field, jet, orb, iceTail, tail, flare, shard, knot, bind, rift, charge, focus, dawn
  case cyclone = 81, cycloneLift, refraction
  public var asset: String { "HSSun" + String(describing:self).prefix(1).uppercased() + String(describing:self).dropFirst() }
}

extension HaesolCombatVisual {
  /// 바닥·인물·투사체 위치는 기존 궤적을 따르고, 빛과 불길은 전투 시계로 재생한다.
  public func render(progress: Double, reduced: Bool) -> [HaesolCombatStamp] {
    guard !reduced else { return sample(progress: progress, reduced: true) }
    let t = max(0,progress)
    guard t < 1 else { return [] }
    let start = event.from, end = event.to, flame = event.flame ?? true
    let r = max(1,event.radius), span = start.distance(to:end)
    let a = atan2(end.y-start.y,end.x-start.x), fade = min(1,(1-t)*7)
    let frame = Int(t*12), cycle = Int(t*event.lifetime*24)%12
    func at(_ u:Double, _ height:Double = 0) -> HaesolPoint {
      start.offset((end.x-start.x)*u,(end.y-start.y)*u-height)
    }
    func tile(_ sheet:HaesolSolarSheet, _ point:HaesolPoint, _ width:Double, _ height:Double,
              _ angle:Double = 0, _ opacity:Double = 1, cell:Int? = nil) -> HaesolCombatStamp {
      .init(sheet:sheet.rawValue,frame:cell ?? frame,x:point.x,y:point.y,width:width,height:height,
            angle:angle,opacity:opacity)
    }
    func wake(_ point:HaesolPoint,_ width:Double,_ height:Double) -> HaesolCombatStamp {
      let center = point.offset(-cos(a)*width*0.41,-sin(a)*width*0.41)
      return tile(flame ? .tail : .iceTail,center,width,height,a,fade,cell:cycle)
    }
    func base() -> [HaesolCombatStamp] { sample(progress:t,reduced:false) }
    func prism() -> HaesolCombatStamp {
      tile(.refraction,at(0.5),max(1,span),r*8,a,fade)
    }
    switch event.kind {
    case "guardblade" where form == "mirror" && event.damage == 0:
      return [prism()]
    case "draw","echo","duel","afterimage":
      let width = max(1,span+2*r)
      let height = max(width*0.56,r*4.6)
      let center = at(0.5,10).offset(sin(a)*height*0.079,-cos(a)*height*0.079)
      return [tile(flame ? .ember : .steel,center,width*1.43,height,a)]
    case "orbit","twin","ripple":
      if flame && event.kind == "ripple" {
        // 지면의 열기는 느리게, 불길은 같은 자리에서 두 차례 치솟는다.
        let step = Int(t*48)%24
        return [tile(.field,end,2.10*r,2.10*r,0,0.11,cell:0),
                tile(step < 12 ? .cyclone : .cycloneLift,end.offset(0,-0.20*r),
                     2.24*r,2.56*r,0,1,cell:step%12)]
      }
      return [tile(flame ? .vortex : .wheel,end,2.52*r,2.52*r)]
    case "mark","lanceFall","sunpin","sunLance":
      let charging = event.kind == "mark" || event.kind == "lanceFall"
      // 렌즈의 지면 초점은 셀 중앙에서 아래로 61픽셀이다. 집중과 낙하가 같은 지점을 공유한다.
      let scale = r/132
      return [tile(charging ? .charge : .focus,end.offset(0,-61*scale),352*scale,320*scale)]
    case "knifeImpact","wispImpact","threadBurn":
      let size = event.kind == "knifeImpact" ? max(74,4.4*r) : 2.42*r
      return [tile(flame ? .flare : .shard,end.offset(0,-12),size,size,a)]
    case "thread":
      let size = max(52,3*r)
      return flame ? base() : base() + [tile(.bind,end.offset(0,-16),size,size,0,fade,cell:cycle)]
    case "crosswind" where flame && event.lifetime > 0.9:
      let front = max(1,min(span,HaesolFlameStream.length(at:t*event.lifetime)))
      let p = at(front/max(1,span)*0.5,12)
      return [tile(.jet,p,front*1.22,HaesolFlameStream.halfWidth(at:front)*2.58,a,fade,cell:cycle)]
        + base().filter { $0.sheet == 34 }
    case "crescent","solarReturn","worldRoll":
      guard flame else { return base() }
      let rolling = event.kind == "worldRoll"
      let p = rolling ? at(t,r*0.59) : at(min(1,t/0.80),20)
      return [wake(p,4.1*r,2.3*r),tile(.orb,p,3.42*r,3.42*r,t*5,rolling ? 1 : fade,cell:cycle)]
    case "lionCharge","lionFlank":
      return [wake(at(t,r*0.81),4.8*r,2.7*r)] + base()
    case "lionRoar":
      return [tile(.rift,start.offset(0,-r*0.14),r*0.74,r*0.93)] + base()
    case "smash","quake":
      return [tile(.rift,end.offset(0,-r*0.68),2.46*r,3*r,0,0.9)]
    case "lure":
      return [tile(.knot,end.offset(0,-12),3*r,3*r,0,0.7,cell:cycle)] + base()
    case "snare","lureBurst","sunset":
      return base() + [tile(.flare,end,2.35*r,2.35*r,0,0.84)]
    case "solarDrop":
      let layers = base()
      guard let rock = layers.first(where:{ $0.sheet == 39 || $0.sheet == 35 }) else { return layers }
      return [wake(.init(x:rock.x,y:rock.y),rock.width*1.75,rock.width)] + layers
    case "wispBolt","splitKnife":
      return [wake(at(t,16),event.kind == "wispBolt" ? 62 : 108,39)] + base()
    case "prismReturn":
      return [prism(),tile(.shard,start,4*r,4*r,-a),tile(.shard,end,5*r,5*r,a)]
    default: return base()
    }
  }
}
