import Foundation

/// 전투와 같은 시계를 쓰며 판정, 난수 상태, 세이브에는 접근하지 않는 시각 연출.
enum StageHue: Int, Codable {
    case fire, gold, frost, jade, violet, danger, steel, ash
    var rgb: [Double] {
        switch self {
        case .fire: return [1,0.32,0.055]
        case .gold: return [1,0.69,0.17]
        case .frost: return [0.18,0.7,1]
        case .jade: return [0.18,1,0.64]
        case .violet: return [0.63,0.34,1]
        case .danger: return [1,0.1,0.18]
        case .steel: return [0.58,0.83,1]
        case .ash: return [0.65,0.56,0.48]
        }
    }
}

struct StageLamp: Codable {
    let p: HaesolPoint
    let radius, power: Double
    let hue: StageHue
    let priority: Int
}

struct StageMark: Codable {
    enum Shape: Int, Codable { case spark, shard, smoke, ripple, burn, glint, water, plume }
    let shape: Shape
    let p: HaesolPoint
    let width, height, angle, opacity: Double
    let hue: StageHue
    let ground: Bool
}

struct HaesolAtmosphere {
    static let lampLimit = 10
    static let markLimit = 108
    private(set) var lamps: [StageLamp] = []
    private(set) var marks: [StageMark] = []
    private(set) var shade = 0.0
    private(set) var kick = HaesolPoint.zero
    let visible: CGRect
    let time: Double
    let reduced: Bool
    let strength: Double
    let party: Double
    let wet: Bool

    init(time: Double, visible: CGRect, chapter: Int, reduced: Bool, strength: Double, party: Double) {
        self.time = time
        self.visible = visible
        self.reduced = reduced
        self.strength = strength
        self.party = party
        wet = [2,3,5].contains(chapter)
    }
    private func near(_ p: HaesolPoint, _ r: Double) -> Bool {
        p.x >= visible.minX-r && p.x <= visible.maxX+r && p.y >= visible.minY-r && p.y <= visible.maxY+r
    }
    mutating func lamp(_ p: HaesolPoint, _ radius: Double, _ power: Double, _ hue: StageHue, _ priority: Int = 2) {
        guard !reduced, power > 0.025, near(p,radius) else { return }
        let item = StageLamp(p:p, radius:radius, power:power, hue:hue, priority:priority)
        // 인접한 다단 타격은 가장 밝은 한 점만 남긴다.
        if let i = lamps.firstIndex(where: { $0.hue == hue && $0.p.squaredDistance(to:p) < pow(min(radius,$0.radius)*0.32,2) }) {
            if lamps[i].priority < priority || (lamps[i].priority == priority && lamps[i].power < power) { lamps[i] = item }
        } else if lamps.count < Self.lampLimit {
            lamps.append(item)
        } else if let i = lamps.indices.min(by: {
            Double(lamps[$0].priority)*2+lamps[$0].power < Double(lamps[$1].priority)*2+lamps[$1].power
        }), lamps[i].priority < priority || (lamps[i].priority == priority && lamps[i].power < power) {
            lamps[i] = item
        }
    }
    mutating func mark(_ shape:StageMark.Shape,_ p:HaesolPoint,_ w:Double,_ h:Double,_ a:Double,_ alpha:Double,_ hue:StageHue,_ ground:Bool = false) {
        guard !reduced, marks.count < Self.markLimit, alpha > 0.014, near(p,max(w,h)) else { return }
        marks.append(.init(shape:shape,p:p,width:w,height:h,angle:a,opacity:min(1,alpha),hue:hue,ground:ground))
    }
    mutating func environment(_ run:HaesolBattle) {
        guard !reduced, strength > 0 else { return }
        for device in run.fieldDevices ?? [] {
            let active = (device.endsAt ?? 0) > time
            if device.endsAt != nil && !active { continue }
            lamp(device.point,active ? 136 : 48,(active ? 0.58 : 0.22)*strength,device.kind == .beacon ? .gold : .frost,1)
        }
        for s in run.stations ?? [] where !s.spent {
            lamp(s.point,64,strength*(0.29+0.09*sin(time*3)),s.kind == .firstAid ? .jade : .frost,0)
        }
        if let s = run.fieldSupply { supply(s) }
        for s in run.prizes { supply(s) }
        if let site = run.tactics?.landmark {
            lamp(site.point,90,strength*(0.38+0.08*cos(time*4)),site.kind == "heal" ? .jade : .violet,1)
        }
        for door in run.terrain where door.kind == "shutter" && door.warning {
            lamp(door.center,78,0.48*strength,.danger,2)
        }
    }
    private mutating func supply(_ s:HaesolFieldSupply) {
        let hue:StageHue
        switch s.kind {
        case .heal,.revive: hue = .jade
        case .blast,.fury: hue = .fire
        case .stone,.vault: hue = .violet
        case .chest,.gem: hue = .gold
        default: hue = .frost
        }
        lamp(s.position,56,(0.35+0.12*sin(time*4))*strength,hue,1)
    }
    mutating func weather(chapter:Int, player:HaesolPoint, stride:Double, moving:Bool) {
        guard !reduced, strength > 0 else { return }
        if moving {
            let u = (stride*2).truncatingRemainder(dividingBy:1)
            let foot = player.offset(stride < 0.5 ? -6 : 6, 0)
            mark(wet ? .ripple : .smoke,foot,14+25*u,5+11*u,0,0.45*(1-u)*strength,wet ? .steel : .ash,true)
        }
        // 고정된 월드 격자. 카메라를 움직여도 입자가 화면에 붙지 않는다.
        let cell = 155.0
        for i in Int(floor(visible.minX/cell))-1...Int(ceil(visible.maxX/cell)) {
            for j in Int(floor(visible.minY/cell))-1...Int(ceil(visible.maxY/cell)) {
                let id = Double(i*31+j*71)
                let t = time*(chapter == 6 ? 0.44 : 0.18)+sin(id)*2
                let u = t-floor(t)
                let p = HaesolPoint(x:Double(i)*cell+73+48*cos(id+u*2),y:Double(j)*cell+cell*(chapter >= 5 ? 1-u : u))
                let hue:StageHue = [.ash,.gold,.steel,.ash,.violet,.fire][chapter-1]
                mark(chapter == 1 ? .shard : .spark,p,chapter == 1 ? 6 : 4,chapter == 1 ? 3 : 5,id+t,0.47*sin(u * .pi)*strength,hue)
            }
        }
    }

    mutating func add(_ e:HaesolHit, player:HaesolPoint) {
        guard !reduced, e.lifetime > 0, e.remaining > 0 else { return }
        let k = e.kind, s = e.from, end = e.to, r = max(1,e.radius)
        let t = max(0,1-e.remaining/e.lifetime), age = t*e.lifetime
        let gain = k.hasPrefix("ally") ? party : strength
        guard gain > 0 else { return }
        let flame = e.flame == true
        let hot:StageHue = flame ? .fire : .steel
        let a = atan2(end.y-s.y,end.x-s.x)
        let f = min(1,(1-t)*5)*gain
        let ease = 1-pow(1-t,3)
        let seed = Double(e.id % 127)*2.399963
        func at(_ u:Double,_ h:Double = 0) -> HaesolPoint { s.offset((end.x-s.x)*u,(end.y-s.y)*u-h) }
        var burst = 0, center = end, reach = min(135,r*1.4+18), color = hot
        var spray = false, falling = false, drift = false
        switch k {
        case "bossTell":
            // 고리의 안전지대를 덮지 않도록 마력은 시전자에게만 모은다.
            if e.bossBeat == 0 { lamp(s,96,0.55*t*f,.danger,4) }
            return
        case "sun","sunBeam":
            if k == "sunBeam" {
                lamp(end,110+80*t,t*gain,.gold,6)
                for i in 0..<14 {
                    let b = seed+Double(i)*2.4+t
                    let d = (1-t)*(45+Double(i)*7)
                    mark(.spark,end.offset(cos(b)*d,sin(b)*d*0.6),6,3,b,t*f,.gold)
                }
                return
            }
            let front = r*(0.08+0.92*(1-pow(1-min(1,max(0,(age-0.065)/0.46)),2.4)))
            for i in 0..<7 {
                let b = Double(i)*2 * .pi/7
                lamp(end.offset(cos(b)*front,sin(b)*front),max(106,0.48*r),gain*max(0,1-age/1.1),.fire,5)
            }
            lamp(end,r*0.74,1.32*gain*max(0,1-age/1.2),.gold,6)
            mark(.burn,end,1.6*r,1.17*r,0,0.65*sin(t * .pi)*gain,.ash,true)
            burst = 32; reach = r; color = .gold; falling = true
        case "awakening","level","revive","allyHeal","fieldChest","fieldMagnet","riftSeal","relicDrop":
            let form = k == "awakening"
            center = ["riftSeal","relicDrop"].contains(k) ? end : player
            color = ["allyHeal","revive"].contains(k) ? .jade : (k == "fieldMagnet" ? .frost : .gold)
            if form { shade = max(shade,0.33*f*sin(.pi*t)) }
            lamp(center,form ? 200 : 86,f*(0.4+0.75*sin(.pi*t)),color,form ? 5 : 2)
            mark(.ripple,center,190*ease,95*ease,0,f*(1-t),color,true)
            for i in 0..<(form ? 18 : 6) {
                let b = seed+Double(i)*2.4+t*2.2
                let u = max(0,t-Double(i%4)*0.06)
                let d = (form ? 86 : 34)*(1-u)
                mark(.glint,center.offset(d*cos(b),d*sin(b)*0.5-108*u),6,16,b*0.1,sin(.pi*t)*f,color)
            }
            return
        case "draw","echo","duel","afterimage","spiralBurn","guardblade","prismReturn","scabbard","breakout":
            let wave = k == "scabbard" || k == "breakout"
            color = wave || k == "guardblade" || k == "prismReturn" ? .steel : hot
            let u = wave ? t : min(1,t*3)
            center = at(u,14)
            lamp(center,wave ? 88 : 136,0.91*f,color,3)
            if k == "guardblade" || k == "prismReturn" {
                for j in 1...4 { lamp(at(Double(j)/5,12),114,f*(1-t)*0.72,color,3) }
            }
            for i in 0..<8 {
                let q = t-Double(i)*0.034
                guard q > 0 else { continue }
                let side = cos(seed+Double(i)*2.4)
                let p = at(wave ? max(0,t-q*0.25) : Double(i+1)/9,11)
                mark(.shard,p.offset(-sin(a)*side*q*54,cos(a)*side*q*54-12*q),15*(1-q)+2,2.4,a+side*0.42,f*(1-q),color)
            }
            return
        case "ripple" where flame:
            // 조명은 발화 지점에 고정한다. 장판이 갱신되어도 불티가 끊기지 않도록 전투 시계를 사용한다.
            lamp(player,r+16,gain*(0.38+0.05*sin(time*7)),hot)
            for (i,root) in [(-0.68,-0.32),(0.66,-0.25),(-0.35,0.68),(0.46,0.55)].enumerated() {
                let foot = player.offset(root.0*r,root.1*r)
                let beat = time*(4.1+Double(i)*0.37)+Double(i)*2.47
                if i < 2 { lamp(foot,96,gain*(0.48+0.18*sin(beat)),hot) }
                for j in 0..<3 {
                    let phase = beat+Double(j)*2.09
                    let u = (phase/(2 * .pi)).truncatingRemainder(dividingBy:1)
                    let p = foot.offset(13*sin(phase)+Double(j-1)*16,-102*u)
                    mark(.spark,p,3,5+7*(1-u),0.24*cos(phase),gain*sin(u * .pi),.gold)
                }
            }
            return
        case "orbit","twin","ripple","lure","snare","lureBurst","thread","threadBurn":
            let ring = ["orbit","twin","ripple"].contains(k)
            center = ring ? player : end
            let radius = min(210,r)
            let phase = age*6+seed
            lamp(center,radius+44,f*(0.49+0.12*cos(phase)),hot,2)
            for i in 0..<(ring ? 10 : 3) {
                let b = phase+Double(i)*2.4
                let d = radius*(0.83+0.12*sin(3*b))
                let p = center.offset(cos(b)*d,sin(b)*d*0.79)
                let h = 12+14*(1+sin(2*b))
                mark(flame ? .plume : .glint,p.offset(0,-h*0.35),h*0.46,h,0.42*cos(b),0.62*f,hot)
                if i < 2 && ring { lamp(p,85,0.5*f,hot) }
            }
            return
        case "crescent","solarReturn","worldRoll","knife","splitKnife","wispBolt","shot","allyArrow","hostileBolt","lionCharge","lionFlank":
            let beast = k.hasPrefix("lion")
            let orb = k == "crescent" || k == "solarReturn"
            let large = beast || orb || k == "worldRoll"
            color = k == "hostileBolt" ? .danger : (k == "allyArrow" ? .jade : hot)
            center = at(orb ? min(1,t/0.8) : t,beast ? r*0.81 : (k == "worldRoll" ? r*0.59 : 20))
            if k == "knife" {
                guard let knife = HaesolKnifeFlight.sample(e,reduced:false) else { return }
                center = knife.point
            }
            lamp(center,large ? min(224,max(104,5.5*r)) : 57,f*(large ? 1.19 : 0.54),color,large ? 3 : 1)
            for i in 0..<(large ? 9 : 3) {
                let q = (age*3+Double(i)/9).truncatingRemainder(dividingBy:1)
                let d = q*(large ? 95 : 34)
                let b = a+0.47*sin(seed+Double(i)*8)
                mark(.spark,center.offset(-cos(b)*d,-sin(b)*d-q*q*18),large ? 11 : 5,3,b,f*(1-q),color)
            }
            if beast || k == "worldRoll" { mark(.smoke,at(t),86,30,a,0.51*f,.ash,true) }
            return
        case "crosswind","quakeBed","quake","smash":
            let jet = k == "crosswind"
            let front = jet ? min(1,HaesolFlameStream.length(at:age)/max(1,s.distance(to:end))) : 1
            for i in 0..<9 {
                let u = Double(i)/8*front
                let p = at(u)
                if i%3 == 0 { lamp(p,jet ? 105 : 90,f*(0.67+0.12*sin(age*22+u*6)),hot,3) }
                let h = (jet ? 48 : 30)*(1+0.46*cos(u*18+age*16))
                mark(.plume,p.offset(0,-h*0.32),h*0.58,h,jet ? a+1.57 : sin(u*6)*0.4,0.68*f,hot)
                if !jet { mark(.burn,p,56,36,a,0.48*f,.ash,true) }
            }
            return
        case "solarDrop","mark","lanceFall","sunpin","sunLance","sunset":
            let warning = ["solarDrop","mark","lanceFall"].contains(k)
            color = k == "solarDrop" || k == "sunset" ? .fire : .gold
            lamp(end,min(204,r*1.9+34),warning ? f*t*0.83 : f*1.24*(1-t),color,4)
            if warning {
                mark(.glint,end,21+38*t,10+24*t,a,t*f,color,true)
                return
            }
            mark(.burn,end,2*r,r*1.42,0,sin(t * .pi)*f,.ash,true)
            burst = 11; falling = true
        case "lionRoar","lionClash","eruption","slam","bossImpact","bossArrival","eliteArrival","allyMage","allyShield","frost","resonance","riftOpen":
            let boss = k.hasPrefix("boss")
            color = boss ? HaesolBossVisual.illumination(e.bossSpeciesID) : hot
            if k == "allyMage" || k == "riftOpen" { color = .violet }
            if k == "allyShield" || k == "frost" { color = .frost }
            if k == "lionRoar" { center = s; spray = true }
            if let hole = e.bossInnerRadius, hole > 0 {
                // 고리형 공격의 빈 중앙에는 충격광과 파편을 배치하지 않는다.
                for n in 0..<6 {
                    let b = seed+Double(n) * .pi/3
                    let mid = (r+hole)/2
                    let p = end.offset(cos(b)*mid,sin(b)*mid)
                    lamp(p,(r-hole)*0.49,f*(1.1-t),color,4)
                    mark(.spark,p,r-hole,6,b+1.57,f,color)
                }
                return
            }
            lamp(center,min(200,r+80),f*(1.1-t),color,4)
            burst = boss ? 13 : 8; falling = true
            if (k == "bossImpact" && e.bossBeat == 0) || k == "lionClash" || k == "bossArrival" {
                kick = .init(x:1.6*sin(age*58)*max(0,1-age*6)*gain,y:2*cos(age*63)*max(0,1-age*6)*gain)
            }
        case "hit","hurt","kill","knifeImpact","pursuit","wispImpact","break":
            let big = k == "break"
            let source = e.strikeSource ?? ""
            if e.swordWaveContact == true || source == "guardblade" { color = .steel }
            if source == "sunpin" || source == "sun" { color = .gold }
            if k == "hurt" { color = .danger }
            center = end.offset(0,-min(24,r))
            burst = big ? 19 : (k == "hit" ? 2 : 5)
            spray = !big; falling = source == "smash"; drift = k == "kill" && flame && !falling && color != .steel
            if big || k == "hurt" { lamp(center,big ? 164 : 54,1.2*f*(1-t),big ? .gold : color,4) }
            if e.fallenBoss == true {
                shade = max(shade,0.23*f*(1-t))
                mark(.ripple,end,380*ease,196*ease,0,f*(1-t),.gold,true)
                kick = .init(x:2.4*sin(age*75)*(1-ease),y:2.9*cos(age*61)*(1-ease))
            }
        default: return
        }
        for i in 0..<burst {
            let q = Double(i), b = spray ? a+sin(seed+q*4.8)*0.92 : seed+q*2.4
            let d = reach*(0.48+0.5*abs(sin(seed+q*3.7)))
            let u = 1-pow(1-t,2.3)
            let y = falling ? d*(1.55*t*t-1.58*t) : (drift ? -62*t : 0)
            let p = center.offset(cos(b)*d*u,sin(b)*d*u*(falling ? 0.53 : 1)+y)
            let size = (burst > 8 ? 15.0 : 9.0)*(1-0.65*t)
            mark(drift ? .spark : .shard,p,size,size*0.34,falling ? b+6*t : b,(1-t)*f,color)
        }
    }
}
