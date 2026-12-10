import Foundation

/// 장치가 멈춘 프레임과 저장 후 재개한 프레임에서도 같은 그림을 낸다. 좌표와 각도는 전투 좌표계 기준이다.
enum HaesolFieldVisual {
  struct Stamp: Equatable {
    let cell: Int
    let x, y, width, height, angle, opacity: Double
    let foreground: Bool
  }

  static func sample(_ run: HaesolBattle, reduced: Bool, visible: CGRect? = nil) -> [Stamp] {
    var result: [Stamp] = []
    let time = run.elapsed
    let turn = Double.pi * 2
    func fraction(_ value: Double) -> Double { value - floor(value) }
    func draw(_ cell: Int, _ point: HaesolPoint, _ width: Double, _ height: Double,
              _ opacity: Double, angle: Double = 0, front: Bool = false) {
      guard opacity > 0.012, width > 0, height > 0 else { return }
      if let visible {
        let reach = hypot(width, height) * 0.5
        guard visible.insetBy(dx: -reach, dy: -reach).contains(CGPoint(x:point.x, y:point.y)) else { return }
      }
      result.append(.init(cell:cell, x:point.x, y:point.y, width:width, height:height,
                          angle:angle, opacity:min(1,opacity), foreground:front))
    }
    for trap in run.fieldDevices ?? [] {
      let beacon = trap.kind == .beacon
      let cell = beacon ? 2 : 3
      let p = trap.point
      guard let end = trap.endsAt else {
        let shimmer = reduced ? 0.28 : 0.3 + 0.09 * sin(time * 2.2)
        draw(cell, p, 79, 49, shimmer)
        continue
      }
      let remaining = end - time
      guard remaining > 0 else { continue }
      let age = max(0, trap.kind.duration - remaining)
      let diameter = trap.kind.radius * 2
      let fade = reduced ? 1 : min(1, remaining * 4)
      // 반경은 발동 즉시 전부 적용된다. 전파·결빙이 퍼지기 전에도 바닥에 끝점을 보여준다.
      draw(cell, p, diameter, diameter, (beacon ? 0.31 : 0.61) * fade)
      guard !reduced else { continue }
      if beacon {
        for lag in [0.0, 0.5] {
          let u = fraction(age / 1.35 + lag)
          let size = 36 + (diameter - 36) * u
          draw(2, p, size, size, 0.82 * sin(.pi*u) * fade)
        }
        for i in 0..<3 {
          let u = fraction(age*0.75 + Double(i)/3)
          let bearing = Double(i)*turn/3 + u*0.47
          let radius = 18 + (1-u*u) * trap.kind.radius * 0.69
          let signal = p.offset(radius*cos(bearing),radius*sin(bearing))
          draw(2,signal,18+15*u,10,0.72*sin(.pi*u)*fade,angle:bearing)
        }
        draw(2, p.offset(0,-22), 55, 26, (0.64 + 0.16 * cos(age * 5)) * fade, front:true)
      } else {
        let expansion = min(1,age / 0.40)
        draw(3, p, diameter * expansion, diameter * expansion, (1 - expansion) * fade)
        // 작은 서리 파편이 서로 다른 방향에서 돋아난다. 장판 밖까지 번져 보이지 않도록 한다.
        for i in 0..<3 {
          let u = fraction(age*0.49 + Double(i)/3)
          let orbit = Double(i)*turn/3 + 0.35
          let at = p.offset(cos(orbit)*diameter*0.25, sin(orbit)*diameter*0.25 - 12*u)
          let size = 18 + 36 * u
          draw(3, at, size, size*0.64, sin(u * .pi)*0.76*fade, angle:orbit)
        }
      }
    }

    if let site = run.tactics?.landmark {
      let p = site.point
      if site.kind == "rift" {
        let u = reduced ? 0 : fraction(time*0.8)
        draw(4, p, 141, 99, 0.90, angle:reduced ? 0 : 0.10*sin(time*1.9))
        if !reduced {
          draw(4,p.offset(0,-10*u),99-42*u,72-33*u,0.62*sin(.pi*u), angle:-0.45*u,front:true)
        }
      } else {
        let cell = site.kind == "curse" ? 4 : site.kind == "freeze" ? 3 : 6
        draw(cell, p, 80, 60, reduced ? 0.40 : 0.47 + 0.10*sin(time*2))
      }
    }
    for door in run.terrain where door.kind == "shutter" && (door.warning || door.closed) {
      let horizontal = door.width > door.height
      let a: Double = horizontal ? 0 : .pi/2
      let span = max(door.width,door.height)
      for side in [-1.0,1.0] {
        let along = side * span*0.43
        let end = door.center.offset(horizontal ? along : 0, horizontal ? 0 : along)
        if door.warning {
          draw(5,end,47,27,reduced ? 0.70 : 0.58 + 0.28*cos(time*10),angle:a)
        } else {
          let age = 5 - (door.nextChange - time)
          if age >= 0 && age < 0.52 {
            let u = age / 0.52
            let size = reduced ? 50 : 34 + 70*u
            draw(5,end,size,size*0.7,1-u, angle:a + (side < 0 ? .pi : 0), front:true)
          }
        }
      }
    }
    func markSupply(_ supply: HaesolFieldSupply) {
      let cell = supply.kind == .shield ? 7 : supply.kind == .freeze ? 3 : 6
      draw(cell,supply.position,56,34,reduced ? 0.34 : 0.36+0.09*sin(time*2.6))
    }
    if let supply = run.fieldSupply { markSupply(supply) }
    for prize in run.prizes { markSupply(prize) }
    if let kind = run.recentPrize, kind != .magnet && kind != .chest,
       let age = run.fieldPickupAge, age >= 0 && age < 0.64 {
      let u = age/0.64
      let defensive = kind == .shield || kind == .revive
      let cell = defensive ? 7 : kind == .freeze ? 3 : 6
      let size = reduced ? 86 : defensive ? 68 + 48*u : 56 + 52*sin(u * .pi)
      let p = run.player.offset(0, reduced ? -14 : -8 - 23*u)
      draw(cell,p,size,size,0.94*(1-u*u),front:true)
    }
    for event in run.effects {
      let u = min(1,max(0,1-event.remaining/max(event.lifetime,0.001)))
      switch event.kind {
      case "riftOpen":
        let diameter = reduced ? 120 : 30 + 136*min(1,u*2.3)
        draw(4,event.to,diameter,diameter*0.76,0.76*(1-u),angle:reduced ? 0 : -0.6*(1-u))
      case "riftSeal":
        let size = reduced ? 88 : 140*(1-u)
        draw(4,event.to,size,size*0.76,1-u,angle:reduced ? 0 : -0.65*u)
        let bloom = reduced ? 85 : 49+105*u
        draw(7,event.to,bloom,bloom,0.94*(1-u),front:true)
      case "relicDrop":
        let size = reduced ? 60 : event.radius*(0.7 + 1.2*u)
        draw(6,event.to.offset(0,reduced ? -8 : -21*u),size,size,0.92*(1-u),front:true)
      case "fieldMagnet", "fieldChest":
        let magnet = event.kind == "fieldMagnet"
        let center = magnet ? run.player : event.to
        if reduced {
          draw(6,center,72,51,0.80*(1-u),front:true)
        } else {
          for i in 0..<3 {
            let angle = Double(i)*turn/3 + (magnet ? u*1.1 : 0.3)
            let r = magnet ? 76*(1-u)*(1-u) : 19+29*u
            let p = center.offset(cos(angle)*r,sin(angle)*r*0.58-23*u)
            let size = magnet ? 27+14*u : 48-19*u
            draw(6,p,size,size*0.79,(0.88-0.58*u)*min(1,(1-u)*6),angle:angle,front:true)
          }
        }
      default: break
      }
    }
    return result
  }
}
