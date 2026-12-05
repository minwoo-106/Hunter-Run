import Foundation

/// 전투에서 제안한 선택지 하나를 그림, 단계, 연계 설명으로 표시한다.
struct HaesolCardPresentation {
    enum Kind: String {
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

    init(_ card: HaesolCard, in battle: HaesolBattle) {
        let id = card.id
        if id.hasPrefix("awaken.") {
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
                connection = HaesolBattle.awakeningGuide(hasFlame: battle.hasFlame).first {
                    $0.passive == id && battle.skills[$0.skill] != nil && battle.awakenings[$0.skill] == nil
                }.map { HaesolBattle.skillName($0.skill, hasFlame: battle.hasFlame) + " → " + $0.title }
            } else {
                detail = card.detail
                connection = nil
            }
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
