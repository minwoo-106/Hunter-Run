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
        ("nn wn nw sn ns ww wn nn nf sn nn fn fn nn nn wn ww sn wn ss sf ff", "fn sn wn sn ww ww nn nn sn fn fn"),
        ("nn nn nn sn sn fn nn ss ff", "nn sn fn nn sn fn ss fn nn wn ff"),
        ("fs ss fn nn nw fn ww", "wn sn nw wn nn sn fn fn"),
        ("nn sn ss ss fn ff", "wn wn sn ww ww nn sn fn"),
        ("nn fn nn nn fn wn ff ss", "wn sn fn fn nn fn nn nw ww"),
        ("nn nn wn ww ss wn sf ff fs ff", "ff fn fs sf ff ss ss ss nn wn ww nw ww wn"),
        ("nn nn fn nn fn sn", "wn nn nn sn ww wn sn"),
        ("fn ss ss wn nn fn fn", "wn nn sn sn fn nn fn"),
        ("nn nw wn sn sf ff", "nn fn nn wn ww ww"),
        ("nn sn nn nn fn ff", "wn nn fn nn sf fs"),
        ("fn ff sn nw nn ff", "fn fn nn sn wn nn wn fn"),
        ("fn nn wn nn fn sn nw", "nn ss ss ww sw wn wn wn ww ww"),
        ("nn wn ww fn nn fn fn", "wn wn nn sn fn nn nn"),
        ("nn nn fn wn sn ww", "wn sn nn fn nw wn ww"),
        ("nn nn fn ss ff", "wn sn nn fn nn fn fn nn"),
        ("nn nn sn sf ff", "nn sn fn nn nn sn fn"),
        ("nn nn fn sn wn ww", "wn ww fn nn nn sn fn"),
        ("fn sn nn fn nn wn ff", "ff nn ww ww wn nn wn ww"),
        ("nn nn fn fn sn nf nn wn", "wn wn sn ns nn nf ff"),
        ("nn nn fn sn fn ff", "nn sn nn fn wn ww ss"),
        ("nn nn nn sf fn ss ff", "fn nn sn wn nn nf fn"),
        ("nn nn fn wn fn ff", "ww ss ww wn sn wn nf"),
        ("nn nn nf fn sf wn ww", "fn nn nn sn nf fn nn"),
        ("fn fn nn wn wn nn ff", "nn ff sn ww ww ww wn wn ww ww"),
        ("nn ww wn wn sf sf ff", "nn nn fn fn sn nf ff"),
        ("nn sn fn fn nn ff", "wn ww nn nn fn ff"),
        ("fn sn ss sf fn fn", "nn nn fn ff fn ff"),
        ("fn nn sn fn nn ww", "fn wn nn sf nf ff fn"),
        ("nn nn nn nn fn fn ff", "fn nn nn sn ff ff wn"),
        ("ff sn fn fn fn ss ff", "wn nn sn sn nn fs fn"),
        ("nn nn nn fn sn fn ff", "nn sn sn fn nn wn"),
        ("nn sn sn wn nn fn", "wn ww nn ww fn fn"),
        ("nn sn fn nn wn ff", "wn nn sn ww ww ff ss"),
        ("fn nf nn fn wn ww ff", "ff fn sn nn fn fn"),
        ("ff fn nn wn sn ww", "wn nn sn ww ww ww wn nf fn"),
        ("nn ff fn ff fn fn nn nn fn wn wn", "nn sn sf ff ff sf ff ss ff nn nn"),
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
