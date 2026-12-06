import SwiftUI

@MainActor struct HaesolCampView: View {
    @ObservedObject var runtime: HaesolRuntime
    let exit: () -> Void
    let settings: () -> Void
    @State private var tab: CampTab = .operations
    @State private var stageID = 1
    @State private var showingBest = false
    @State private var difficulty = 0
    @State private var notebook = 0
    @State private var readingID: Int?
    @State private var reading: Reading?
    @State private var prologueReplay: Int?
    @State private var showingProfile = false
    private struct Reading {
        let stage: HaesolStage
        let after: Bool
        var vignette: HaesolBondStory? = nil
        var dayOff: HaesolDayOff? = nil
        var index = 0
        var lines: [HaesolLine] { dayOff?.lines ?? vignette?.lines ?? (after ? stage.outro : stage.intro) }
    }
    private let gold = Color(red: 0.99, green: 0.79, blue: 0.47)
    private let ink = Color(red: 0.06, green: 0.075, blue: 0.095)
    private var profile: HaesolProfile { runtime.profile }
    private var hasFlame: Bool { profile.cleared.contains(6) }
    private var selected: HaesolStage { HaesolCampaign.stages[stageID - 1] }
    private var frontier: Int { HaesolCampaign.stages.first { !profile.cleared.contains($0.id) }?.id ?? 36 }

    init(runtime: HaesolRuntime, showTraining: Bool = false, exit: @escaping () -> Void, settings: @escaping () -> Void) {
        _tab = State(initialValue: showTraining ? .training : .operations)
        self.runtime = runtime
        self.settings = settings
        self.exit = exit
    }

    private enum CampTab: String, CaseIterable {
        case operations = "작전", training = "훈련", journal = "수첩"
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Button(action: exit) {
                        Image(systemName: "chevron.backward").frame(width: 42, height: 44)
                    }.accessibilityLabel("헌터런 본편으로").accessibilityIdentifier("haesol.home")
                    Text("해솔 키우기").font(.system(.headline, design: .serif))
                    Spacer(minLength: 2)
                    Button(action: settings) {
                        Image(systemName: "speaker.wave.2").frame(width: 44, height: 44)
                    }.accessibilityLabel("외전 설정").accessibilityIdentifier("haesol.camp.sound")
                    Text("Lv.\(profile.level)").font(.headline.monospacedDigit())
                    Label("수당 \(profile.coins)", systemImage: "circle.hexagongrid.fill")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(gold)
                }
                .padding(.trailing, 12)
                Divider()
                HStack(spacing: 12) {
                    Button { showingProfile = true } label: {
                        portraitPanel.overlay(alignment: .topTrailing) {
                            Image(systemName: "info.circle.fill").symbolRenderingMode(.hierarchical)
                                .font(.title3).padding(8).shadow(radius: 3)
                        }
                    }.buttonStyle(.plain).accessibilityLabel("강해솔 능력치 보기")
                        .accessibilityIdentifier("haesol.profile.open")
                        .frame(width: min(220, max(136, geo.size.width * 0.255)))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            ForEach(CampTab.allCases, id: \.self) { choice in
                                chip(choice.rawValue, selected: tab == choice) { tab = choice }
                                    .accessibilityIdentifier("haesol.tab.\(choice.rawValue)")
                            }
                        }
                        switch tab {
                        case .operations: operations
                        case .training: training
                        case .journal: journal
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ink).foregroundStyle(.white).buttonStyle(.plain)
        .accessibilityHidden(reading != nil || prologueReplay != nil)
        .overlay {
            if let index = prologueReplay {
                HaesolCampusPage(index: index, replay: true, next: {
                    prologueReplay = index + 1 < HaesolPrologue.pages.count ? index + 1 : nil
                }, back: { prologueReplay = nil })
                    .onAppear { runtime.storyPage(nil) }
                    .onDisappear { runtime.endStoryOverlay() }
            } else if let page = reading {
                HaesolStoryPage(stage: page.stage, after: page.after, index: page.index, replay: true, vignette: page.vignette, dayOff: page.dayOff,
                                next: {
                                    if page.index + 1 < page.lines.count { reading?.index += 1 }
                                    else { reading = nil }
                                }, back: { reading = nil }, skip: nil)
                    .task(id: page.index) {
                        if page.lines.indices.contains(page.index) {
                            let staging = page.vignette?.staging(at: page.index)
                                ?? (page.dayOff == nil ? page.stage.staging(after: page.after, at: page.index) : nil)
                            runtime.storyPage(page.lines[page.index], staging: staging,
                                              tense: page.dayOff == nil && page.vignette == nil && page.stage.isSpecial && !page.after)
                        }
                    }
                    .onDisappear { runtime.endStoryOverlay() }
            }
        }
        .onAppear { stageID = frontier }
        .sheet(isPresented: $showingProfile) {
            NavigationStack {
                List {
                    Section("출격 시 능력치") {
                        LabeledContent("최대 체력") {
                            Text(HaesolBattle.startingHealth(training: profile.powerRank), format: .number)
                        }
                        LabeledContent("기술 피해 보너스") {
                            Text("+\(HaesolBattle.startingStrikeBonus(training: profile.powerRank), format: .number)")
                        }
                        LabeledContent("검날 정비", value: "\(profile.powerRank) / 3")
                        LabeledContent("검집 개조", value: "\(profile.speedRank) / 3")
                    }
                    Section("성장 기록") {
                        LabeledContent("레벨", value: "\(profile.level)")
                        LabeledContent("누적 경험치", value: "\(profile.experience)")
                        LabeledContent("완료한 작전", value: "\(profile.cleared.count) / 36")
                        LabeledContent("해오름", value: profile.hasSunrise ? "습득" : "미습득")
                    }
                    Section("배운 기술") {
                        ForEach(profile.skills, id: \.self) { skill in
                            Text(HaesolBattle.skillName(skill, hasFlame: hasFlame))
                        }
                    }
                }.navigationTitle("강해솔 · 능력치").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        Button("닫기") { showingProfile = false }.accessibilityIdentifier("haesol.profile.close")
                    }
            }.presentationCompactAdaptation(.fullScreenCover)
        }
    }

    private var portraitPanel: some View {
        let age = HaesolCampaign.stages[frontier - 1].age
        let portrait = "HSCampProfile\(age)"
        return ZStack(alignment: .bottomLeading) {
            GeometryReader { geo in
                Image(portrait).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped().accessibilityHidden(true)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.92)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 5) {
                Text("강해솔").font(.system(size: 25, weight: .bold, design: .serif))
                Text("\(age)세 · 완료한 작전 \(profile.cleared.count)/36")
                if profile.level < 100 {
                    let previous = HaesolProfile.experienceRequired(for: profile.level)
                    let next = HaesolProfile.experienceRequired(for: profile.level + 1)
                    ProgressView(value: Double(profile.experience - previous), total: Double(next - previous))
                        .tint(gold).accessibilityLabel("다음 레벨 진행도")
                    Text("경험치 \(profile.experience - previous) / \(next - previous)")
                }
            }.font(.caption).padding(10)
        }.clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.subheadline.weight(.semibold)).lineLimit(1)
                .foregroundStyle(selected ? ink : Color.white.opacity(0.9))
                .padding(.horizontal, 10).frame(minHeight: 30)
                .background(selected ? gold : Color.white.opacity(0.09), in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var operations: some View {
        let reason = profile.requirement(for: selected, difficulty: difficulty)
        return VStack(alignment: .leading, spacing: 2) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Menu {
                            ForEach(1...6, id: \.self) { number in
                                Button("\(number)장 · \(HaesolCampaign.chapterTitles[number - 1])") {
                                    stageID = min(max(frontier, (number - 1) * 6 + 1), number * 6)
                                    difficulty = 0
                                }
                            }
                        } label: {
                            Label("\(selected.chapter)장 · \(selected.chapterTitle)", systemImage: "chevron.up.chevron.down")
                                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        }.accessibilityLabel("장 선택, \(selected.chapter)장 \(selected.chapterTitle)")
                        Spacer()
                        Text("작전 \(stageID) / 36").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 3) {
                        ForEach(HaesolCampaign.stages.filter { $0.chapter == selected.chapter }) { stage in
                            let done = profile.cleared.contains(stage.id)
                            Button {
                                stageID = stage.id
                                difficulty = 0
                            } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: done ? "checkmark" : stage.id > frontier ? "lock.fill" : stage.isSpecial ? "star.fill" : "diamond")
                                        .font(.caption2)
                                    Text("\(stage.id)").font(.body.monospacedDigit().weight(.semibold))
                                }.frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(stage.id == stageID ? gold : .white)
                                    .background(Color.white.opacity(stage.id == stageID ? 0.16 : 0.055), in: RoundedRectangle(cornerRadius: 5))
                            }
                            .accessibilityLabel("작전 \(stage.id), \(done ? "완료" : stage.id > frontier ? "잠김" : "도전 가능")")
                            .accessibilityAddTraits(stage.id == stageID ? .isSelected : [])
                        }
                    }
                    ZStack(alignment: .bottomLeading) {
                        GeometryReader { geo in
                            Image(HaesolStoryArt.location(chapter: selected.chapter)).resizable().scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height).clipped()
                        }.accessibilityHidden(true)
                        LinearGradient(colors: [.black.opacity(0.84), .black.opacity(0.46)], startPoint: .leading, endPoint: .trailing)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(stageID <= frontier ? selected.title : "미개방 작전")
                                .font(.system(.title3, design: .serif).bold())
                            Text(stageID <= frontier ? selected.brief : "앞선 작전을 마치면 의뢰 내용이 도착해요.")
                                .font(.subheadline)
                            Label("\(selected.isSpecial ? "특별전" : "일반 작전") · \(Int(selected.duration / 60))분", systemImage: "clock")
                                .font(.caption).foregroundStyle(gold)
                        }.padding(10)
                    }.clipShape(RoundedRectangle(cornerRadius: 6))
                    HStack(spacing: 5) {
                        ForEach(0..<3) { index in
                            chip(["일반", "강화", "도전"][index], selected: difficulty == index) { difficulty = index }
                        }
                        if difficulty > 0 {
                            Text(difficulty == 1 ? "기본 수당·경험치 1.3배" : "기본 수당·경험치 1.5배")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if stageID >= 13 && stageID <= frontier {
                        let barrier = HaesolBattle.barrierPercent(stage:stageID,power:profile.powerRank,speed:profile.speedRank)
                        Label(barrier == 0 ? "훈련으로 보스 결계 무력화" : "보스가 피해 \(barrier)% 차단 · 훈련으로 약화 가능",systemImage:"shield.lefthalf.filled")
                            .font(.caption).foregroundStyle(gold)
                    }
                    if let record = runtime.archive.record(stageID,difficulty) {
                        Button("개인 기록 · 최고 \(record.kills) 토벌") { showingBest = true }
                            .sheet(isPresented:$showingBest) { HaesolAnalysis(report:record.last,previous:record.prior,best:record) }
                    }
                    if let reason { Text(reason).font(.caption).foregroundStyle(gold).fixedSize(horizontal: false, vertical: true) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { runtime.brief(selected, difficulty: difficulty) } label: {
                Label(reason == nil ? "출격 브리핑" : "작전 잠김", systemImage: reason == nil ? "arrow.right" : "lock.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(ink)
                    .background(reason == nil ? gold : Color.gray, in: RoundedRectangle(cornerRadius: 7))
            }.disabled(reason != nil).accessibilityIdentifier("haesol.brief")
        }
    }

    private var training: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("훈련소").font(.title3.bold()).accessibilityIdentifier("haesol.training")
                Text("검날과 검집을 정비하면 다음 출격부터 적용돼요. 6·12번 작전을 마치면 2·3단계 훈련이 열려요.").font(.subheadline)
                Text("검날 정비 \(profile.powerRank)/3 · 검집 개조 \(profile.speedRank)/3")
                    .font(.caption).foregroundStyle(gold)
                Text("13작전부터 보스 결계가 피해를 24%, 25작전부터 36% 막아요. 검날은 한 단계에 8%p, 검집은 4%p씩 차단률을 낮춰요.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                ForEach(profile.trainingOptions) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).bold()
                            Text(item.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 10)
                        Button { runtime.learn(item.id) } label: {
                            Text(profile.coins < item.cost ? "\(item.cost - profile.coins) 부족" : "훈련 · \(item.cost)").font(.subheadline.bold()).foregroundStyle(gold)
                                .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
                        }.disabled(profile.coins < item.cost).opacity(profile.coins < item.cost ? 0.5 : 1)
                            .accessibilityLabel("\(item.title) 구매, 수당 \(item.cost)")
                    }
                    Divider()
                }
                if profile.trainingOptions.isEmpty { Text("현재 열려 있는 훈련을 모두 마쳤어요.").font(.subheadline) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var skillRecords: some View {
        Text("익힌 기술 \(profile.skills.count) / \(HaesolBattle.skillIDs.count)").font(.headline)
            .foregroundStyle(gold).accessibilityIdentifier("haesol.journal.skills")
        Text("출격할 때마다 익힌 기술 중 하나로 시작해요. 나머지는 전투 중 레벨업할 때 선택할 수 있어요. 한 전투에서 액티브와 패시브를 각각 네 가지까지 익힐 수 있어요.").font(.subheadline)
        ForEach(HaesolBattle.skillIDs, id: \.self) { skill in
            let owned = profile.skills.contains(skill)
            Label(owned || hasFlame ? HaesolBattle.skillName(skill, hasFlame: hasFlame) : "미발견 기술",
                  systemImage: owned ? "checkmark.circle" : "lock")
                .font(.subheadline.bold()).foregroundStyle(owned ? gold : .white)
            if owned {
                Text(HaesolBattle.skillDescription(skill, hasFlame: hasFlame) ?? "").font(.caption)
            } else if let hint = HaesolCampaign.skillUnlockHint(skill) {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
            Divider()
        }
    }

    private var journal: some View {
        VStack(alignment: .leading, spacing: 3) {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(0..<5) { index in
                        chip(["작전 기록", "기술", "동료", "각성 조합", "쉬는 날"][index], selected: notebook == index) { notebook = index }
                    }
                }
            }.scrollIndicators(.hidden).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    switch notebook {
                    case 0: storyRecords
                    case 1: skillRecords
                    case 2: companionRecords
                    case 3: awakeningRecords
                    default: dayOffRecords
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var storyRecords: some View {
        let completed = HaesolCampaign.stages.filter { profile.cleared.contains($0.id) }
        Button { prologueReplay = 0 } label: {
            Label(HaesolPrologue.title + " · 프롤로그", systemImage: "sunrise").frame(minHeight: 44)
        }.font(.subheadline.bold()).accessibilityIdentifier("haesol.journal.prologue")
        if let record = readingID.flatMap({ id in completed.first { $0.id == id } }) ?? completed.last {
            Menu {
                ForEach(completed.reversed()) { stage in Button("\(stage.id). \(stage.title)") { readingID = stage.id } }
            } label: {
                Label("작전 \(record.id) · \(record.title)", systemImage: "books.vertical")
                    .font(.headline).foregroundStyle(gold).frame(minHeight: 44)
            }
            Text(record.memory).font(.system(.body, design: .serif)).fixedSize(horizontal: false, vertical: true)
            ForEach([false, true], id: \.self) { after in
                Button {
                    reading = Reading(stage: record, after: after)
                } label: {
                    HStack {
                        Label(after ? "귀환 후일담 다시 보기" : "출격 전 대화 다시 보기", systemImage: "book.pages")
                        Spacer()
                        Text("\((after ? record.outro : record.intro).count)쪽").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.font(.subheadline).accessibilityIdentifier(after ? "haesol.journal.outro" : "haesol.journal.intro")
            }
        } else {
            Text("첫 출근을 마치면 해솔의 첫 기록이 여기에 남아요.").font(.subheadline)
        }
    }

    @ViewBuilder private var companionRecords: some View {
        let unlocked = HaesolBondStory.all.filter { $0.available(in: profile) }
        Text("인연담 \(unlocked.count) / \(HaesolBondStory.all.count)").font(.headline).foregroundStyle(gold)
        ForEach(unlocked) { story in
            Button {
                reading = Reading(stage: story.stage, after: false, vignette: story)
            } label: {
                HStack {
                    Text("\(story.stage.chapter)장").font(.caption).foregroundStyle(gold)
                    Text(story.title).font(.subheadline.bold())
                    Spacer()
                    Text("\(story.lines.count)쪽").font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("haesol.journal.bond.\(story.id)")
        }
        if let next = HaesolBondStory.all.first(where: { !$0.available(in: profile) }) {
            Label("\(next.unlockStage)번 작전을 마치면 다음 인연담이 열려요.", systemImage: "lock")
                .font(.caption).foregroundStyle(.secondary)
        }
        Divider()
        Text("함께한 동료").font(.headline)
        let meetings = HaesolCampaign.stages.filter { stage in
            guard let companion = stage.companion else { return false }
            return HaesolCampaign.stages.first { $0.companion == companion }?.id == stage.id
        }
        ForEach(meetings) { stage in
            if profile.cleared.contains(stage.id) {
                Text(stage.companion ?? "").font(.headline).foregroundStyle(gold)
                Text("첫 만남 · \(stage.title)").font(.caption)
                if let line = stage.intro.first(where: { $0.speaker == stage.companion }) {
                    Text("“\(line.text)”").font(.subheadline)
                }
            } else {
                Label("아직 만나지 않은 동료", systemImage: "person.crop.circle.dashed").font(.subheadline).foregroundStyle(.secondary)
            }
            Divider()
        }
    }

    @ViewBuilder private var awakeningRecords: some View {
        let guide = HaesolBattle.awakeningGuide(hasFlame: hasFlame)
        let recorded = Set((runtime.archive.discoveredAwakenings ?? []).map { HaesolBattle.skillName($0, hasFlame: hasFlame) })
        let discovered = guide.map(\.title).filter(recorded.contains).sorted()
        Text("발견한 각성 \(discovered.count)/\(guide.count)").font(.headline)
        if !discovered.isEmpty {
            Text(discovered.joined(separator: " · ")).font(.subheadline).foregroundStyle(gold)
        }
        Text("기술을 6단계까지 올리고 짝이 되는 패시브를 익히세요. 정예와 중간 보스가 남긴 각성석이 있으면 바로 각성할 수 있어요.")
            .font(.subheadline)
        let recipes = guide.filter { profile.skills.contains($0.skill) }
        ForEach(recipes.indices, id: \.self) { index in
            let recipe = recipes[index]
            Text(recipe.title).font(.headline).foregroundStyle(gold)
            Text("\(HaesolBattle.skillName(recipe.skill, hasFlame: hasFlame)) + \(HaesolBattle.passiveName(recipe.passive))")
                .font(.caption.bold())
            Text(recipe.detail).font(.subheadline).foregroundStyle(.secondary)
            Divider()
        }
    }

    @ViewBuilder private var dayOffRecords: some View {
        let unlocked = HaesolDayOff.all.filter { $0.available(in: profile) }
        Text("쉬는 날 \(unlocked.count) / \(HaesolDayOff.all.count)").font(.headline).foregroundStyle(gold)
        ForEach([22, 25, 28], id: \.self) { age in
            let group = unlocked.filter { $0.stage.age == age }
            if !group.isEmpty {
                Text("\(age)세의 해솔").font(.subheadline.bold()).foregroundStyle(.secondary)
                ForEach(group) { story in
                    Button {
                        reading = Reading(stage: story.stage, after: false, dayOff: story)
                    } label: {
                        HStack(spacing: 8) {
                            Image(story.illustration).resizable().scaledToFill().frame(width: 64, height: 42)
                                .clipped().clipShape(RoundedRectangle(cornerRadius: 4)).accessibilityHidden(true)
                            Text(story.title).font(.subheadline.bold())
                            Spacer()
                            Text("\(story.lines.count)쪽").font(.caption).foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("haesol.journal.life.\(story.id)")
                }
            }
        }
        if let next = HaesolDayOff.all.first(where: { !$0.available(in: profile) }) {
            Label("\(next.unlockStage)번 작전을 마치면 다음 쉬는 날이 열려요.", systemImage: "lock")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
