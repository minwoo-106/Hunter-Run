import Foundation

// 한 칸에 한 가지 재질. 바닥 그림자와 공중 물체는 별도로 정렬한다.
struct DepthSprite: Encodable, Equatable {
    let cell: Int
    let p: HaesolPoint
    let w, h, angle, opacity: Double
    let z: Int
    var additive: Bool { [3,5,7,9,10,11,13,14,15].contains(cell) }
}

enum HaesolDepth {
    static let limit = 64

    static func sample(_ stage: HaesolAtmosphere, chapter: Int, player: HaesolPoint,
                       terrain: [HaesolTerrain], rift: HaesolPoint?, events: [HaesolHit]) -> [DepthSprite] {
        guard !stage.reduced, stage.strength > 0, (1...6).contains(chapter) else { return [] }
        let v = stage.visible, t = stage.time
        let sun = events.last { $0.kind == "sun" && $0.remaining > 0 }
        let hazards = events.contains { $0.kind == "bossTell" || $0.kind == "dangerZone" }
        let busy = stage.lamps.count >= 6 || hazards
        var output = [DepthSprite]()
        output.reserveCapacity(limit)
        func put(_ k: Int, _ p: HaesolPoint, _ w: Double, _ h: Double, _ a: Double, _ opacity: Double, _ z: Int) {
            guard output.count < limit, w > 0, h > 0,
                  abs(p.x-v.midX) < v.width/2+max(w,h)*0.7,
                  abs(p.y-v.midY) < v.height/2+max(w,h)*0.7 else { return }
            let protect = z > 0 && player.offset(0,-30).squaredDistance(to:p) < pow(53+0.4*w,2)
            let alpha = opacity * stage.strength * (protect ? 0.16 : 1) * (busy && z > 0 ? 0.58 : 1)
            if alpha > 0.009 {
                output.append(.init(cell:k,p:p,w:w,h:h,angle:a,opacity:min(1,alpha),z:z))
            }
        }
        func fract(_ x: Double) -> Double { x-floor(x) }
        let wind = sin(t*1.35)+0.44*sin(t*2.8)
        // 가까운 물체는 카메라보다 빨리 이동한다. 고정 지형과 충돌 경계는 항상 일치한다.
        if let sun {
            let age = max(0,sun.lifetime-sun.remaining)
            for i in 0..<19 {
                let a = Double(i)*2.4, u = min(1, age/(1.15+0.8*abs(sin(a))))
                let d = (65+320*abs(cos(a*4.2)))*(1-pow(1-u,4))
                let p = sun.to.offset(d*cos(a)+u*wind*15,d*0.69*sin(a)-125*u*(1-u))
                let dust = i%4 == 0, size = dust ? 55+90*u : 12+10*sin(a)*sin(a)
                put(dust ? 2 : i%2 == 0 ? 1 : 7,p,size,size*0.76,a+6*u,(dust ? 0.46 : 1)*(1-u*u),3870)
            }
        }
        if let rift {
            put(10,rift,135,125,t*1.72,0.84,-70)
            put(10,rift,86,89,-t*2.5,0.9,-69)
            for i in 0..<7 {
                let u = fract(t*0.85+Double(i)/7), a = 5*u+Double(i)*1.8
                put(11,rift.offset(cos(a)*85*(1-u),sin(a)*64*(1-u)),14,10,a,0.88*sin(u * .pi),87)
            }
        }
        for piece in terrain where piece.kind == "building" || piece.kind == "wall" {
            let p = piece.center, seed = Double(piece.id)
            guard abs(p.x-v.midX) < v.width/2+180, abs(p.y-v.midY) < v.height/2+180 else { continue }
            put(12,p.offset(9,13),piece.width+39,piece.height+35,0,0.8,-94)
            guard piece.kind == "building" else {
                if max(piece.width,piece.height) >= 160 {
                    let flap = Int(t*12+seed)%12
                    put(16+flap,p.offset(0,-31),87,72,0,0.97,105+Int(p.y+piece.height/2))
                }
                continue
            }
            let corner = p.offset(piece.width*0.32,-piece.height*0.2)
            let z = 104+Int(p.y+piece.height*0.5)
            if chapter != 1 && chapter != 5 {
                for n in 0..<2 {
                    let u = fract(t*0.41+seed*0.33+Double(n)*0.5)
                    put(2,corner.offset(36*u+wind*9,-72*u),48+94*u,55+94*u,u*2+seed,0.57*sin(u * .pi),z)
                }
            }
            let bulb = p.offset(-piece.width*0.26,piece.height*0.44)
            let flicker = 0.86+0.17*sin(seed+t*3)+0.09*cos(t*11+seed)
            put(chapter == 3 || chapter == 5 ? 9 : 3,bulb,72,53,0,flicker,z+1)
            put(chapter == 3 || chapter == 5 ? 14 : 13,bulb.offset(0,47),92,127,0,flicker*0.72,-88)
            if stage.wet { put(5,bulb.offset(0,43),70,69,0,0.46*flicker,-87) }
        }
        let size = 340.0
        for x in Int(floor(v.minX/size))-1...Int(ceil(v.maxX/size)) {
            for y in Int(floor(v.minY/size))-1...Int(ceil(v.maxY/size)) {
                let seed = Double(x*319+y*127+chapter*97)
                let q = HaesolPoint(x:(Double(x)+0.5)*size+74*sin(seed*7.7),y:(Double(y)+0.5)*size+88*cos(seed*3.9))
                let gust = sin(t*1.4+seed)
                if chapter == 1 || chapter == 5 {
                    let span = 512+105*sin(seed*1.7)
                    put(8,q.offset(12*gust,wind*5),span,span*0.83,seed+wind*0.034,0.31,-92)
                    let canopy = q.offset((q.x-v.midX)*0.12+wind*5,(q.y-v.midY)*0.12)
                    let edge = max(abs(canopy.x-v.midX)/v.width,abs(canopy.y-v.midY)/v.height)
                    put(0,canopy,204,198,seed+wind*0.04,0.77*min(1,max(0,(edge-0.41)*9)),3850)
                    put(13,q.offset(70+12*gust,-25),245,359,0.59,0.24+0.09*gust,-89)
                } else {
                    put(2,q.offset(55*gust,17*wind),510,404,seed,chapter == 6 ? 0.33 : 0.22,-92)
                    put(chapter == 3 ? 14 : 13,q.offset(-41,40*gust),354,390,0.58,0.21,-89)
                }
                if stage.wet && cos(seed*2.2) > 0.12 {
                    put(5,q.offset(43+gust*6,51),135+60*sin(seed),64+gust*14,0.1*sin(seed),0.23+gust*0.12,-87)
                }
            }
        }
        let cell = 175.0
        for x in Int(floor(v.minX/cell))-1...Int(ceil(v.maxX/cell)) {
            for y in Int(floor(v.minY/cell))-1...Int(ceil(v.maxY/cell)) {
                let seed = Double(x*17+y*71+chapter)
                let scale = 1.04+0.21*abs(sin(seed))
                let u = fract(t*(0.12+0.13*abs(cos(seed)))+sin(seed*12))
                let a = t*2.1+seed
                let dx = ((Double(x)+u)*cell-v.midX)*scale
                let dy = ((Double(y)+0.5)*cell-v.midY)*scale
                var p = HaesolPoint(x:v.midX+dx+wind*7,y:v.midY+dy+24*cos(a)+(chapter == 6 ? -90 : 77)*(u-0.5))
                if let sun {
                    let r = max(1,p.distance(to:sun.to)), age = sun.lifetime-sun.remaining
                    let blow = max(0,1-r/450)*sin(min(1,max(0,age/1.6))*Double.pi)*160/r
                    p = p.offset((p.x-sun.to.x)*blow,(p.y-sun.to.y)*blow)
                }
                let k = [1,4,9,6,1,7][chapter-1]
                let width = 9+44*(scale-1)
                let opacity = 0.9*sin(u * .pi)
                if k == 1 || k == 4 { put(12,p.offset(6,18),width*1.6,7,0,opacity*0.42,-90) }
                put(k,p,width,width*(0.32+0.65*abs(sin(a))),a*0.75,opacity,3860)
            }
        }
        return output
    }
}
