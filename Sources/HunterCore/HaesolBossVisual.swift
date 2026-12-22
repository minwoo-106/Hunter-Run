import Foundation

/// 피해 사건 하나의 예고에서 균열과 잔해가 식을 때까지. 시전자의 이동과 별개로 고정된 지점을 쓴다.
public enum HaesolBossVisual {
  public static let materialSheet = 78, crestSheet = 79, strikeSheet = 80

  private enum Motion { case sprout, crush, surge, swirl, collapse, erupt }
  private struct Surface {
    let row: Int
    let motion: Motion
  }

  private static func surface(_ id: Int) -> Surface? {
    switch id {
    case 15, 96, 108: return Surface(row:0,motion:.sprout)
    case 31, 97: return Surface(row:1,motion:.crush)
    case 47, 98, 104, 109, 111: return Surface(row:2,motion:.surge)
    case 63, 99, 102, 105: return Surface(row:3,motion:.swirl)
    case 79, 100, 106, 110: return Surface(row:4,motion:.collapse)
    case 95, 101, 107: return Surface(row:5,motion:.erupt)
    case 103: return Surface(row:0,motion:.crush)
    default: return nil
    }
  }

  static func illumination(_ species:Int?) -> StageHue {
    guard let species, let row = surface(species)?.row else { return .danger }
    return [StageHue.jade,.gold,.frost,.gold,.violet,.fire][row]
  }

  public static func sample(event: HaesolHit, progress: Double, reduced: Bool) -> [HaesolCombatStamp] {
    guard (0..<1).contains(progress), let id = event.bossSpeciesID, let art = surface(id) else { return [] }
    let tell = event.kind == "bossTell"
    guard tell || event.kind == "bossImpact" else { return [] }
    let ultimate = event.bossUltimate == true
    let r = event.radius, hole = event.bossInnerRadius ?? 0
    guard r > hole, hole >= 0 else { return [] }
    let t = progress, center = event.to
    let bear = atan2(center.y-event.from.y,center.x-event.from.x)
    let beat = event.bossBeat ?? 0, lead = beat == 0
    let phase = Double(id % 7) * 0.75 + Double(beat) * 0.67
    let material = art.row*3
    let sheet = id < 96 ? materialSheet : (ultimate ? crestSheet : strikeSheet)
    let frame = id < 96 ? material + (ultimate ? 2 : 1) : id-96
    var stamps: [HaesolCombatStamp] = []
    func stamp(_ atlas:Int,_ cell:Int,_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ a:Double,_ alpha:Double) {
      guard alpha > 0.015, w > 0, h > 0 else { return }
      stamps.append(.init(sheet:atlas,frame:cell,x:x,y:y,width:w,height:h,angle:a,
                          opacity:min(1,alpha),foreground:!tell))
    }
    let ease = 1-pow(1-t,3)
    if hole > 0 {
      // 접선 방향으로 잇대어 고리가 물결치게 한다. 중앙 안전지대는 렌더 마스크도 공유한다.
      let count = reduced ? 5 : 7
      let path = (r+hole)/2
      let depth = (r-hole)*(tell ? 1.12 : 2.15)
      for n in 0..<count {
        let a = phase + Double(n)*2 * .pi/Double(count) + (reduced ? 0 : (tell ? -0.32*(1-t) : 0.37*ease))
        let x = center.x+cos(a)*path, y = center.y+sin(a)*path
        let alpha = tell ? 0.32+0.50*t : min(1,(1-t)*3)
        let length = 2 * .pi*path/Double(count)*(tell ? 0.96+0.32*t : 1.60)
        stamp(tell ? materialSheet : sheet,tell ? material+1 : frame,x,y,length,depth,a + .pi/2,alpha)
      }
      return stamps
    }
    if tell {
      let u = event.from
      // 첫 박자만 보스 본체에서 시전한다. 여러 지점이 같은 프레임에 예약돼도 본체 연출은 하나다.
      if lead {
        let gather = min(1,t/0.48)
        let hold = min(1,max(0,(0.75-t)/0.24))
        let size = ultimate ? max(190,min(286,r*4.7)) : max(78,min(136,r*2.25))
        let stretch = reduced ? 1.0 : 0.30+0.70*sin(gather * .pi/2)
        let height = size*stretch
        stamp(sheet,frame,u.x,u.y-height*0.43,size*(0.78+0.22*gather),height,
              reduced ? 0 : -0.15*(1-gather),hold*(0.20+0.78*gather))
      }
      // 덩어리가 땅을 타거나 공중에서 포물선을 그린다. 궤도를 미리 긋지 않는다.
      let fly = max(0,min(1,(t-(lead ? 0.46 : 0.55))/(lead ? 0.54 : 0.45)))
      if fly > 0 {
        let f = reduced ? 1.0 : fly*fly*(3-2*fly)
        let lift:Double
        switch art.motion {
        case .sprout,.surge,.swirl: lift = 9
        case .crush,.collapse,.erupt: lift = ultimate ? 62 : 33
        }
        let start = lead ? u : center.offset(-cos(bear)*r*1.12,-sin(bear)*r*1.12)
        let x = start.x+(center.x-start.x)*f
        let y = start.y+(center.y-start.y)*f-(reduced ? 0 : sin(.pi*f)*lift)
        let length = min(165,r*(ultimate ? 2.35 : 1.8))
        stamp(materialSheet,material+1,x,y-r*0.22,length,length*(0.62+0.17*f),
              reduced ? 0 : bear*0.30,min(0.94,fly*4))
      }
      let tear = reduced ? 0.65 : 0.20+0.8*ease
      stamp(materialSheet,material+1,center.x,center.y,r*1.8*tear,r*(0.26+0.27*t),
            0.22*sin(phase),0.35+0.55*t)
      return stamps
    }

    // 준비된 땅에서 물질이 실제로 솟거나 밀려온다. 충격 직후 파편과 잔향은 따로 식는다.
    let arrival = min(1,t / 0.22), rush = 1-pow(1-arrival,3)
    let decay = max(0,(t-0.42)/0.58), body = (1-decay)*(1-decay)
    var x = center.x, y = center.y
    var w = r*(ultimate ? (lead ? 2.35 : 1.85) : 1.84)
    var h = r*(ultimate ? (lead ? 3.0 : 2.50) : 2.12), angle = 0.0
    // 발밑의 예고와 판정은 그대로 두고, 위로 솟는 본체와 옆으로 퍼지는 충격을 키운다.
    w *= ultimate ? 1.45 : 1.22
    h *= ultimate ? 1.6 : 1.35
    let travel = reduced ? 0.0 : 1.0
    switch art.motion {
    case .sprout:
      h *= 0.40+0.60*rush
      y -= r*(0.16*rush+0.09*decay)*travel
      angle = sin(.pi*arrival)*0.15*travel
    case .crush:
      y -= r*0.63*(1-rush)*travel
      w *= 1+0.18*sin(.pi*arrival)
      h *= 1-0.23*sin(.pi*arrival)
    case .surge:
      x -= cos(bear)*r*(0.34-0.44*rush)*travel
      y -= sin(bear)*r*(0.34-0.44*rush)*travel
      w *= 0.68+0.32*rush
      angle = 0.22*sin(bear)*travel
    case .swirl:
      angle = (rush-1)*0.62*travel
      w *= 0.55+0.45*rush
      h *= 0.77+0.23*rush
    case .collapse:
      w *= 1.16-0.24*rush
      h *= 0.80+0.20*rush
      angle = (1-rush)*0.25*travel
    case .erupt:
      y -= r*(0.10*rush+0.18*decay)*travel
      h *= 0.44+0.56*rush
      w *= 0.74+0.26*rush
    }
    let wake = max(0,1-t*1.8)
    stamp(materialSheet,material+1,center.x,center.y,r*(0.8+ease),r*(0.22+0.33*ease),0,0.52*wake)
    let rising = reduced ? 0.25 : 0.18+0.20*rush
    // 후속 타격은 같은 문장의 복제가 되지 않게 반대쪽에서 물질층이 젖혀지며 솟는다.
    let afterbeat = ultimate && !lead
    let lean = afterbeat && !reduced ? (beat.isMultiple(of:2) ? 0.32 : -0.32) : 0
    stamp(afterbeat ? materialSheet : sheet,afterbeat ? material+1 : frame,
          x,y-h*rising,w,h,angle+lean,body)
    let bits = reduced ? 1 : (lead ? 3 : 2)
    for n in 0..<bits {
      let a = phase + Double(n)*2 * .pi/Double(bits)
      let reach = r*(reduced ? 0.64 : 0.18+0.64*ease)
      let chip = r*(0.41+0.20*Double(n%2))*(1-0.55*t)
      let lift = reduced ? 0 : r*0.13*sin(.pi*t)
      stamp(materialSheet,material,center.x+cos(a)*reach,center.y+sin(a)*reach-lift,
            chip,chip*0.75,a+ease*travel,(0.45+0.35*arrival)*(1-t))
    }
    return stamps
  }
}
