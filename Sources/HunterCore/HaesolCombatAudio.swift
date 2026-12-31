/// 재생기는 실제로 판정이 끝난 사건만 받는다. 한 박자의 여러 충돌 영역은 하나로 묶는다.
struct HaesolCombatAudio {
    private var nextHeartbeat = 0.0
    mutating func heartbeat(at time: Double, hp: Double, maximum: Double) -> Bool {
        guard hp > 0, hp <= maximum * 0.23, time >= nextHeartbeat else { return false }
        nextHeartbeat = time + 3.5
        return true
    }

    static func bossKey(_ species: Int?, ultimate: Bool) -> String {
        guard let id = species, HaesolBossArsenal.loadout(speciesID: id) != nil else {
            return ultimate ? "HSMeteorImpact" : "HSArmor"
        }
        return "HSBoss\(id)" + (ultimate ? "U" : "N")
    }

    private static let falls = ["HSFallFang", "HSFallSteel", "HSFallFrost", "HSFallDust", "HSFallVoid", "HSFallEmber"]
    static func cues(_ events: [HaesolHit]) -> [String] {
        var result: [String] = []
        var kills = 0, sheet = 0
        var hit = false, focus = false, armor = false
        for event in events {
            let key: String
            switch event.kind {
            case "sunBeam": key = "HSSunCharge"
            case "sun": key = "HSSunrise"
            case "bossImpact": key = bossKey(event.bossSpeciesID, ultimate: event.bossUltimate == true)
            case "eliteArrival": key = "HSEliteIn"
            case "bossArrival" where event.midbossArrival == true: key = "HSMidIn"
            case "allyShield": key = "HSPatrolGuard"
            case "allyArrow": key = "HSPatrolArrow"
            case "allyMage": key = "HSPatrolCrystal"
            case "allyHeal": key = "HSPatrolBloom"
            case "hurt": key = "HSHurt"
            case "revive": key = "HSRevive"
            case "riftOpen", "riftSeal": key = "HSRift"
            case "fieldMagnet": key = "HSMagnet"
            case "fieldChest": key = "HSChest"
            case "salvage": key = "HSFieldCoin"
            case "relicDrop" where event.stationUsed != true: key = "HSRelic"
            case "frost": key = "HSFreeze"
            case "eruption": key = "HSErupt"
            case "level": key = "HSLevel"
            case "awakening": key = "HSAscend"
            case "break" where event.fallenBoss == true: key = "HSCollapse"
            case "break", "slam": armor = true; continue
            case "hit", "kill":
                focus = focus || event.focusedHit == true
                hit = true
                if event.kind == "kill" {
                    kills += 1
                    if let species = event.struckSpecies { sheet = HaesolSpecies(index: species).sheet }
                }
                continue
            default: continue
            }
            if !result.contains(key) { result.append(key) }
        }
        if result.contains("HSSunrise") || result.contains("HSCollapse") { return result }
        if armor { result.append("HSArmor") }
        else if kills >= 3 { result.append("HSHorde") }
        else if focus { result.append("HSCrit") }
        else if kills > 0 { result.append(falls.indices.contains(sheet) ? falls[sheet] : "HSFallFang") }
        else if hit { result.append("HSHit") }
        return result
    }
}

extension HaesolBattle {
    func fieldCues(since previous: Double) -> [String] {
        var keys: [String] = []
        for trap in fieldDevices ?? [] {
            if let end = trap.endsAt, end > previous + trap.kind.duration {
                keys.append(trap.kind == .beacon ? "HSBeacon" : "HSFreeze")
            }
        }
        if let age = fieldPickupAge, age < elapsed - previous {
            switch recentPrize {
            case .heal: keys.append("HSAid")
            case .shield: keys.append("HSWard")
            case .haste, .gem, .fury, .revive: keys.append("HSRelic")
            default: break
            }
        }
        return keys
    }
}
