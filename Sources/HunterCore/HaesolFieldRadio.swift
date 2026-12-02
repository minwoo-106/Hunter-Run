import Foundation

extension HaesolStage {
    /// 통신문은 작전 시각에서 결정한다. 일시정지, 카드 선택, 복원에서 같은 문장이 유지된다.
    func fieldRadio(at time: Double) -> HaesolLine? {
        guard time.isFinite, time >= 0, time < duration else { return nil }
        if id == 36 {
            for (i, pair) in [
                ("전사", "첫 신호 보낸다. 해솔아, 손 흔드는 거 보여?"),
                ("궁수", "두 번째야. 뒤는 내가 볼게."),
                ("마법사", "셋이에요. 아직 선을 잡고 있어요."),
            ].enumerated() where (0..<5).contains(time - duration * Double(i + 1) / 4) {
                return HaesolLine(speaker: pair.0, text: pair.1)
            }
        }
        if id == 24, (0..<6).contains(time - duration * 0.75) {
            return HaesolLine(speaker: "해솔", text: "잠깐, 하늘 봐요. 저 빛…… 제가 불렀어요.")
        }
        if id == 6, (0..<6).contains(time - (duration - 32)) {
            return HaesolLine(speaker: "전사", text: "계단 끝에 아이 하나 보여. 심사가 끝나도 저 셔터에서 눈 떼지 마.")
        }
        let exchange: (String, String, String)
        switch companion {
        case "전사":
            exchange = id.isMultiple(of: 2)
                ? ("전사", "방패 안쪽에 네 이름 쓴 거 봤어?", "그거 제 우산에도 써주세요. 자꾸 잃어버려서.")
                : ("전사", "여기서 보면 네 검집만 먼저 보여.", "그럼 저 길 막히면 검집 보고 따라와요.")
        case "궁수":
            exchange = id.isMultiple(of: 2)
                ? ("궁수", "방금 그 화살, 좀 멋있지 않았어?", "봤어요. 돌아가서 한 번 더 자랑해도 돼요.")
                : ("궁수", "네 왼쪽 비워 둬. 거기로 쏠게.", "왼쪽 비웠어요. 역시 말이 통한다니까.")
        case "마법사":
            exchange = id.isMultiple(of: 2)
                ? ("마법사", "지도에 없는 길이 하나 더 있어요.", "빨간 펜 있어요? 이번엔 제가 그릴게요.")
                : ("마법사", "수첩 모서리가 다 접혔네요.", "돌아가면 펴 줘요. 어느 장도 잃어버리기 싫어요.")
        case "성직자":
            exchange = id.isMultiple(of: 2)
                ? ("성직자", "해솔 씨, 지금 어깨에 힘 잔뜩 들어갔어요.", "아, 들켰다. 이제 좀 낫죠?")
                : ("성직자", "다섯 명 몫 물병, 제가 들고 있어요.", "제 건 반만 채워요. 제가 들고 갈게요.")
        default:
            exchange = id == 1
                ? ("협회", "신입 헌터님, 검집이 셔터에 닿는 소리까지 들려요.", "……그것도 들려요? 무전기 진짜 좋네요.")
                : ("협회", "강해솔 헌터님, 길은 찾으셨어요?", "네. 아까 본 광고판이 세 번째라 이제 확실해요.")
        }
        if (45..<50).contains(time) { return .init(speaker: exchange.0, text: exchange.1) }
        if (51..<56).contains(time) { return .init(speaker: "해솔", text: exchange.2) }
        if id != 36, (0..<5).contains(time - (duration - 110)) {
            return .init(speaker: "협회", text: "큰 반응 하나 잡혔어요. 통로가 닫히기 전에 처리해 주세요.")
        }
        return nil
    }
}
