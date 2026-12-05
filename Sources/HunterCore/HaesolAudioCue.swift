import Foundation

enum HaesolScore: String {
    case camp = "HSMusicCamp"
    case story = "HSMusicStory"
    case tension = "HSMusicTension"
    case patrol = "HSMusicPatrol"
    case rank = "HSMusicRank"
}

enum HaesolVoiceCue: String, CaseIterable {
    case oops = "HSVoiceOops", wonder = "HSVoiceWonder", laugh = "HSVoiceLaugh"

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
