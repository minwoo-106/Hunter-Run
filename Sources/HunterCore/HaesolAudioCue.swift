import Foundation

enum HaesolScore: String {
    case camp = "HSMusicCamp"
    case story = "HSMusicStory"
    case tension = "HSMusicTension"
    case patrol = "HSMusicPatrol"
    case rank = "HSMusicRank"
}

enum HaesolVoiceCue: String, CaseIterable {
    case attack = "HSVoiceAttack", go = "HSVoiceGo", hurt = "HSVoiceHurt", grit = "HSVoiceGrit"
    case oops = "HSVoiceOops", wonder = "HSVoiceWonder", laugh = "HSVoiceLaugh", sob = "HSVoiceSob"
    case ultimate = "HSVoiceUltimate"

    static func reaction(to line: HaesolLine, staging: HaesolStaging?) -> Self? {
        guard line.speaker == "해솔" else { return nil }
        if line.text.hasPrefix("어?") || line.text.contains(" 어?") || line.text.hasPrefix("어,") { return .wonder }
        if line.text.hasPrefix("이런!") { return .oops }
        if staging?.leftArt?.hasSuffix("Surprise") == true { return .wonder }
        if staging?.leftArt?.hasSuffix("Warm") == true && line.text.contains("웃") { return .laugh }
        if line.text.contains("와, 살았다") { return .laugh }
        return nil
    }
}

/// 전투 시계가 멈추면 기합 간격도 멈춘다. 적 명중과 해솔 피격을 구분한다.
struct HaesolCombatVoices {
    private var nextAttack = 2.0
    private var nextHurt = 0.0
    private var nextSpoken = 0.0
    private var attackCount = 0
    private var hurtCount = 0

    mutating func next(events: Set<String>, at time: Double) -> HaesolVoiceCue? {
        if events.contains("sunBeam") {
            nextSpoken = time + 2.5
            return .ultimate
        }
        guard time >= nextSpoken else { return nil }
        if events.contains("hurt"), time >= nextHurt {
            let clips: [HaesolVoiceCue] = [.hurt, .grit, .oops]
            let cue = clips[hurtCount % clips.count]
            hurtCount += 1
            nextSpoken = time + 2.0
            nextHurt = time + 6.5
            return cue
        }
        guard time >= nextAttack,
              !events.isDisjoint(with: ["draw", "echo", "duel", "smash", "crescent", "orbit", "knife", "sunset"]) else { return nil }
        let cue: HaesolVoiceCue = attackCount.isMultiple(of: 2) ? .attack : .go
        nextAttack = time + (attackCount.isMultiple(of: 2) ? 13 : 10)
        nextSpoken = time + 0.75
        attackCount += 1
        return cue
    }
}
