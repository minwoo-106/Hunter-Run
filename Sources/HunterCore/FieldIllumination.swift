import Foundation

/// 전투 시계와 기존 탄도에서 광원을 구한다. 조명은 판정과 몬스터 위치를 변경하지 않는다.
struct FieldIllumination {
    let strength: Double
    let orbCenter: HaesolPoint?
    private let reach: Double
    private let sunCenter: HaesolPoint?
    private let front: Double
    private let band: Double
    private let heat: Double

    init(orb: HaesolHit?, sun: HaesolHit?, strength: Double) {
        self.strength = strength
        if let orb, orb.lifetime > 0 {
            let u = min(1, max(0, (1 - orb.remaining / orb.lifetime) / 0.80))
            orbCenter = orb.from.offset((orb.to.x-orb.from.x)*u, (orb.to.y-orb.from.y)*u-20)
            reach = max(82, orb.radius * 5.5)
        } else {
            orbCenter = nil
            reach = 0
        }
        sunCenter = sun?.to
        let age = max(0, (sun?.lifetime ?? 0) - (sun?.remaining ?? 0))
        let travel = min(1, max(0, (age - 0.065)/0.46))
        front = (sun?.radius ?? 0) * (0.08 + 0.92 * (1 - pow(1-travel, 2.4)))
        band = max(45, (sun?.radius ?? 0)*0.21)
        heat = min(1,age/0.07) * max(0, 1 - max(0,age-0.46)/0.60)
    }

    func sample(at point: HaesolPoint) -> (dx: Double, dy: Double, power: Double) {
        var dx = 0.0, dy = 0.0, power = 0.0
        func add(_ source: HaesolPoint, distance: Double, weight: Double) {
            dx += (source.x-point.x)/max(1,distance)*weight
            dy += (source.y-point.y)/max(1,distance)*weight
            power += weight
        }
        if strength > 0, let center = orbCenter {
            let d = center.distance(to:point)
            if d < reach { add(center, distance:d, weight:1.35 * (1-d/reach)) }
        }
        if strength > 0, let center = sunCenter, heat > 0 {
            let d = center.distance(to:point)
            let crossing = abs(d-front)/band
            if crossing < 1 { add(center, distance:d, weight:1.5 * heat * (1-crossing)) }
        }
        let length = max(0.001, hypot(dx,dy))
        return (dx/length,dy/length,min(1.35,power)*strength)
    }
}
