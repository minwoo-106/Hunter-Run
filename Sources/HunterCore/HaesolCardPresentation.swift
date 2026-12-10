import Foundation

/// 전투에서 제안한 선택지 하나를 그림, 단계, 연계 설명으로 표시한다.
struct HaesolCardPresentation {
    enum Kind: String {
        case risk = "위험 감수", skip = "상자 건너뛰기"
        case newSkill = "신규 기술", upgrade = "기술 강화"
        case newPassive = "보조술 습득", passiveUpgrade = "보조술 강화"
        case awakening = "각성", heal = "회복", bolster = "전투 보강", hold = "각성석 보관"
    }

    let kind: Kind
    let artwork: String
    let name: String
    let level: String?
    let detail: String
    let connection: String?
    var isIngredient: Bool { connection != nil && kind != .awakening }
    var delta: String?
    var warning: String?

    init(_ card: HaesolCard, in battle: HaesolBattle) {
        let id = card.id
        delta = battle.upgradePreview(id)
        warning = battle.slotWarning(id)
        if id.hasPrefix("curse.") {
            kind = id == "curse.open" ? .risk : .skip
            name = card.title
            artwork = id == "curse.open" ? "HSCardAwaken" : "HSCardHold"
            level = nil
            detail = card.detail
            connection = nil
        } else if id.hasPrefix("awaken.") {
            let result = String(id.dropFirst("awaken.".count))
            let recipe = HaesolBattle.awakeningGuide(hasFlame: battle.hasFlame).first {
                $0.title == HaesolBattle.skillName(result, hasFlame: battle.hasFlame)
            }
            kind = .awakening
            if recipe == nil {
                artwork = battle.hasFlame ? "HSCardAwaken" : "HSCardSteelMastery"
            } else {
                let steel = !battle.hasFlame && ["echo", "ripple", "pursuit", "thread"].contains(result)
                artwork = (steel ? "HSCardAwakenSteel" : "HSCardAwaken") + result.capitalized
            }
            name = recipe?.title ?? card.title
            level = nil
            detail = recipe?.detail ?? card.detail
            connection = recipe.map { HaesolBattle.skillName($0.skill, hasFlame: battle.hasFlame) + " + " + HaesolBattle.passiveName($0.passive) }
        } else if HaesolBattle.skillIDs.contains(id) {
            let current = battle.skills[id] ?? 0
            kind = current == 0 ? .newSkill : .upgrade
            switch id {
            case "draw": artwork = battle.hasFlame ? "HSCardSlash" : "HSCardSteelStrike"
            case "orbit": artwork = battle.hasFlame ? "HSCardFlameOrbit" : "HSCardSteelOrbit"
            case "knife": artwork = battle.hasFlame ? "HSCardFlameKnife" : "HSCardKnife"
            default: artwork = "HSCardSkill" + id.capitalized
            }
            name = HaesolBattle.skillName(id, hasFlame: battle.hasFlame)
            level = Self.levelLabel(after: current)
            detail = HaesolBattle.skillDescription(id, hasFlame: battle.hasFlame) ?? card.detail
            connection = HaesolBattle.awakeningGuide(hasFlame: battle.hasFlame).first {
                $0.skill == id && battle.passives[$0.passive] != nil
            }.map { HaesolBattle.passiveName($0.passive) + " → " + $0.title }
        } else if HaesolBattle.passiveIDs.contains(id) {
            let current = battle.passives[id] ?? 0
            kind = current == 0 ? .newPassive : .passiveUpgrade
            artwork = "HSCardPassive" + id.capitalized
            name = HaesolBattle.passiveName(id)
            level = Self.levelLabel(after: current)
            // 게임이 선택한 연계 힌트는 본문에서 분리해 같은 문장을 두 번 읽지 않게 한다.
            if let divider = card.detail.range(of: " · ") {
                detail = String(card.detail[..<divider.lowerBound])
            } else {
                detail = card.detail
            }
            connection = HaesolBattle.awakeningGuide(hasFlame: battle.hasFlame).first {
                    $0.passive == id && battle.skills[$0.skill] != nil && battle.awakenings[$0.skill] == nil
                }.map { HaesolBattle.skillName($0.skill, hasFlame: battle.hasFlame) + " → " + $0.title }
        } else {
            switch id {
            case "recover": kind = .heal; artwork = "HSCardHeal"
            case "hold": kind = .hold; artwork = "HSCardHold"
            case "fortify": kind = .bolster; artwork = "HSCardFortify"
            case "sharpen": kind = .bolster; artwork = "HSCardSharpen"
            default: kind = .bolster; artwork = "HSCardPassive"
            }
            name = card.title
            level = nil
            detail = card.detail
            connection = nil
        }
    }

    private static func levelLabel(after current: Int) -> String {
        current == 0 ? "1단계" : "\(current) → \(current + 1)단계"
    }
}

extension HaesolBattle {
    func upgradePreview(_ id: String) -> String? {
        let n = skills[id] ?? passives[id] ?? 0
        let next = n + 1
        func change(_ label: String, _ unit: String = "", _ f: (Int) -> String) -> String {
            label + " " + (n == 0 ? "" : f(n) + " → ") + f(next) + unit
        }
        func number(_ label: String, _ unit: String = "", _ f: (Int) -> Int) -> String {
            change(label,unit) { String(f($0)) }
        }
        let base = change("기본 위력") { String(format:"%g",17 + Double($0-1)*6 + strikeBonus) }
        let extra: String
        switch id {
        case "draw": extra = number("사거리") { Self.drawReach($0) }
        case "orbit": extra = number("반경") { Self.orbitRadius($0, flame: hasFlame) }
        case "knife": extra = number("최대 투사체","개") { skillCap == 4 ? 1 : 1 + ($0 == 6 ? 4 : $0 / 2) }
        case "scabbard": extra = number("검기 사거리") { Self.swordWaveReach($0) }
        case "stake": extra = number("돌진 거리") { 290 + 38 * $0 }
        case "crescent": extra = number("화염구 반경") { 18 + 4 * $0 }
        case "smash": extra = number("균열 길이") { 128 + 27 * $0 }
        case "lure": return number("소환","마리") { min($0,5) } + " · " + change("지속","초") { String(format:"%.2f",2.5 + Double($0)*0.24) }
        case "sunpin": extra = number("반경") { 30 + 20 * ($0-1) }
        case "guardblade": extra = change("반격 대기","초") { String(format:"%.2f",max(1,3.8 - Double($0)*0.45)) }
        case "sunset": return number("낙하","개") { $0 } + " · " + number("반경") { 52 + $0 * 10 }
        case "afterimage": return number("잔상 위력","%") { $0 * 30 }
        case "focus": return number("연속 타격 보너스","%") { $0 * 22 }
        case "resonance": return number("파문 위력","%") { $0 * 23 }
        case "silk": return number("속박 연장","%") { $0 * 25 }
        case "brace": return number("피해 감소","%") { $0 * 12 }
        case "magnet": return number("흡수 반경 증가") { $0 * 35 }
        case "sharpen": return "기본 위력 +1.5"
        default: return nil
        }
        return base + " · " + extra
    }

    func slotWarning(_ id: String) -> String? {
        let guide = Self.awakeningGuide(hasFlame:hasFlame)
        if Self.passiveIDs.contains(id), passives[id] == nil, passives.count == slotCount-1 {
            let blocked = guide.filter { skills[$0.skill] != nil && awakenings[$0.skill] == nil &&
                passives[$0.passive] == nil && $0.passive != id }
            if !blocked.isEmpty { return "마지막 보조술 칸 · " + blocked.map(\.title).joined(separator:" / ") + " 불가" }
        }
        if Self.skillIDs.contains(id), passives.count == slotCount, awakenings[id] == nil,
           !guide.contains(where: { $0.skill == id && passives[$0.passive] != nil }) {
            return "보조술 칸이 가득 차 이번 전투에서 각성 불가"
        }
        return nil
    }
}
