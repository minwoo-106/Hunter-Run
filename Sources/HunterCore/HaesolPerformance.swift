import Foundation

struct HeroPose: Codable, Equatable {
    var frame = 11
    var facing = 1.0
    var angle = 0.0
    var lift = 0.0
    var hair = 0.0
    var hem = 0.0
    var blade = 0.0
    var lean = 0.0
    var bend = 0.0
    var stride = 0.0
    var moving = false
    var flash = 0.0
    var plant = 0.0
    var kneel: Int?
    // 발을 고정하고 무릎, 어깨, 칼자루를 기준으로 끝단만 움직인다.
    func vertex(x:Double,y:Double) -> SIMD2<Float> {
        let head = min(1,max(0,(y-0.62)*4))
        let trailing = min(1,max(0,(0.43-x)*8))
        let grip = max(0,x-0.46)
        let behind = trailing*max(0,1-abs(y-0.43)*7)
        let waist = sin(min(1,y*1.8) * .pi/2)
        let foot = max(0,1-y*3.3)
        // 검신에는 손잡이를 중심으로 한 일정한 기울기만 전달한다.
        let body = max(0,min(1,(0.59-x)*10))
        let dx = lean + body*(-plant*foot*6+lean*(waist-1) + hair*head*trailing + hem*behind - bend*0.34*sin(y * .pi*1.6))
        let dy = blade*grip+hair*head*trailing*0.42+hem*behind*0.55-bend*(1+body*(waist-1))
        return .init(Float(x+dx/166),Float(y+dy/83))
    }
}

struct HaesolPerformance {
    private var old: HaesolPoint?
    private var clock: Double?
    private var speed = 0.0
    private var turn = -2.0
    private var transition = -2.0
    private var target = 1.0
    private var follow = SIMD3<Double>.zero
    private var velocity = SIMD3<Double>.zero
    private(set) var pose = HeroPose()

    mutating func sample(_ player:HaesolPoint, time:Double, age:Int, events:[HaesolHit], reduced:Bool, ending:Bool? = nil, progress:Double = 0) {
        guard clock != time || reduced || ending != nil else { return }
        let dt = max(0.001,min(0.1,time-(clock ?? time)))
        let prev = old ?? player
        let distance = player.distance(to:prev)
        let dx = player.x-prev.x
        old = player
        clock = time
        if reduced {
            pose = HeroPose(facing:dx == 0 ? pose.facing : (dx > 0 ? 1 : -1))
            target = pose.facing
            speed = 0
            follow = .zero
            velocity = .zero
            turn = -2
            transition = -2
            return
        }
        let moving = distance > 0.05 && distance < 70
        if moving != pose.moving { transition = time }
        if moving && abs(dx) > max(0.08,distance*0.12) {
            let next = dx > 0 ? 1.0 : -1.0
            if target != next { target = next; turn = time }
        }
        let swivel = time-turn
        if swivel >= 0.045 { pose.facing = target }
        let energy = age == 22 ? 1.16 : age == 25 ? 1 : 0.83
        let inertia = max(0,1-(time-transition)/0.22)
        let brake = max(0,1-swivel/0.2)
        speed += ((moving ? min(1.35,distance/dt/170) : 0)-speed)*min(1,dt*12)
        let cycle = age == 22 ? 96.0 : age == 25 ? 104 : 114
        if moving { pose.stride = (pose.stride+distance/cycle).truncatingRemainder(dividingBy:1) }
        let phase = pose.stride*2 * .pi
        let breath = sin(time*3.45)
        pose.moving = moving
        pose.frame = moving ? Int(pose.stride*8) : 11
        pose.angle = energy*(0.038*speed+0.043*inertia*(moving ? 1 : -1)-0.075*brake)
        pose.lift = speed*pow(sin(phase),2)*2.05*energy
        pose.hair = 1.25*energy*(1.6*breath+speed*(2.3*cos(phase*2-0.9)-3.6)+brake*5.4)
        pose.hem = speed*(sin(phase-1.2)*2.6-2.2)+brake*4
        pose.blade = (age == 28 ? 13 : 9)*(speed*sin(phase*2-0.75)+0.27*breath+brake)
        pose.lean = (moving ? 1.8 : -0.6)*inertia+0.7*breath
        pose.bend = 6*brake+2.6*inertia+0.74*breath
        // 8장의 원화 사이에서 발의 접지와 뒷발 회수를 각각 한 박자씩 보간한다.
        if moving {
            let halfStep = (pose.stride*8).truncatingRemainder(dividingBy:1)
            pose.plant = (halfStep-0.5)*energy
        } else { pose.plant = 0 }
        pose.flash = 0
        pose.kneel = nil
        if brake > 0.64 { pose.frame = 8 }
        if let hit = events.last(where: { $0.kind == "hurt" }) {
            let q = max(0,1-(hit.lifetime-hit.remaining)/0.20)
            let force = q*q*energy*(hit.damage >= 10 ? 1.45 : 1)
            pose.bend += force*6
            pose.angle += force*0.13*(hit.from.x < player.x ? 1 : -1)*pose.facing
            pose.flash = q*0.35
        } else if let e = events.last(where: { ["awakening","level"].contains($0.kind) }) {
            let t = 1-e.remaining/e.lifetime
            switch e.kind {
            case "awakening":
                if !moving { pose.frame = t < 0.18 ? 8 : 9 }
                pose.lean -= 3*sin(t * .pi)
                pose.blade += 7*sin(t * .pi)
            default: pose.lift += sin(t * .pi)*2
            }
        }
        // 입력과 충돌 위치를 유지한 채 예고와 폭발 시계에 맞춰 도약하고 착지한다.
        if let cue = events.last(where: { $0.kind == "sunBeam" || $0.kind == "sun" }) {
            let age = cue.lifetime-cue.remaining
            if cue.kind == "sunBeam" {
                let u = min(1,age/0.46)
                let leap = max(0,(u-0.26)/0.74)
                pose.frame = u < 0.26 ? 8 : 9
                pose.bend = 7*sin(min(1,u/0.26) * .pi)
                pose.lift = 32*sin(leap * 2.77)
                pose.angle = -0.27*sin(leap * .pi)
                pose.hair = -7*leap
                pose.blade = 19*leap
                pose.plant = 0
            } else if age < 0.42 {
                let recover = max(0,1-age/0.42)
                pose.frame = age < 0.22 ? 10 : 8
                pose.angle = 0.085*recover
                pose.lift = 12*max(0,1-age/0.065)
                pose.bend = 7*recover*min(1,age/0.08)
                pose.hair = -8*recover
                pose.blade = -12*recover
                pose.plant = 0
            }
        }
        // 각 부위의 응답 속도를 분리해 제동 후에도 여운을 남긴다.
        let stop = moving ? 0 : inertia
        let weight = age == 28 ? 1.24 : 1.0
        let impulse = speed*cos(phase*2)
        pose.bend += 1.3*max(0,impulse)*energy
        let goal = SIMD3(pose.hair + 3.1*stop - 1.4*impulse,
                         pose.hem + 3.5*stop + 1.7*sin(phase*2)*speed,
                         pose.blade - weight*(10*stop+4*impulse+17*pose.flash))
        let frequency = SIMD3(25.0/weight, 31.0, 27.0/weight)
        let steps = max(1,Int(ceil(dt*120)))
        let h = dt/Double(steps)
        for _ in 0..<steps {
            velocity += ((goal-follow)*frequency - velocity*1.16)*frequency*h
            follow += velocity*h
        }
        pose.hair = max(-9,min(9,follow.x))
        pose.hem = max(-6,min(6,follow.y))
        pose.blade = max(-25,min(25,follow.z))
        if let won = ending {
            let u = min(1,max(0,progress))
            if won {
                pose.frame = u < 0.59 ? 9 : 11
                pose.bend = 2*sin(u * .pi)
                pose.lean = -2
                pose.angle = -0.05
                pose.blade = 8*sin(u * .pi*2)
            } else {
                pose.frame = 11
                if u >= 0.14 {
                    let row = age == 22 ? 0 : age == 25 ? 1 : 2
                    let step = u < 0.31 ? 0 : u < 0.55 ? 1 : 2
                    pose.kneel = row*3+step
                    let settle = max(0,u-0.55)
                    pose.angle = step == 0 ? (u-0.14)*0.38 :
                        step == 1 ? (u-0.31)*0.31 : 0.055*sin(settle*27)*exp(-settle*9)
                } else {
                    pose.bend = 4*u/0.14
                    pose.angle = 0.55*u
                }
            }
        }
    }
}

extension HaesolAtmosphere {
    static func frame(_ run:HaesolBattle, visible:CGRect, pose:HeroPose, reduced:Bool, strength:Double, party:Double) -> Self {
        let chapter = (run.stageID-1)/6+1
        var result = Self(time:run.elapsed,visible:visible,chapter:chapter,reduced:reduced,strength:strength,party:party)
        if reduced { return result }
        var contacts = 0
        for e in run.effects.reversed() {
            if e.kind == "hit" || e.kind == "kill" { continue }
            result.add(e,player:run.player)
        }
        if let clash = HaesolImpactTerrain.crossing(run.effects) {
            result.add(clash,player:run.player)
            result.mark(.glint,clash.to,235,175,0,clash.remaining/clash.lifetime*strength,.gold)
        }
        result.environment(run)
        for foe in run.enemies {
            if result.marks.count >= 62 { break }
            if let rush = foe.packRush,run.elapsed >= rush.starts,run.elapsed <= rush.ends {
                let u = 0.5+0.5*sin(run.elapsed*17+Double(foe.id))
                result.mark(.smoke,foe.position,34+u*18,16+u*8,u,0.33*strength,.ash,true)
            }
        }
        for e in run.effects.reversed() where e.kind == "hit" || e.kind == "kill" {
            if contacts >= 18 || result.marks.count >= markLimit { break }
            if visible.insetBy(dx:-32,dy:-32).contains(CGPoint(x:e.to.x,y:e.to.y)) {
                result.add(e,player:run.player)
                contacts += 1
            }
        }
        result.weather(chapter:chapter,player:run.player,stride:pose.stride,moving:pose.moving)
        return result
    }
    func lighting(_ point:HaesolPoint) -> (dx:Double,dy:Double,power:Double,hue:StageHue) {
        var x = 0.0, y = 0.0, peak = 0.0, total = 0.0
        var hue = StageHue.fire
        for l in lamps {
            let d2 = point.squaredDistance(to:l.p)
            if d2 >= l.radius*l.radius { continue }
            let d = max(1,sqrt(d2))
            let w = l.power*(1-d/l.radius)
            if w > peak { peak = w; hue = l.hue }
            x += (l.p.x-point.x)/d*w
            y += (l.p.y-point.y)/d*w
            total += w
        }
        let d = max(0.001,hypot(x,y))
        return (x/d,y/d,min(1.15,peak+(total-peak)*0.22),hue)
    }
}
