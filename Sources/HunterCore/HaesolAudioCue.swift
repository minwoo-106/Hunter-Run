import Foundation

enum HaesolScore: String {
    case camp = "HSMusicCamp"
    case story = "HSMusicStory"
    case tension = "HSMusicTension"
    case patrol = "HSMusicPatrol"
    case rank = "HSMusicRank"
}

struct HaesolStoryVoices: Decodable {
    struct Clip: Decodable { let key: String; let text: String; let role: String }
    let clips: [Clip]

    func recording(for line: HaesolLine) -> String? {
        guard line.speaker == "해솔" else { return nil }
        return clips.first { $0.role == "haesol" && $0.text == line.text }?.key
    }
}
