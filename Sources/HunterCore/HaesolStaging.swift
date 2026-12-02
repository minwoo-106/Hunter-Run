import Foundation

/// 스탠딩의 좌우 자리를 고정한다. 0은 방송·서술, 1은 해솔, 2는 상대방이다.
public struct HaesolStaging: Equatable {
    public let leftArt: String?
    public let rightArt: String?
    public let speakerSide: Int
    public var sceneArt: String? = nil
}

extension HaesolStage {
    private static let roles = [
        "전사": "Warrior", "궁수": "Archer", "마법사": "Mage", "성직자": "Cleric",
        "접수원": "Registrar", "관리인": "Caretaker", "심사관": "Examiner",
        "견습 통신원": "Operator", "통신원": "Operator"
    ]

    /// 각 줄의 첫 글자는 발화자, 둘째는 청자의 연기. 진행 인덱스는 기존 세이브와 같은 대사 순번이다.
    /// n 기본, s 놀람, f 분노·단호함, w 미소·안도. 서술 줄은 왼쪽·오른쪽 순이다.
    static let expressionTracks: [(String, String)] = [
        ("ns ww nn ss ww ww", "nn wn wn sn ww ww"),
        ("nn nn nn", "nn nn ws nw ww"),
        ("fs sn fn sn", "ww ww sw fs sw"),
        ("fn sn fn", "ww ww wn wn ww"),
        ("sn fn fw sn nn", "nn nn wn ws nw sw"),
        ("nn fn nn fn", "ww sw ww wn ns sw ww sf sf ff ff fs ss nw ww"),
        ("sn nn nn", "wn ww wn nw sw"),
        ("fs nn fn fw", "ww wn ss ww ww"),
        ("fn sn fn", "sn fn fn nw nn"),
        ("nn ns fn", "nw nw ww fw ss"),
        ("nn sn fn fn wn", "sn nw ww"),
        ("fn fn fn", "sn ww wn ww fn sn ww"),
        ("ww ww nn fn", "sn nw ww wn ww"),
        ("fn sn fn", "ww nw sw nn nn wn"),
        ("nn nn fn", "nn nw ww sn ww"),
        ("nn nw ww wn", "wn nw nn nn fn"),
        ("nn wn fw", "wn sn ww nn sw ww"),
        ("fn fn sn ww", "nn fn ww sw fn fn fw"),
        ("fn wn nn", "nn sn nn ww nn wn"),
        ("fn fn fw", "wn nn ww ww ww"),
        ("sn fn wn", "nn ns ww nn nn ww"),
        ("nn fs fn", "nw sn nn nn ww"),
        ("nn wn sn", "ns sn fn nn wn"),
        ("fs ff sn fn", "ss fn nn wn ww sw ww ww"),
        ("sn wn wn ww", "nn fn ww ww wn fn ww"),
        ("nn fn wn", "nn fn ww nn sn ww"),
        ("fn ss ww", "nn wn ww nn fn ww"),
        ("nn fn wn", "nn ww ww wn ww"),
        ("fn sn nn", "fn fn nn ss fn fn"),
        ("fn nn sn fn", "wn nn wn ww nn ww ww"),
        ("ww ww ww wn", "sn wn ww nw wn ww"),
        ("ww ww wn", "nn ww ww nn wn ww"),
        ("fn sn fn", "fn nn fn nn nn wn"),
        ("nw nn ww", "nn nn wn wn sw ww"),
        ("ww sn ww", "nw ww sw ww ww sn ww"),
        ("fn ff fn ff fn fn fn", "ss fs fn fs sn wn ff fs sn fs fn")
    ]

    public func staging(after: Bool, at index: Int) -> HaesolStaging {
        let lines = after ? outro : intro
        let none = HaesolStaging(leftArt: nil, rightArt: nil, speakerSide: 0)
        guard lines.indices.contains(index), Self.expressionTracks.indices.contains(id - 1) else { return none }
        let tracks = Self.expressionTracks[id - 1]
        let cues = (after ? tracks.1 : tracks.0).split(separator: " ")
        guard cues.indices.contains(index) else { return none }
        let speaker = lines[index].speaker
        let side = speaker == "해솔" ? 1 : (Self.roles[speaker] == nil ? 0 : 2)
        // 직전까지 함께 있던 인물을 유지하고, 첫 줄이 해솔이면 해당 장면에서 곧 응답할 인물을 먼저 세운다.
        let other = lines[...index].reversed().compactMap { Self.roles[$0.speaker] }.first
            ?? lines.dropFirst(index + 1).compactMap { Self.roles[$0.speaker] }.first
        let cue = cues[index]
        let leftMood = side == 2 ? cue.last : cue.first
        let rightMood = side == 2 ? cue.first : cue.last
        // 마지막 후일담의 여덟 번째 컷부터 전체 원화. 재개와 재독도 같은 컷 번호를 사용한다.
        if after && id == 36 && index >= 7 {
            return HaesolStaging(leftArt: nil, rightArt: nil, speakerSide: side, sceneArt: "HSCorruptionFinale")
        }
        let left = "HSStandHaesol\(age)" + Self.expression(leftMood)
        return HaesolStaging(leftArt: left, rightArt: other.map { "HSStand" + $0 + Self.expression(rightMood) }, speakerSide: side)
    }

    static func expression(_ cue: Character?) -> String {
        switch cue {
        case "s": return "Surprise"
        case "f": return "Firm"
        case "w": return "Warm"
        default: return "Calm"
        }
    }
}
