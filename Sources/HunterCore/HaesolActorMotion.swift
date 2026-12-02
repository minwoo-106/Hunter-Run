import Foundation

/// 발걸음은 실제 이동 거리에서, 검격은 중단 가능한 전투 시계에서 읽는다.
struct HaesolActorMotion {
    private(set) var stride: Double
    private var previous: HaesolPoint?
    private var lastTime: Double?
    private var lastStep: Double?

    let walkFrameCount: Int
    init(offset: Double = 0, hero: Bool = false) {
        stride = offset
        walkFrameCount = hero ? 8 : 4
    }

    static func cycleDistance(height: Double, hero: Bool) -> Double {
        hero ? 104 : max(40, height * 1.05)
    }
    mutating func moved(to point: HaesolPoint, time: Double, cycle: Double, stepping: Bool) {
        guard time != lastTime else { return }
        defer { previous = point; lastTime = time }
        guard stepping, let previous else { lastStep = nil; return }
        let distance = hypot(point.x - previous.x, point.y - previous.y)
        if distance > 0.02 && distance < cycle {
            stride = (stride + distance / cycle).truncatingRemainder(dividingBy: 1)
            lastStep = time
        } else { lastStep = nil }
    }

    static func recoil(_ hit: HaesolHit?, reduced: Bool) -> Double {
        guard !reduced, let hit, hit.kind == "hurt" || hit.kind == "hit" else { return 0 }
        let t = (hit.lifetime - hit.remaining) / 0.15
        guard t >= 0, t < 1 else { return 0 }
        let sign = hit.to.x >= hit.from.x ? 1.0 : -1.0
        return sign * min(1, (t + 0.025) / 0.18) * (1 - t) * (1 - t)
    }

    func frame(at time: Double, reduced: Bool) -> Int? {
        guard !reduced else { return nil }
        guard lastStep != nil else { return nil }
        return min(walkFrameCount - 1, max(0, Int(stride * Double(walkFrameCount))))
    }
}
