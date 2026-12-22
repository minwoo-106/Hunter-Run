import Foundation

/// 지면에 남는 흔적은 전투 상태와 별개로 월드 좌표에 보관한다.
struct HaesolImpactTile: Encodable {
    let cell: Int
    let p: HaesolPoint
    let w, h, angle, opacity: Double
    var ground: Bool { cell < 32 || cell >= 56 }
    var luminous: Bool { (8..<16).contains(cell) || (24..<40).contains(cell) || cell >= 56 || [41,43,45,46,47].contains(cell) }
}

struct HaesolImpactTerrain {
    // 털, 금속, 암석, 마력, 잎, 불씨, 얼음
    static func material(_ species: Int?) -> Int {
        switch species ?? -1 {
        case 9,11,13,15,108: return 4
        case 8,10,27,56...58,63,74,75,78,88,95: return 2
        case 5,16...26,29...31,39,52,59,73,90,94,97: return 1
        case 32,33,36,40...43,46,47,98,104: return 6
        case 4,12,28,44,45,55,60,61,64,68,76,77,79,87,92,93,100,106,110,111: return 3
        case 80...86,91,101,107: return 5
        default: return 0
        }
    }
    private enum Kind { case crater, nova, trail, claw, paw, strike, flare, cold }
    private struct Trace {
        let kind: Kind
        let start: Double
        let p: HaesolPoint
        let radius, angle: Double
        let variant: Int
        var life: Double {
            switch kind {
            case .nova: return 8
            case .crater: return 4.6
            case .trail,.claw,.paw: return 2.4
            case .strike,.flare,.cold: return 0.32
            }
        }
    }
    static let tileLimit = 96
    private var marks = [Trace]()
    private var hits = [Trace]()
    private var seen = Set<Int>()
    private var last = -1.0

    static func crossing(_ events:[HaesolHit]) -> HaesolHit? {
        let lions = events.filter { $0.kind == "lionFlank" }
        guard lions.count == 2 else { return nil }
        let first = lions[0], second = lions[1]
        let a = first.from, b = second.from
        let u = first.to.x-a.x, v = first.to.y-a.y
        let x = second.to.x-b.x, y = second.to.y-b.y
        let det = u*y-v*x
        guard abs(det) > 0.001 else { return nil }
        let at = ((b.x-a.x)*y-(b.y-a.y)*x)/det
        let dt = first.lifetime*(1-at)-first.remaining
        guard at >= 0 && at <= 1 && dt >= 0 && dt < 0.32 else { return nil }
        let cross = a.offset(u*at,v*at)
        return .init(id:first.id,kind:"lionClash",from:cross,to:cross,radius:120,damage:0,
                     remaining:0.32-dt,lifetime:0.32,flame:true)
    }

    mutating func sample(_ events: [HaesolHit], time: Double, visible: CGRect, reduced: Bool,
                         strength: Double) -> [HaesolImpactTile] {
        if time < last || reduced || strength <= 0 {
            self = Self()
            if reduced || strength <= 0 { return [] }
        }
        last = time
        marks.removeAll { time - $0.start >= $0.life }
        hits.removeAll { time - $0.start >= $0.life }
        var live = Set<Int>()
        for e in events where e.remaining > 0 {
            live.insert(e.id)
            if !seen.contains(e.id) { capture(e, at: time - max(0,e.lifetime-e.remaining), visible: visible) }
        }
        if let clash = Self.crossing(events) {
            let key = ~clash.id
            live.insert(key)
            if !seen.contains(key) { capture(clash,at:time-clash.lifetime+clash.remaining,visible:visible) }
        }
        seen = live
        if hits.count > 32 { hits.removeFirst(hits.count-32) }
        if marks.count > 72 {
            // 예약된 돌진 궤적보다 필살기와 분화구를 우선 보존한다.
            let keep = marks.filter { $0.kind == .nova || $0.kind == .crater }.suffix(20)
            marks = Array(keep) + marks.filter { $0.kind != .nova && $0.kind != .crater }.suffix(52)
        }
        var output = [HaesolImpactTile]()
        output.reserveCapacity(Self.tileLimit)
        let gain = min(1,max(0,strength))
        func draw(_ m:Trace, _ cell:Int, _ w:Double,_ h:Double,_ a:Double,_ opacity:Double,_ lift:Double = 0) {
            guard output.count < Self.tileLimit, opacity*gain > 0.018 else { return }
            output.append(.init(cell:cell,p:m.p.offset(0,-lift),w:w,h:h,angle:a,opacity:min(1,opacity*gain)))
        }
        func inFrame(_ m:Trace) -> Bool {
            let d = m.radius*1.35
            return time >= m.start && m.p.x > visible.minX-d && m.p.x < visible.maxX+d &&
                m.p.y > visible.minY-d && m.p.y < visible.maxY+d
        }
        for m in hits.reversed() where inFrame(m) {
            if output.count >= 32 { break }
            let t = (time-m.start)/m.life, r = m.radius, a = m.angle
            let v = m.variant
            let size = r*(0.32+0.81*(1-pow(1-t,4)))
            draw(m,32+v,r*(0.86+t),r*(m.kind == .strike ? 0.51 : 0.87),a,max(0,1-t*2.55))
            draw(m,40+v,size*1.75,size*1.45,a,(1-t)*1.16,32*t*(1-t))
            if m.kind == .flare || m.kind == .cold {
                draw(m,32+(m.kind == .cold ? 6 : 7),size*1.45,size*0.46,a+0.38,(1-t)*0.65)
            }
        }
        // 큰 폭발은 항상 먼저 그려 작은 타격이 표시 한도를 소진하지 않도록 한다.
        for major in [true,false] {
            for m in marks.reversed() where inFrame(m) {
                if output.count >= Self.tileLimit { break }
                let nova = m.kind == .nova
                if (nova || m.kind == .crater) != major { continue }
                let age = time-m.start, r = m.radius, a = m.angle, v = m.variant
                let fade = min(1,(m.life-age)*0.95)
                let turn = (v+Int(age*15))%8
                if major {
                    let t = min(1,age/(nova ? 0.57 : 0.24))
                    let d = r*(0.29+0.71*(1-pow(1-t,3)))
                    // 운석이 좁은 범위에 겹쳐도 밝은 중심과 어두운 가장자리를 구분한다.
                    draw(m,v,d*2.18,d*1.65,a,fade*(nova ? 0.97 : 0.78))
                    draw(m,8+v,d*2.18,d*1.65,a,max(0,1-age/(nova ? 5.3 : 2.35))*(nova ? 1.1 : 0.78))
                    let expanding = min(1,age/(nova ? 0.85 : 0.51))
                    let ring = r*(0.4+2.16*(1-pow(1-expanding,3)))
                    draw(m,48+v,ring,ring*0.74,a+0.14*expanding,(1-expanding)*(nova ? 1.45 : 0.99),expanding*(1-expanding)*r*0.94)
                    draw(m,32+7,r*1.86,r*1.42,a,max(0,1-age*5))
                    if nova || (v%3 == 0 && age < 0.84) {
                        draw(m,56+turn,d*1.95,d*1.44,a,max(0,1-age/(nova ? 3.75 : 0.84))*0.85)
                    }
                } else {
                    let claw = m.kind == .claw, paw = m.kind == .paw
                    let h = r*(claw ? 0.48 : 1.04)
                    draw(m,16+v,r*1.26,h,a,fade*(claw ? 0.51 : 0.77))
                    draw(m,24+turn,r*1.17,h*1.37,a,max(0,1-age/(claw ? 0.72 : 1.52))*0.94)
                    if paw { draw(m,48+v,r*1.25,r*0.83,a,max(0,1-age*2.6),age*34) }
                }
            }
        }
        return output
    }
    private mutating func capture(_ e:HaesolHit, at start:Double, visible:CGRect) {
        let s = e.from, p = e.to, d = s.distance(to:p)
        let a = atan2(p.y-s.y,p.x-s.x), variant = abs(e.id%8)
        func along(_ t: Double) -> HaesolPoint { s.offset((p.x-s.x)*t,(p.y-s.y)*t) }
        func add(_ k:Kind,_ point:HaesolPoint,_ r:Double,_ angle:Double,_ delay:Double = 0,_ style:Int? = nil) {
            guard r > 0, visible.insetBy(dx:-r*1.5,dy:-r*1.5).contains(CGPoint(x:point.x,y:point.y)) else { return }
            let mark = Trace(kind:k,start:start+delay,p:point,radius:r,angle:angle,variant:style ?? variant)
            switch k {
            case .strike,.cold,.flare:
                if hits.suffix(12).contains(where:{ abs($0.start-mark.start)<0.045 && $0.p.squaredDistance(to:point)<144 }) { return }
                hits.append(mark)
            default: marks.append(mark)
            }
        }
        let fire = e.flame == true
        switch e.kind {
        case "hit","kill","break":
            let source = e.strikeSource ?? ""
            let iron = !fire || e.swordWaveContact == true || source == "guardblade"
            let style = Self.material(e.struckSpecies)
            let kind:Kind = iron ? .cold : (["knife","lure","sunpin","crescent"].contains(source) ? .flare : .strike)
            let size = e.kind == "break" ? 124.0 : (e.kind == "kill" ? 91.0 : (source == "draw" ? 82.0 : 54.0))
            let point = p.offset(0,-min(26,e.radius))
            add(kind,point,size,a,0,style)
            if fire && ["orbit","crescent","lure"].contains(source) {
                add(.trail,p,source == "orbit" ? 61 : 81,Double(variant)*0.11-0.38,0.025)
            }
            if source == "guardblade" || e.swordWaveContact == true {
                add(.cold,point.offset(0,-8),size*1.55,a,0.056,6)
            }
            if e.kind == "break" { add(.crater,p,83,a) }
        case "draw","echo","duel","afterimage","spiralBurn":
            if fire { add(.claw,along(0.5),min(d+12,274),a,0.045) }
        case "knifeImpact","wispImpact","threadBurn","snare","sunpin","sunLance","prismReturn":
            let lens = e.kind == "sunpin" || e.kind == "sunLance"
            let cold = !fire || e.kind == "prismReturn"
            let r = lens ? min(163,e.radius*1.75) : 81
            add(cold ? .cold : .flare,p,r,a,0,cold ? 6 : (lens ? 5 : 7))
            if lens && fire { add(.crater,p,r*0.58,a) }
        case "sunset": add(.crater,p,e.radius*1.15,Double(variant)*0.06-0.21)
        case "sun":
            add(.nova,p,min(e.radius,399),0)
            for i in 0..<11 {
                let b = Double(i)*2.4, radius = Double(143+47*(i%4))
                add(.trail,p.offset(cos(b)*radius,sin(b)*radius*0.69),131,b,0.17+radius/700, i%8)
            }
        case "smash","quake":
            if fire { add(.crater,p,e.kind == "quake" ? 81 : 56,a*0.08) }
        case "crosswind":
            guard fire else { return }
            for i in 1...6 {
                let u = (Double(i)-0.5)/6
                let radius = HaesolFlameStream.halfWidth(at:d*u)
                add(.trail,along(u),72+radius,a,0.31*u,i)
            }
        case "lionFlank","lionCharge","worldRoll":
            guard fire else { return }
            let lion = e.kind != "worldRoll"
            let n = min(48,max(1,Int(d/(lion ? 73 : 52))))
            for i in 0..<n {
                let t = (Double(i)+0.5)/Double(n)
                let side = lion ? (i%2 == 0 ? 16.0 : -16.0) : 0.0
                add(lion ? .paw : .trail,along(t).offset(-sin(a)*side,cos(a)*side),lion ? 108 : 123,a,t*e.lifetime,i%8)
            }
        case "lionClash": add(.crater,p,146,0)
        case "lionRoar":
            if fire {
                for j in -2...2 {
                    let b = a+Double(j)*0.29
                    add(.claw,s.offset(142*cos(b),142*sin(b)),212,b,0.16)
                }
            }
        case "bossImpact","eruption","slam":
            guard (e.bossInnerRadius ?? 0) <= 0 else { return }
            add(.crater,p,min(172,e.radius),0.07*Double(variant)-0.25)
        default: break
        }
    }
}
