import Foundation

/// 기존 완료 작전에서 해금을 계산한다. 본편의 대사 순번이나 개인 저장 항목을 사용하지 않는다.
public struct HaesolBondStory: Identifiable {
    public let unlockStage: Int
    public let title: String
    public let lines: [HaesolLine]
    private let frames: [HaesolStaging]

    public var id: Int { unlockStage }
    public var stage: HaesolStage { HaesolCampaign.stages[unlockStage - 1] }
    public func available(in profile: HaesolProfile) -> Bool { profile.cleared.contains(unlockStage) }

    public func staging(at index: Int) -> HaesolStaging {
        guard frames.indices.contains(index) else { return .init(leftArt: nil, rightArt: nil, speakerSide: 0) }
        return frames[index]
    }

    // 대사마다 발화 위치, 해솔의 표정, 상대 표정을 각각 지정한다.
    private init(_ unlock: Int, _ title: String, _ other: String, _ role: String, _ dialogue: String) {
        self.unlockStage = unlock
        self.title = title
        let age = HaesolCampaign.stages[unlock - 1].age
        var lines: [HaesolLine] = [], frames: [HaesolStaging] = []
        for raw in dialogue.split(separator: "\n") {
            let fields = raw.split(separator: "|", maxSplits: 1)
            precondition(fields.count == 2)
            let cue = Array(fields[0])
            precondition(cue.count == 3 && "LR".contains(cue[0]) && "nsfw".contains(cue[1]) && "nsfw".contains(cue[2]))
            let left = cue[0] == "L"
            lines.append(.init(speaker: left ? "해솔" : other, text: String(fields[1])))
            frames.append(.init(leftArt: "HSStandHaesol\(age)" + HaesolStage.expression(cue[1]),
                                rightArt: "HSStand" + role + HaesolStage.expression(cue[2]),
                                speakerSide: left ? 1 : 2))
        }
        self.lines = lines
        self.frames = frames
    }

    public static let all: [Self] = [
        .init(3, "앞치마 주머니", "전사", "Warrior", """
        Lsn|도겸 씨, 앞치마 끈이 방패에 묶였어요. 지금 일어서면 수저통도 같이 가요.
        Rns|어, 잠깐. 엄마 오기 전에 국수 두 그릇만 말아 드리려고 했는데.
        Lwn|도겸 씨 여기서도 일해요? 손님들이 저한테까지 주문하시는데요?
        Rnn|고등학생 때 토요일마다. 저 끝자리 할머니는 파 빼고, 맞은편 아저씨는 국물 따로.
        Lsn|그럼 제가 받을게요. 할머니는 파 빼고…… 어? 오늘은 파 많이 달라시는데요?
        Rsn|이가 안 좋으셔서 늘 빼셨거든. 잠깐 물어볼까?
        Lwn|벌써 물어봤어요. 새로 맞춘 이 자랑하시더라고요. 엄청 가지런해요.
        Rnw|내가 여기 안 온 게 꽤 됐구나. 앞치마는 어제 벗어 둔 것 같았는데.
        Lnn|주머니에 종이 있네요. 옛날 주문표예요?
        Rnf|응. 주문도 잘 못 외우던 때라 단골들 드시는 것까지 다 적어 놨네.
        Lww|뒤집어 써요. 오늘은 파 많이. 그리고 저 앞 테이블은 국수 하나에 앞접시 둘.
        Rww|손님, 처음 오신 분치고 주문을 너무 잘 받으시는데요.
        Lww|저도 사실 손님인데요. 제 국수는 언제 나와요?
        Rww|방금 나왔다. 앞치마는 풀어 주고 먹어라. 나 아직 여기 묶여 있어.
        """),
        .init(9, "막차를 기다리는 사람", "궁수", "Archer", """
        Rfn|여기선 발 좀 살살. 녹음기 켜 놨어.
        Lsn|무슨 소리 녹음해요? 저 방금 재채기도 참았어요.
        Rnn|막차 들어오기 전에 안내음 나오는 거 알아? 내일부터 새 걸로 바뀐대.
        Lwn|따단, 따다단 하는 거요? 우리 학교 종이랑 비슷하네.
        Rnw|우리 집이 역 바로 뒤잖아. 저 소리만 나면 동생이 현관까지 나와 있더라. 내가 막차 타고 오니까.
        Lsn|어, 지금이다. ……아. 제 가방 지퍼 소리도 들어갔겠네요.
        Rnf|아니, 열차 소리밖에 안 들려. 오늘이 마지막인데 한 번을 제대로 못 담았네.
        Lnn|잠깐만요. 그럼 동생분이 진짜 기다린 건 시우 씨 목소리 아니에요?
        Rns|내 목소리? 내가 집에 오면 맨날 하는 소리가 씻고 자라는 소린데?
        Lww|딱 좋네요. 집에 들어왔다고 생각하고 해 봐요. 제가 동생 할게요.
        Rnn|……야, 나 왔다! 아직도 안 잤어? 이리 와 봐. 붕어빵 사 왔어.
        Lws|풉. 씻고 자라면서요! ……어, 이거 녹음됐어요?
        Rww|켰어. 마지막에 네 웃음도 들어갔네. 그건 잘라 줄까?
        Lww|그냥 둬요. 근데 저도 붕어빵 먹고 싶어졌어요. 역 앞에 아직 하려나?
        Rww|지금 뛰면 돼. 녹음기 좀 챙겨 줘. 내가 먼저 가서 줄 설게!
        """),
        .init(15, "빗물에 지워지는 전시회", "마법사", "Mage", """
        Lsn|은재 씨, 저 기둥에 있는 파란 고래 봤어요? 어제는 꼬리까지 있었는데.
        Rnf|내가 지웠어요. 물 높이 재는 눈금이랑 겹쳐서. 그림인 줄은 몰랐어요.
        Lnn|어쩐지 애가 분필 들고 한참 서 있더라고요. 엄마한테 꼬리를 보여주려고 했다면서.
        Rfn|눈금은 가리면 안 돼요. 그래도…… 어디까지가 꼬리였죠?
        Lnn|제가 그리면 고등어 돼요. 아이한테 종이 가져다주면 어때요?
        Rns|여기 바람이 세서 날아갈 텐데. 잠깐만요. 제 지도 뒷면이 비었네요.
        Lss|그거 제출하는 원본이잖아요.
        Rwn|그럼 제가 한 장 더 그리죠. 저 애는 비 오기 전에 엄마한테 보여 줘야 되잖아요.
        Lww|그럼 제가 잡고 있을게요. 얘야, 이리 와 볼래? 여기다 아까 그 꼬리 좀 그려 줘.
        Rnw|……고래가 아니네요. 지느러미라고 생각한 데가 귀였어.
        Lsw|토끼였어요? 제가 애한테 고래 예쁘다고 세 번이나 했는데.
        Rww|엄마가 야간 근무 마치고 집에 갈 때 타는 토끼래요. 그래서 안장이 있대요.
        Lwn|종이는 아이한테 줘야겠네요. 은재 씨 지도는요?
        Rww|앞면 사진 찍었어요. 지도 그린 사람 이름 옆에 토끼 그린 사람 이름도 적어 줘요.
        """),
        .init(21, "축사는 십 초", "성직자", "Cleric", """
        Rnf|해솔 씨, 십 초만 찍어 주세요. 동생 결혼식에 틀 영상이에요.
        Lwn|찍을게요. 하나, 둘…… 소담 씨, 사진 아니에요. 하트 이제 풀어도 돼요.
        Rns|뭘 해야 할지 모르겠어서요. 원래는 제가 거기 가서 부케 받기로 했거든요.
        Lnn|방금 그 얘기부터 해보면 어때요?
        Rff|못 가서 미안하단 말만 나올까 봐요. 자기 결혼식 날까지 언니 달래느라 바쁠 텐데.
        Lnn|그럼 미안하다는 말은 빼요. 동생분이 들으면 바로 웃을 얘기 없어요?
        Rnw|어릴 때 이불 말아서 부케 던지는 연습 했어요. 걔가 던지면 꼭 내 얼굴에 맞았죠.
        Lww|그거다. 카메라 봐요. 이번에는 제가 신부 할게요.
        Rws|뭘 던지려고요? 잠깐만요. 그거 젖은 수건 아니죠?
        Lws|새 수건이에요. 자, 신부 언니! 뒤돌아서세요!
        Rww|앗, 코! ……예림아, 너보다 더 못 던지는 사람 만났어. 오늘은 눈 뜨고 받을 수 있겠다.
        Lwn|지금 거 저장했어요. 십이 초인데 어디 자를까요?
        Rwn|처음 2초만 잘라요. 맞고 나서 웃는 건 꼭 살려 주세요.
        Lww|받는 사람은 소담 씨인데 제가 왜 코끝이 찡하죠?
        Rww|다음엔 해솔 씨가 받아 봐요. 그땐 진짜로 코끝이 찡할 거예요.
        """),
        .init(27, "분실물 번호 042", "통신원", "Operator", """
        Rns|해솔 헌터님, 그 열쇠고리요. 분실물 사진 보니까 제가 예전에 쓰던 거랑 똑같아요.
        Lsn|이 반쪽짜리 귤이요? 뒷면에 조그맣게 글씨가 있는데. 주인 확인해야 해서 먼저 말씀해 주셔야 해요.
        Rnn|귤이 아니라 해예요. 뒤에 제 이름을 썼어요. {operatorName}. 마지막 글자만 거꾸로요.
        Lws|맞네요. 죄송해요, 왜 해에 꼭지가…… 아. 이게 햇살 하나 남은 거구나.
        Rnw|신입 때 달고 다녔어요. 그거 흔들어야 사물함 열쇠가 가방 어디 있는지 알 수 있었거든요.
        Lnn|돌려드릴게요. 근데 금속 고리가 벌어져 있네요. 그냥 달면 또 잃어버려요.
        Rnf|괜찮아요. 이제 열쇠도 카드로 바뀌었잖아요. 그냥 버…… 저한테 잠깐만 줘 보세요.
        Lnn|여기요. 버리는 건 내일 해도 되죠.
        Rns|흔들면 아직 소리가 나요. 웃기죠? 이거 듣자마자 퇴근하던 길이 생각나요.
        Lwn|아, 그 소리! 신입 때 복도 끝에서 그 소리 나면 저도 가방 챙겼어요. 같이 퇴근하려고.
        Rww|그럼 안 버릴래요. 대신 고리를 빼서 제 책상 위에 세워 둘게요.
        Lwn|받침은 제가 구할게요. 아까 산 음료 병뚜껑이 딱 맞겠다.
        Rss|……서는데요? 저 때문에 음료를 이렇게 급하게 다 마셨어요?
        Lww|아니, 그게…… 딸꾹. 잠깐만요. 웃지 말고 등 좀 두드려 줘요.
        """),
        .init(33, "마지막 한 장은 작게", "전사", "Warrior", """
        Rnn|부침개 가장자리가 제일 바삭한데, 네 접시엔 왜 가운데만 남았냐?
        Lwn|소담 씨는 가장자리 좋아하고, 시우 씨는 기다릴 때 하나씩 집어가고. 그러다 보니.
        Rnf|그럼 넌 어느 쪽 좋아해?
        Lss|제가요? ……바삭한 쪽이요. 근데 이제 반죽 없죠?
        Rnw|국자 반 남았다. 잠깐만. 네가 뒤집어 봐.
        Lfn|이거 너무 얇은데요? 잠깐만요. 뒤집개가 반밖에 안 들어가요.
        Rwn|짧아서 좋은 거야. 손목만 써. 기름부터 조금 두르고.
        Lss|아. 반 접혔어요. 이러면 가장자리 두 개가 붙어 버리잖아요.
        Rww|그냥 둬. 양쪽에 기름 조금만 더 둘러 봐. 접힌 데까지 바삭해져.
        Lwn|도겸 씨는 이거 누구한테 배웠어요? 국수만 말 줄 아는 줄 알았는데.
        Rnn|우리 엄마. 너 아직도 가게 오면 파 많이 드시는 할머니부터 찾더라?
        Lww|그럼요. 그때 제가 주문표 뒤에 썼잖아요. 파 많이, 앞접시 둘. 그거 버렸죠?
        Rww|내 지갑 안에 있어. 자, 이번 건 네 접시에. 다른 사람 없을 때 먹어.
        Lwn|반 나눠요. 도겸 씨도 아까부터 굽기만 했잖아요.
        Rww|그럼 넌 바깥쪽 먹어. 난 가운데가 좋거든. 딱 네가 접어 놓은 데.
        Lww|딱 맞네. 다음엔 아예 두 장 작게 부쳐요. 처음부터 우리 몫으로.
        """)
    ]
}
