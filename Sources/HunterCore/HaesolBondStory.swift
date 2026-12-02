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
        Rns|어, 잠깐. 이모 오시기 전에 국수 두 그릇만 내려고 했는데.
        Lwn|여기서 일하셨어요? 아까부터 손님들이 주문을 저한테 해요.
        Rnn|고등학생 때 토요일마다. 저 끝자리 할머니는 파 빼고, 맞은편 아저씨는 국물 따로.
        Lsn|그럼 제가 받을게요. 할머니는 파 빼고…… 어? 오늘은 파 많이 달라시는데요?
        Rsn|이가 안 좋으셔서 늘 빼셨거든. 잠깐 물어볼까?
        Lwn|벌써 물어봤어요. 새로 맞춘 이 자랑하시더라고요. 엄청 가지런해요.
        Rnw|내가 여기 안 온 게 꽤 됐구나. 앞치마는 어제 벗어 둔 것 같았는데.
        Lnn|주머니에 종이 있네요. 옛날 주문표예요?
        Rnf|내 글씨네. 한 번 써 두면 다 기억할 줄 알았지.
        Lww|뒤집어 써요. 오늘은 파 많이. 그리고 저 앞 테이블은 국수 하나에 앞접시 둘.
        Rww|손님, 처음 오신 분치고 주문을 너무 잘 받으시는데요.
        Lww|저도 사실 손님인데요. 제 국수는 언제 나와요?
        Rww|방금 나왔다. 앞치마는 풀어 주고 먹어라. 나 아직 여기 묶여 있어.
        """),
        .init(9, "막차가 오기 전 여덟 마디", "궁수", "Archer", """
        Rfn|여기선 발 좀 살살. 녹음기 켜 놨어.
        Lsn|선로 소리를요? 방금 재채기하려다 삼켰는데.
        Rnn|막차 들어오기 전에 안내음 나오는 거 알아? 내일부터 새 걸로 바뀐대.
        Lwn|따단, 따다단 하는 거요? 우리 학교 종이랑 비슷하네.
        Rnw|동생이 어릴 때 그거 나오면 뛰어왔어. 내가 집에 오는 소리라고. 들려주려고.
        Lsn|어, 지금이다. ……아. 제 가방 지퍼 소리도 들어갔겠네요.
        Rnf|열차 브레이크에 묻혔어. 마지막 날인데 한 번을 못 떴네.
        Lnn|몇 음인지 알아요? 뒤에 세 개만 흥얼거려 봐요.
        Rns|도, 미, 레. 거기서 내리면 안 되고 하나 더 올라가.
        Lww|그걸 아는 분이 녹음기만 붙들고 있었어요? 저는 앞에 네 개 할게요.
        Rnn|……다시. 네가 너무 빨리 들어왔어. 내 손 내리면 그때.
        Lws|녹음 켰죠? 또 진지하게 손만 보고 있었잖아요.
        Rww|켰어. 마지막에 네 웃음도 들어갔네. 그건 잘라 줄까?
        Lww|놔둬요. 둘이서 여덟 마디 부르느라 막차 놓쳤다고 하면 믿겠어요?
        Rww|놓치긴 뭘 놓쳐. 녹음기 챙겨. 아직 문 열려 있어!
        """),
        .init(15, "빗물에 지워지는 전시회", "마법사", "Mage", """
        Lsn|은재 씨, 저 기둥에 있는 파란 고래 봤어요? 어제는 꼬리까지 있었는데.
        Rnf|내가 지웠어요. 물 높이 재는 눈금이랑 겹쳐서. 그림인 줄은 몰랐어요.
        Lnn|어쩐지 애가 분필 들고 한참 서 있더라고요. 엄마한테 꼬리를 보여주려고 했다면서.
        Rfn|눈금은 가리면 안 돼요. 그래도…… 어디까지가 꼬리였죠?
        Lnn|제가 그리면 고등어 돼요. 아이한테 종이 가져다주면 어때요?
        Rns|종이는 이 바람에 날아가요. 잠깐, 내 지도 뒷면 비었네.
        Lss|그거 제출하는 원본이잖아요.
        Rwn|지도는 앞에 있고 고래는 뒤에 있죠. 난 양면을 동시에 본 적 없는데요.
        Lww|좋아요. 제가 종이 잡을게요. 여기다 그리래! 꼬리 크게!
        Rnw|……고래가 아니네요. 지느러미라고 생각한 데가 귀였어.
        Lsw|토끼였어요? 제가 애한테 고래 예쁘다고 세 번이나 했는데.
        Rww|엄마가 야간 근무 마치고 집에 갈 때 타는 토끼래요. 그래서 안장이 있대요.
        Lwn|종이는 아이한테 줘야겠네요. 은재 씨 지도는요?
        Rww|앞면 사진 찍었어요. 지도 그린 사람 이름 옆에 토끼 그린 사람 이름도 적어 줘요.
        """),
        .init(21, "축사는 십 초", "성직자", "Cleric", """
        Rnf|해솔 씨, 십 초만 찍어 주세요. 동생 결혼식에 틀 영상이에요.
        Lwn|준비됐어요. 하나, 둘…… 어, 왜 손가락을 하트 모양으로 굳히고 있어요?
        Rns|뭘 해야 할지 모르겠어서요. 원래는 제가 거기 가서 부케 받기로 했거든요.
        Lnn|방금 그 얘기부터 해보면 어때요?
        Rff|못 간 사람이 마이크까지 잡고 미안하단 소리만 하면요? 동생이 또 날 달래 줄걸요.
        Lnn|그럼 미안하다는 말은 빼요. 동생분이 들으면 바로 웃을 얘기 없어요?
        Rnw|어릴 때 이불 말아서 부케 던지는 연습 했어요. 걔가 던지면 꼭 내 얼굴에 맞았죠.
        Lww|그거다. 카메라 봐요. 이번에는 제가 신부 할게요.
        Rws|뭘 던지려고요? 잠깐만요. 그거 젖은 수건 아니죠?
        Lws|깨끗한 거예요. 자, 신부 언니! 뒤 돌아요!
        Rww|앗, 코! ……예림아, 너보다 더 못 던지는 사람 만났어. 오늘은 눈 뜨고 받을 수 있겠다.
        Lwn|지금 거 저장했어요. 십이 초인데 어디 자를까요?
        Rwn|앞에 두 초요. 맞고 나서 웃는 건 꼭 살려 주세요.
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
        Lwn|제가 아는 통신원 중에 자기 퇴근 소리를 갖고 있는 사람은 딱 한 명이네요.
        Rww|그럼 안 버릴래요. 대신 고리를 빼서 제 책상 위에 세워 둘게요.
        Lwn|받침은 제가 구할게요. 아까 산 음료 병뚜껑이 딱 맞겠다.
        Rss|……서는데요? 저 때문에 음료를 이렇게 급하게 다 마셨어요?
        Lww|아뇨. 지금은 주운 물건 돌려주고 사례로 딸꾹질까지 받았네요.
        """),
        .init(33, "마지막 한 장은 작게", "전사", "Warrior", """
        Rnn|부침개 가장자리가 제일 바삭한데, 네 접시엔 왜 가운데만 남았냐?
        Lwn|소담 씨는 가장자리 좋아하고, 시우 씨는 기다릴 때 하나씩 집어가고. 그러다 보니.
        Rnf|그럼 넌 어느 쪽 좋아해?
        Lss|제가요? ……바삭한 쪽이요. 근데 이제 반죽 없죠?
        Rnw|국자 반 남았다. 잠깐만. 네가 뒤집어 봐.
        Lfn|이 얇은 걸요? 검은 휘둘러도 손에서 안 미끄러지는데 뒤집개는 왜 이렇게 짧지.
        Rwn|짧아서 좋은 거야. 손목만 써. 기름부터 조금 두르고.
        Lss|아. 반 접혔어요. 이러면 가장자리 두 개가 붙어 버리잖아요.
        Rww|잘 봐. 접힌 데가 이번엔 가운데야. 펴지 말고 양쪽을 더 익혀.
        Lwn|도겸 씨는 이거 누구한테 배웠어요? 국수만 말 줄 아는 줄 알았는데.
        Rnn|신입 하나한테. 국숫집 주문표 뒤집어 쓰라던 애. 모양이 틀리면 뒤집어 보면 되더라고.
        Lww|그 주문표 아직 안 버렸어요? 파 많이, 앞접시 둘?
        Rww|내 지갑 안에 있어. 자, 이번 건 네 접시에. 다른 사람 없을 때 먹어.
        Lwn|반 나눠요. 도겸 씨도 아까부터 굽기만 했잖아요.
        Rww|이제야 묻네. 난 가운데야. 네가 접어 준 그 부분.
        Lww|딱 맞네. 다음엔 아예 두 장 작게 부쳐요. 처음부터 우리 몫으로.
        """)
    ]
}
