import SwiftUI

@MainActor struct HaesolSideView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @StateObject private var runtime = HaesolRuntime()
    @AppStorage("haesol.music") private var music = 0.4
    @AppStorage("haesol.effects") private var effects = 0.55
    @AppStorage("haesol.voice") private var voice = 0.75
    @AppStorage("haesol.haptic") private var vibration = true
    @AppStorage("hs.cast") private var castOpacity = 0.85
    @AppStorage("hs.party") private var partyOpacity = 0.65
    @AppStorage("hs.shake") private var shake = true
    @AppStorage("hs.bars") private var bars = 1
    @State private var settings = false
    @State private var campTraining = false
    private var fighting: Bool {
        runtime.screen == .battle && runtime.battle?.paused == false && runtime.battle?.cards.isEmpty == true
    }

    var body: some View {
        GeometryReader { geo in
            let vertical = geo.size.width < geo.size.height
            let w = vertical ? geo.size.height : geo.size.width
            let h = vertical ? geo.size.width : geo.size.height
            ZStack {
                Color(red: 0.035, green: 0.045, blue: 0.065)
                switch runtime.screen {
                case .entrance: HaesolEntrance(reduced: reduced)
                case .prologue:
                    HaesolCampusPage(index: runtime.archive.pendingProloguePage ?? 0, replay: false,
                                     next: runtime.nextProloguePage, back: leave)
                case .camp: HaesolCampView(runtime: runtime, showTraining: campTraining, exit: leave, settings: { settings = true })
                    .onAppear { campTraining = false }
                case .briefing, .afterword: HaesolDialogueView(runtime: runtime)
                case .battle: HaesolBattleView(runtime: runtime, reduced: reduced, settings: { settings = true }, exit: leave)
                case .report: HaesolReportView(runtime: runtime) {
                    campTraining = true
                    runtime.finishReport()
                    if runtime.screen != .camp { campTraining = false }
                }
                case .ending: HaesolEndingView(finish: runtime.finishReport)
                }
            }
            .frame(width: w, height: h)
            .rotationEffect(.degrees(vertical ? 90 : 0))
            .position(x: geo.size.width/2, y: geo.size.height/2)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .interactiveDismissDisabled()
        .onAppear { HaesolOrientation.setLandscape(true); applySound(); runtime.sceneActive(phase == .active) }
        .task(id: phase) {
            guard phase == .active, runtime.screen == .entrance else { return }
            if !reduced { runtime.sound.effect("HSEntrance") }
            do { try await Task.sleep(for: .seconds(reduced ? 0.15 : 1.55)) } catch { return }
            runtime.enter()
        }
        .onChange(of: phase) { _, new in runtime.sceneActive(new == .active) }
        .onChange(of: fighting) { _, value in model.setSideBattlePlaying(value) }
        .onDisappear { model.setSideBattlePlaying(false); runtime.sceneActive(false); HaesolOrientation.setLandscape(false) }
        .sheet(isPresented: $settings) {
            NavigationStack {
                Form {
                    volume("배경 음악", value: $music)
                    volume("전투 효과음", value: $effects)
                    volume("인물 음성", value: $voice)
                    Toggle("해오름 착탄 진동", isOn: $vibration)
                    Section("전투 화면") {
                        Picker("적 체력바", selection:$bars) {
                            Text("모두 표시").tag(0)
                            Text("주요 적과 피격 대상").tag(1)
                            Text("주요 적만").tag(2)
                        }
                        Toggle("화면 흔들림",isOn:$shake)
                        Text("내 기술 선명도 \(Int(castOpacity*100))%")
                        Slider(value:$castOpacity,in:0.15...1,step:0.05)
                        Text("동료 기술 선명도 \(Int(partyOpacity*100))%")
                        Slider(value:$partyOpacity,in:0.15...1,step:0.05)
                        Text("위험 예고와 해오름은 항상 또렷하게 표시합니다.").font(.caption)
                    }
                }
                .navigationTitle("외전 설정").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("완료") { settings = false } }
            }.presentationCompactAdaptation(.fullScreenCover)
        }
        .onChange(of: [music, effects, voice]) { _, _ in applySound() }
        .onChange(of: vibration) { _, _ in applySound() }
        .alert("출격 기록", isPresented: Binding(get: { runtime.error != nil }, set: { if !$0 { runtime.error = nil } })) {
            Button(runtime.loadFailed ? "본편으로 돌아가기" : "확인") { if runtime.loadFailed { leave() } else { runtime.error = nil } }
        } message: { Text(runtime.error ?? "") }
    }

    private func leave() {
        guard runtime.loadFailed || runtime.pause() else { return }
        HaesolOrientation.setLandscape(false); dismiss()
    }
    private func applySound() {
        runtime.sound.musicVolume = Float(music); runtime.sound.effectsVolume = Float(effects)
        runtime.sound.voiceVolume = Float(voice); runtime.haptic = vibration
    }
    private func volume(_ name: String, value: Binding<Double>) -> some View {
        HStack { Text(name).frame(width: 96, alignment: .leading); Slider(value: value).accessibilityLabel(name) }
    }
}

private struct HaesolEntrance: View {
    let reduced: Bool
    @State private var open = false
    @State private var sun = false
    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                if !reduced {
                    Capsule().fill(LinearGradient(colors: [.clear, .yellow, .white, .orange, .clear], startPoint: .top, endPoint: .bottom))
                        .frame(width: 3, height: open ? g.size.height : 2)
                        .shadow(color: .yellow, radius: 9).rotationEffect(.degrees(-8)).opacity(sun ? 0 : 1)
                }
                Circle().fill(RadialGradient(colors: [.white, .yellow, .orange, .orange.opacity(0.12), .clear],
                                             center: .center, startRadius: 0, endRadius: g.size.height * 0.42))
                    .frame(width: g.size.height * 0.88, height: g.size.height * 0.88)
                    .scaleEffect(reduced ? 0.34 : (sun ? 1 : 0.015))
                    .opacity(reduced ? 0.62 : (sun ? 0.94 : 0))
                Text("해솔 키우기").font(.system(size: 34, weight: .bold, design: .serif)).tracking(4)
                    .shadow(color: .black, radius: 5).offset(y: g.size.height * 0.22).opacity(open ? 1 : 0)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.task {
            guard !reduced else { open = true; return }
            withAnimation(.easeOut(duration: 0.50)) { open = true }
            do { try await Task.sleep(for: .milliseconds(540)) } catch { return }
            withAnimation(.easeOut(duration: 0.63)) { sun = true }
        }.accessibilityElement(children: .ignore).accessibilityLabel("해솔 키우기")
    }
}

struct HaesolCampusPage: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let index: Int
    let replay: Bool
    let next: () -> Void
    let back: () -> Void

    var body: some View {
        GeometryReader { geo in
            let panelHeight = min(geo.size.height * 0.55, max(typeSize.isAccessibilitySize ? 146 : 100, geo.size.height * 0.29))
            VStack(spacing: 0) {
                HStack {
                    Text("프롤로그 · " + HaesolPrologue.title).font(.subheadline.bold())
                    Spacer()
                    Button(replay ? "수첩으로" : "본편으로", action: back)
                        .font(.subheadline.bold()).frame(minHeight: 44).accessibilityIdentifier("haesol.prologue.back")
                }.padding(.horizontal, 16).frame(height: 44).background(Color.black)
                ZStack(alignment: .bottom) {
                    GeometryReader { stage in
                        Image("HSFirstCampus").resizable().scaledToFill()
                            .frame(width: stage.size.width, height: stage.size.height, alignment: .top)
                            .clipped().contentShape(Rectangle())
                            .accessibilityLabel("대학교 캠퍼스에 선 스물두 살 해솔")
                            .accessibilityIdentifier("haesol.prologue.art")
                    }.ignoresSafeArea(.container, edges: .horizontal)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("강해솔 · 스물두 살").font(.headline).foregroundStyle(.yellow).shadow(color: .black, radius: 2)
                            ScrollView {
                                Text(HaesolPrologue.pages[index]).font(.system(.title3, design: .serif))
                                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("haesol.prologue.line")
                            }.id(index)
                        }
                        VStack(alignment: .trailing) {
                            Text("\(index + 1) / \(HaesolPrologue.pages.count)").font(.caption.monospacedDigit())
                            Button(index + 1 == HaesolPrologue.pages.count ? (replay ? "수첩으로" : "첫 캠프로") : "다음", action: next)
                                .buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
                                .accessibilityIdentifier("haesol.prologue.next")
                        }
                    }.padding(.horizontal, 18).padding(.vertical, 8)
                        .frame(height: panelHeight)
                        .background { HaesolCaptionShade() }
                }
            }.frame(width: geo.size.width, height: geo.size.height)
        }.background(Color.black)
    }
}

private struct HaesolCaptionShade: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    var body: some View {
        if opaque {
            Color.black
        } else {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.38), location: 0),
                .init(color: .black.opacity(0.60), location: 0.20),
                .init(color: .black.opacity(0.70), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
    }
}

enum HaesolStoryArt {
    static func location(chapter: Int) -> String {
        "HSStoryPlace\(min(6, max(1, chapter)))"
    }
    static func portrait(age: Int) -> String {
        age == 22 ? "HSPortrait22" : age == 25 ? "HSPortrait25" : "HaesolBefore"
    }
}

private struct HaesolDialogueView: View {
    @ObservedObject var runtime: HaesolRuntime
    @State private var dayPage: Int?
    private var after: Bool { runtime.screen == .afterword }

    private var availableDayOff: HaesolDayOff? {
        guard after, runtime.archive.line + 1 == runtime.dialogue.count else { return nil }
        return HaesolDayOff.all.first { $0.id == runtime.stage.id && $0.available(in: runtime.profile) }
    }

    var body: some View {
        let story = availableDayOff
        if let index = dayPage, let story {
            dayOffPage(story, at: index)
        } else {
            dialoguePage(dayOff: story)
        }
    }

    private func dialoguePage(dayOff: HaesolDayOff?) -> HaesolStoryPage {
        let next: () -> Void = { runtime.turnPage() }
        let back: (() -> Void)?
        if after {
            back = nil
        } else {
            back = { runtime.cancelBriefing() }
        }
        let skip: (() -> Void)?
        if dayOff != nil {
            skip = { dayPage = 0 }
        } else if !after && runtime.profile.cleared.contains(runtime.stage.id) {
            skip = { runtime.deploy() }
        } else {
            skip = nil
        }
        return HaesolStoryPage(stage: runtime.stage, after: after, index: runtime.archive.line,
            replay: false, next: next, back: back, skip: skip)
    }

    private func dayOffPage(_ story: HaesolDayOff, at index: Int) -> some View {
        HaesolStoryPage(stage: runtime.stage, after: false, index: index, replay: true,
            dayOff: story, returnsToReport: true, next: {
                if index + 1 < story.lines.count { dayPage = index + 1 }
                else { dayPage = nil; runtime.turnPage() }
            }, back: { dayPage = nil }, skip: nil)
            .task(id: index) { runtime.storyPage(story.lines[index]) }
            .onDisappear { runtime.endStoryOverlay() }
    }
}

struct HaesolStoryPage: View {
    @EnvironmentObject private var model: AppModel
    let stage: HaesolStage
    let after: Bool
    let index: Int
    let replay: Bool
    let vignette: HaesolBondStory?
    let dayOff: HaesolDayOff?
    let returnsToReport: Bool
    let next: () -> Void
    let back: (() -> Void)?
    let skip: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var revealAge = false
    init(stage: HaesolStage, after: Bool, index: Int, replay: Bool, vignette: HaesolBondStory? = nil,
         dayOff: HaesolDayOff? = nil, returnsToReport: Bool = false,
         next: @escaping () -> Void, back: (() -> Void)?, skip: (() -> Void)?) {
        self.stage = stage; self.after = after; self.index = index; self.replay = replay
        self.vignette = vignette
        self.dayOff = dayOff; self.returnsToReport = returnsToReport
        self.next = next; self.back = back; self.skip = skip
    }
    private var lines: [HaesolLine] { dayOff?.lines ?? vignette?.lines ?? (after ? stage.outro : stage.intro) }
    private var line: HaesolLine? { lines.indices.contains(index) ? lines[index] : nil }
    private var leap: Bool { vignette == nil && dayOff == nil && !after && index == 0 && (stage.id == 13 || stage.id == 25) }
    private var youngerPortrait: String? {
        guard leap else { return nil }
        return HaesolCampaign.stages[stage.id - 2].staging(after: false, at: 0).leftArt
            ?? HaesolStoryArt.portrait(age: stage.age == 25 ? 22 : 25)
    }
    private var nextTitle: String {
        if index + 1 < lines.count { return "다음" }
        if replay { return returnsToReport ? "캠프로" : "수첩으로" }
        if after { return stage.id == 36 ? "마지막 기록" : "수첩에 기록" }
        return "출격"
    }
    var body: some View {
        GeometryReader { g in
            let boxHeight = min(g.size.height * 0.64, max(typeSize.isAccessibilitySize ? 174 : 120, g.size.height * 0.34))
            let staging = dayOff.map { story in
                HaesolStaging(leftArt: nil, rightArt: nil, speakerSide: line?.speaker == "해솔" ? 1 : 2, sceneArt: story.illustration)
            } ?? vignette?.staging(at: index) ?? stage.staging(after: after, at: index)
            ZStack {
                Image(HaesolStoryArt.location(chapter: stage.chapter)).resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height).clipped().accessibilityHidden(true)
                Color.black.opacity(staging.sceneArt == nil ? 0.22 : 0.88)
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text(dayOff != nil ? "\(stage.age)세 · 쉬는 날" : vignette == nil ? "\(after ? "귀환 기록" : "출격 전") · 제\(stage.id)작전" : "\(stage.chapter)장 · 인연담")
                            .font(.caption.bold()).foregroundStyle(.yellow)
                        Text(dayOff?.title ?? vignette?.title ?? stage.title).font(.system(.headline, design: .serif)).lineLimit(1)
                        if leap {
                            Text("\(stage.age == 25 ? 22 : 25)세 → \(stage.age)세")
                                .font(.caption.monospacedDigit().bold()).foregroundStyle(.yellow)
                        }
                        Spacer()
                        if let back {
                            Button(action: back) {
                                Text(returnsToReport ? "귀환 기록으로" : replay ? "수첩으로" : "캠프로")
                                    .font(.subheadline.bold()).frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }.accessibilityIdentifier("haesol.briefBack")
                        }
                    }.padding(.horizontal, 16).frame(minHeight: 44).background(.black.opacity(0.72))
                    ZStack(alignment: .bottom) {
                        if let sceneArt = staging.sceneArt {
                            GeometryReader { scene in
                                ZStack {
                                    Image(decorative: sceneArt).resizable().scaledToFill()
                                        .frame(width: scene.size.width, height: scene.size.height)
                                        .blur(radius: 16).brightness(-0.30).clipped()
                                        .allowsHitTesting(false).accessibilityHidden(true)
                                    Image(sceneArt).resizable().scaledToFit()
                                        .accessibilityLabel(dayOff?.title ?? "다섯 명에게 동시에 번지는 검붉은 기운")
                                        .accessibilityIdentifier(dayOff == nil ? "haesol.ending.illustration" : "haesol.life.illustration")
                                }
                                .frame(width: scene.size.width, height: scene.size.height)
                                .contentShape(Rectangle()).clipped()
                            }
                        } else {
                            HStack(spacing: 0) {
                                portrait(leap && !reduced && !revealAge ? youngerPortrait : staging.leftArt,
                                         listening: staging.speakerSide == 2, onLeft: true)
                                portrait(staging.rightArt, listening: staging.speakerSide == 1, onLeft: false)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        HStack(alignment: .center, spacing: 14) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 7) {
                                    if staging.speakerSide == 0 {
                                        Image(systemName: line?.speaker == "기록" ? "text.book.closed" : "waveform")
                                            .foregroundStyle(.orange).accessibilityHidden(true)
                                    }
                                    Text(line?.displaySpeaker(operatorName: model.save.profile.journey?.operatorName ?? "서윤") ?? "기록").font(.headline.bold()).foregroundStyle(.yellow).shadow(color: .black, radius: 2)
                                        .accessibilityIdentifier("haesol.speaker")
                                }
                                ScrollView {
                                    Text(Names.render(line?.text ?? stage.memory, profile: model.save.profile)).font(.system(.title3, design: .serif))
                                        .lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading)
                                        .accessibilityIdentifier("haesol.line")
                                }.id(index)
                            }
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(index + 1) / \(lines.count)")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                Button(nextTitle, action: next)
                                    .buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
                                    .accessibilityIdentifier("haesol.next")
                                if let skip, after || index + 1 < lines.count {
                                    Button(after ? "쉬는 날 읽기" : "대화 건너뛰기", action: skip).font(.caption)
                                        .frame(minHeight: 34).accessibilityIdentifier(after ? "haesol.afterword.life" : "haesol.skip")
                                }
                            }.fixedSize(horizontal: true, vertical: false)
                        }.padding(.horizontal, 20).padding(.vertical, 10).frame(height: boxHeight)
                         .background { HaesolCaptionShade() }
                    }
                }
            }.frame(width: g.size.width, height: g.size.height).clipped()
             .task(id: leap) {
                 guard leap && !reduced else { revealAge = true; return }
                 revealAge = false
                 do { try await Task.sleep(for: .milliseconds(430)) } catch { return }
                 withAnimation(.easeOut(duration: 0.65)) { revealAge = true }
             }
        }
    }

    private func portrait(_ art: String?, listening: Bool, onLeft: Bool) -> some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                if let art {
                    Image(art).resizable().scaledToFit()
                        .frame(width: g.size.width, height: g.size.height * 1.30, alignment: .top)
                        .frame(width: g.size.width, height: g.size.height, alignment: .top)
                        .offset(x: g.size.width * (onLeft ? 0.10 : -0.10))
                        .saturation(listening ? 0.73 : 1).brightness(listening ? -0.12 : 0)
                        .id(art).transition(.opacity)
                }
            }.frame(width: g.size.width, height: g.size.height, alignment: .bottom).clipped()
             .mask(LinearGradient(stops: [.init(color: .black.opacity(0.92), location: 0),
                                          .init(color: .black, location: 0.14), .init(color: .black, location: 1)],
                                  startPoint: .leading, endPoint: .trailing))
             .animation(reduced ? nil : .easeInOut(duration: 0.18), value: art)
             .animation(reduced ? nil : .easeInOut(duration: 0.18), value: listening)
        }.accessibilityHidden(true)
    }
}

private struct HaesolEndingView: View {
    let finish: () -> Void
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 2) {
                    ForEach(["HSPortrait22", "HSPortrait25", "HaesolBefore"], id: \.self) { name in
                        Image(name).resizable().scaledToFill()
                            .frame(width: (g.size.width - 4)/3, height: g.size.height, alignment: .top)
                            .clipped().accessibilityHidden(true)
                    }
                }
                LinearGradient(colors: [.clear, .black.opacity(0.26), .black.opacity(0.95)],
                               startPoint: .top, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("해솔의 수첩 · 마지막 장").font(.caption.bold()).foregroundStyle(.yellow)
                        Text("다섯 잔의 커피").font(.system(size: 30, weight: .bold, design: .serif))
                        Text("구겨진 영수증 뒷면에, 사진을 한 장 붙여 두었다.").font(.callout)
                    }
                    Spacer()
                    Button("수첩 덮고 캠프로", action: finish).buttonStyle(.borderedProminent).tint(.orange)
                        .controlSize(.large).accessibilityIdentifier("haesol.ending.finish")
                }.padding(18)
            }.frame(width: g.size.width, height: g.size.height)
        }
    }
}

private struct HaesolReportView: View {
    @ObservedObject var runtime: HaesolRuntime
    let openTraining: () -> Void
    @State private var details = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if let data = runtime.archive.receipt {
            GeometryReader { g in
                HStack(spacing: 0) {
                    ZStack(alignment: .bottomLeading) {
                        Image(runtime.stage.returnIllustration(won: data.won, defeated: data.defeated)).resizable().scaledToFill()
                            .frame(width: g.size.width * 0.55, height: g.size.height, alignment: .top)
                            .clipped().contentShape(Rectangle())
                            .accessibilityLabel("\(runtime.stage.age)세 해솔 · \(data.won ? "승리" : "작전 미완료")")
                            .accessibilityIdentifier("haesol.report.art")
                        VStack(alignment: .leading, spacing: 0) {
                            Spacer()
                            VStack(alignment: .leading, spacing: 6) {
                                Label("제\(data.stageID)작전 · \(["일반", "강화", "도전"][min(2, max(0, data.difficulty))])",
                                      systemImage: data.won ? "checkmark.seal" : "arrow.uturn.backward")
                                    .font(.caption.bold()).foregroundStyle(.yellow)
                                Text(data.won ? (data.first ? "첫 작전 완료" : "재도전 완료") :
                                     (data.defeated.map { $0 ? "작전 패배" : "작전 철수" } ?? "작전 미완료"))
                                    .font(.system(.title, design: .serif).bold())
                                Text(runtime.stage.title).font(.headline)
                                Text("\(Int(data.seconds)/60)분 \(Int(data.seconds)%60)초  ·  토벌 \(data.kills)마리")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }.padding(16)
                        }.frame(width: g.size.width * 0.55, height: g.size.height, alignment: .leading)
                            .background(LinearGradient(stops: [.init(color: .clear, location: 0.4),
                                                               .init(color: .black.opacity(0.82), location: 0.94)],
                                                       startPoint: .top, endPoint: .bottom))
                    }.overlay(alignment:.bottomTrailing) {
                        if !reduceMotion && (data.won || data.defeated == true) {
                            HaesolReturnPose(age:runtime.stage.age,won:data.won)
                                .frame(width: min(g.size.width*0.15,132),height:92)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                if let report = data.report {
                                    if data.defeated == true {
                                        Text(data.seconds >= runtime.stage.duration ? "제한 시간 내 목표 미완료" : report.lastHit)
                                            .foregroundStyle(.orange).bold()
                                        let barrier = HaesolBattle.barrierPercent(stage:data.stageID,power:runtime.profile.powerRank,speed:runtime.profile.speedRank)
                                        if data.seconds >= runtime.stage.duration && barrier > 0 && data.stageID != 36 {
                                            Text("보스 결계가 피해의 \(barrier)%를 막아요. 훈련소에서 검날이나 검집을 강화하면 결계가 약해져요.").font(.caption)
                                        } else {
                                            Text(data.seconds >= runtime.stage.duration ? "마지막 1분에는 보스에게 공격을 집중하세요." : report.advice).font(.caption)
                                        }
                                    }
                                    Button("전투 분석 · 이전 기록 비교") { details = true }
                                        .accessibilityIdentifier("haesol.report.details")
                                        .sheet(isPresented:$details) {
                                            HaesolAnalysis(report:report,previous:data.previous,
                                                best:runtime.archive.record(data.stageID,data.difficulty))
                                        }
                                }
                                Text("귀환 정산").font(.subheadline.bold()).foregroundStyle(.secondary)
                                Text(data.previousLevel < runtime.profile.level ? "해솔 Lv.\(data.previousLevel) → \(runtime.profile.level)" : "해솔 Lv.\(runtime.profile.level)")
                                    .font(.system(.title2, design: .serif).bold())
                                row("경험치", "+\(data.xp)")
                                row("작전 수당", "+\(data.coins - data.fieldCoins)")
                                    .accessibilityIdentifier("haesol.receipt.base")
                                row("현장 회수", "+\(data.fieldCoins)")
                                    .accessibilityIdentifier("haesol.receipt.field")
                                Divider()
                                row("받은 수당", "+\(data.coins)")
                                    .foregroundStyle(.yellow).accessibilityIdentifier("haesol.receipt.coins")
                                Text("보유 수당 \(runtime.profile.coins)").font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if data.won {
                            Button("귀환 후일담 읽기") { runtime.readAfterword() }
                                .buttonStyle(.borderedProminent).tint(.orange)
                                .accessibilityIdentifier("haesol.afterword")
                        }
                        if !data.won || !data.first {
                            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                                GridRow {
                                    Button("바로 재도전") { runtime.retryFromReport() }
                                        .buttonStyle(.borderedProminent).tint(.orange)
                                        .accessibilityIdentifier("haesol.retry")
                                    Button("대화부터") { runtime.retryFromReport(showBriefing: true) }
                                        .accessibilityLabel("작전 대화부터 재도전").accessibilityIdentifier("haesol.retry.brief")
                                }
                                GridRow {
                                    Button("훈련소", action: openTraining).accessibilityIdentifier("haesol.report.training")
                                    Button("캠프로") { runtime.finishReport() }.accessibilityIdentifier("haesol.report.camp")
                                }
                            }.buttonStyle(.bordered).controlSize(.regular).font(.subheadline)
                        }
                    }.controlSize(.large).padding(.horizontal, 16).padding(.vertical, 10)
                     .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                     .background(Color(red: 0.036, green: 0.047, blue: 0.061).opacity(0.94))
                }
            }
        }
    }
    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).monospacedDigit().bold()
        }.font(.subheadline).accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue(value)
    }
}

struct HaesolAnalysis: View {
    let report: HaesolRunReport
    let previous: HaesolRunReport?
    let best: HaesolStageHistory?
    @Environment(\.dismiss) private var dismiss
    private let amber = Color(red:1,green:0.74,blue:0.35)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Text("Lv.\(report.level)   ·   \(report.kills) 토벌   ·   \(report.forms) 각성   ·   \(HaesolRunReport.clock(report.seconds))")
                        .font(.headline.monospacedDigit()).foregroundStyle(amber)
                    Text("정예 \(report.elites)   중간 보스 \(report.midbosses)   아이템 \(report.pickups)   받은 피해 \(Int(report.taken.rounded()))")
                    Text("기술별 유효 피해   \(Int(report.total))").font(.headline)
                    if report.ranking.isEmpty { Text("기록된 피해가 없습니다.") }
                    ForEach(report.ranking,id:\.self) { key in
                        let damage = report.dealt[key] ?? 0
                        let share = damage / max(1,report.total)
                        HStack {
                            Text(key).frame(width:110,alignment:.leading)
                            ProgressView(value:share).tint(key == report.ranking.first ? amber : .mint)
                            Text("\(Int(damage))  ·  \(share*100,specifier:"%.1f")%").monospacedDigit().frame(width:143,alignment:.trailing)
                        }
                    }
                    Text("일반 공격과 각성 이후의 피해를 합산하며, 남은 체력을 넘긴 피해는 제외합니다.").font(.caption).foregroundStyle(.secondary)
                    Divider()
                    Text("같은 작전 · 같은 난도").font(.headline)
                    if let previous {
                        metric("토벌 수",report.kills,previous.kills)
                        metric("유효 피해",Int(report.total),Int(previous.total))
                        metric("생존 시간(초)",Int(report.seconds),Int(previous.seconds))
                        metric("받은 피해",Int(report.taken),Int(previous.taken))
                    } else { Text("첫 기록입니다. 다음 출격부터 직전 기록과 비교합니다.") }
                    if let best {
                        Text("개인 최고 기록").font(.headline).foregroundStyle(amber)
                        Text("최다 토벌 \(best.kills)   ·   최대 피해 \(Int(best.damage))   ·   최장 생존 \(HaesolRunReport.clock(best.survival))")
                        if let s = best.fastestBoss { Text("최단 보스전 \(s,specifier:"%.1f")초") }
                        if let loss = best.leastTakenOnWin { Text("완주 시 최소 피격 피해 \(Int(loss))") }
                    }
                }.padding(20)
            }.navigationTitle("전투 분석").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("완료") { dismiss() } }
        }.preferredColorScheme(.dark).presentationCompactAdaptation(.fullScreenCover)
    }
    private func metric(_ name:String,_ current:Int,_ old:Int) -> some View {
        LabeledContent(name,value:"\(old) → \(current)  (\(String(format:"%+d",current-old)))")
    }
}
