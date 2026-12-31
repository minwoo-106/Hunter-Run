import Foundation

enum HaesolScore: String, CaseIterable {
    case camp = "HSMusicCamp"
    case story = "HSMusicStory"
    case tension = "HSMusicTension"
    case patrol = "HSMusicPatrol"
    case depot = "HSMusicDepot"
    case viaduct = "HSMusicViaduct"
    case harbor = "HSMusicHarbor"
    case plaza = "HSMusicPlaza"
    case citadel = "HSMusicCitadel"
    case rank = "HSMusicRank"
    case boss = "HSMusicBoss"

    static func battle(_ stage: HaesolStage, bossActive: Bool) -> Self {
        if bossActive { return .boss }
        if stage.isSpecial { return .rank }
        switch stage.chapter {
        case 2: return .depot
        case 3: return .viaduct
        case 4: return .harbor
        case 5: return .plaza
        case 6: return .citadel
        default: return .patrol
        }
    }
}

/// 단계별 투사체 수와 관계없이 한 시전에서 한 기술음만 선택한다.
enum HaesolSkillAudio {
    static func cues(kinds: Set<String>, forms: [String: String], flame: Bool) -> [String] {
        var result: [String] = []
        for kind in kinds {
            let key: String
            switch kind {
            case "draw":
                if forms["draw"] == "echo" { key = flame ? "HSFormEcho" : "HSFormSteelEcho" }
                else { key = flame ? "HSCastDraw" : "HSSlash" }
            case "orbit":
                if forms["orbit"] == "ripple" { key = flame ? "HSFormRipple" : "HSFormSteelRipple" }
                else { key = flame ? "HSCastOrbit" : "HSOrbit" }
            case "ripple" where flame: key = "HSFormRipple"
            case "knife":
                switch forms["knife"] {
                case "thread": key = flame ? "HSFormThread" : "HSFormSteelThread"
                case "pursuit": key = flame ? "HSFormPursuit" : "HSFormSteelPursuit"
                default: key = flame ? "HSCastKnife" : "HSKnife"
                }
            case "splitKnife": key = "HSFormPursuit"
            case "scabbard": key = "HSCastScabbard"
            case "breakout": key = "HSFormBreakout"
            case "lionCharge": key = "HSCastStake"
            case "lionFlank": key = "HSFormTriangle"
            case "lionRoar": key = "HSFormChain"
            case "crescent": key = "HSCastCrescent"
            case "crosswind": key = "HSFormCrosswind"
            case "worldRoll": key = "HSFormMoonpierce"
            case "smash": key = "HSCastSmash"
            case "quake": key = "HSFormQuake"
            case "lure": key = forms["lure"] == "snare" ? "HSFormSnare" : "HSCastLure"
            case "sunpin": key = forms["sunpin"] == "starfall" ? "HSFormStarfall" : "HSCastSunpin"
            case "guardblade": key = forms["guardblade"] == "mirror" ? "HSFormMirror" : "HSCastGuardblade"
            // 낙하음 시작 0.58초 뒤에 첫 충돌음이 들어 있다. 착지 때는 진동만 처리한다.
            case "solarDrop": key = forms["sunset"] == "corona" ? "HSFormCorona" : "HSCastSunset"
            default: continue
            }
            if !result.contains(key) { result.append(key) }
        }
        return result
    }

    // 균열은 여러 프레임에 걸쳐 전진하고, 운석은 최대 12발이 0.064초 간격으로 충돌한다.
    static func burstInterval(_ key: String) -> TimeInterval? {
        switch key {
        // 맵 가장자리에서는 두 사자의 진입이 최대 약 0.60초 어긋난다. 음원 하나에 두 포효가 들어 있다.
        case "HSFormTriangle": return 0.68
        case "HSCastSunset", "HSFormCorona": return 0.92
        case "HSCastSmash", "HSFormQuake": return 0.5
        default: return nil
        }
    }
}

struct HaesolStoryVoices: Decodable {
    struct Clip: Decodable { let key: String; let text: String; let role: String }
    let clips: [Clip]

    func recording(for line: HaesolLine) -> String? {
        guard line.speaker == "해솔" else { return nil }
        return clips.first { $0.role == "haesol" && $0.text == line.text }?.key
    }
}
