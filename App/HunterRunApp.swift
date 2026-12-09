import SwiftUI
import UniformTypeIdentifiers

@main struct HunterRunApp: App {
    @UIApplicationDelegateAdaptor(HaesolOrientation.self) private var orientation
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            content.environmentObject(model).preferredColorScheme(.dark)
                .onChange(of: scenePhase) { _, phase in
                    model.sceneChanged(active: phase == .active)
                    if phase != .active { model.persist() }
                }
        }
    }
    @ViewBuilder private var content: some View {
#if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-transition-frame") {
            TransitionFrameCheckView()
        } else if ProcessInfo.processInfo.arguments.contains("--ui-testing-portrait") {
            OperatorVisualCheckView()
        } else { LaunchGateView().environment(\.operatorLifeReduceMotionOverride, ProcessInfo.processInfo.arguments.contains("--life-reduce-motion")) }
#else
        LaunchGateView()
#endif
    }
}
enum Theme {
    static let ink = Color(red: 0.035, green: 0.065, blue: 0.09)
    static let teal = Color(red: 0.23, green: 0.86, blue: 0.83)
    static let muted = Color(red: 0.64, green: 0.71, blue: 0.76)
}
struct RootView: View {
    var launchCovered = false
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var tabTransition: TabTransition?
    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                TabView(selection: $model.selectedTab) {
                    HomeView(transitionCovered: launchCovered || tabTransition != nil).toolbar(.hidden, for: .tabBar).tag(0).tabItem { Label("홈", systemImage: "house") }
                    HunterView().toolbar(.hidden, for: .tabBar).tag(1).tabItem { Label("헌터", systemImage: "person.crop.circle") }
                    SetupView().toolbar(.hidden, for: .tabBar).tag(2).tabItem { Label("헌터 활동", systemImage: "figure.run") }
                    NavigationStack { AssociationView() }.toolbar(.hidden, for: .tabBar).tag(3).tabItem { Label("협회 관리", systemImage: "building.2") }
                    CodexView().toolbar(.hidden, for: .tabBar).tag(4).tabItem { Label("도감", systemImage: "book") }
                }
                .toolbar(.hidden, for: .tabBar)
                HunterTabBar(onSelect: selectTab, isTransitioning: tabTransition != nil)
            }
            .allowsHitTesting(tabTransition == nil)
            .accessibilityHidden(tabTransition != nil)
            if let tabTransition {
                TabTransitionView(transition: tabTransition).ignoresSafeArea()
            }
#if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-transition-clock") {
                Text(String(format: "%.3f", tabTransition?.clock.elapsed ?? -1))
                    .accessibilityIdentifier("transition.elapsed").opacity(0.01).allowsHitTesting(false)
            }
#endif
        }
        .background(Theme.ink.ignoresSafeArea())
        .tint(Theme.teal)
        .onAppear { model.refreshLobbyMusic(); model.refreshActivityDisplay() }
        .onChange(of: model.selectedTab) { _, selected in
            model.refreshLobbyMusic()
            if let tabTransition, selected != tabTransition.destination { self.tabTransition = nil }
        }
        .onChange(of: scenePhase) { _, phase in
            tabTransition?.clock.setActive(phase == .active, at: ProcessInfo.processInfo.systemUptime)
        }
        .task(id: tabTransition?.id) {
            while !Task.isCancelled, tabTransition != nil {
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
                guard !Task.isCancelled else { return }
                if scenePhase == .active {
                    tabTransition?.clock.advance(to: ProcessInfo.processInfo.systemUptime)
                    guard let transition = tabTransition else { return }
                    if transition.clock.handedOff { model.selectedTab = transition.destination }
                    if transition.clock.complete { tabTransition = nil }
                }
            }
        }
        .onChange(of: model.showAssociation) { _, _ in model.refreshLobbyMusic() }
        .onChange(of: model.showRun) { _, _ in model.refreshLobbyMusic(); model.refreshActivityDisplay() }
        .onChange(of: model.showDefense) { _, _ in model.refreshLobbyMusic(); model.refreshActivityDisplay() }
        .onChange(of: model.showHaesol) { _, _ in model.refreshLobbyMusic() }
        .onChange(of: model.engine?.session.phase) { _, _ in model.refreshActivityDisplay() }
        .fullScreenCover(isPresented: $model.showWelcome, onDismiss: {
            if model.startStoryAfterWelcome { model.startStoryAfterWelcome = false; model.showStories = true }
        }) {
            if model.save.profile.journey?.registered == true { WelcomeView() } else { RegistrationView() }
        }
        .fullScreenCover(isPresented: $model.showSettings, onDismiss: {
            if model.replayWelcomeAfterSettings { model.replayWelcomeAfterSettings = false; model.showWelcome = true }
        }) { SettingsView() }
        .fullScreenCover(isPresented: $model.showStories) { NavigationStack { StoryArchiveView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { model.showStories = false }.buttonStyle(GameControlStyle()) } } } }
        .fullScreenCover(isPresented: $model.showOperator) { NavigationStack { OperatorConversationView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { model.showOperator = false }.buttonStyle(GameControlStyle()) } } } }
        .fullScreenCover(isPresented: $model.showReturnBriefing) { ReturnBriefingView() }
        .fullScreenCover(isPresented: $model.showRun) { ActiveRunView().environmentObject(model) }
        .fullScreenCover(isPresented: $model.showHaesol, onDismiss: {
            HaesolOrientation.setLandscape(false)
            model.refreshLobbyMusic()
        }) { HaesolSideView().environmentObject(model) }
        .fullScreenCover(isPresented: $model.showDefense) { DefenseSessionView(runtime: model.defenseRuntime).environmentObject(model) }
        .fullScreenCover(item: $model.growthCelebration) { GrowthCelebrationView(celebration: $0).environmentObject(model) }
        .alert("안내", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("확인") { model.notice = nil }
        } message: { Text(model.notice ?? "") }
    }

    private func selectTab(_ destination: Int) {
        guard destination != model.selectedTab, tabTransition == nil else { return }
        model.interfaceFeedback()
        var skipAnimationForTesting = false
#if DEBUG && targetEnvironment(simulator)
        skipAnimationForTesting = ProcessInfo.processInfo.arguments.contains("--ui-testing-skip-title") && !ProcessInfo.processInfo.arguments.contains("--ui-testing-transitions")
#endif
        if reduceMotion || skipAnimationForTesting {
            model.selectedTab = destination
            return
        }
        let transition = TabTransition(destination: destination, spec: .forTab(destination))
        tabTransition = transition
    }
}
struct HomeView: View {
    @EnvironmentObject var model: AppModel
    var transitionCovered = false
    @Environment(\.scenePhase) private var lifeScenePhase
    @Environment(\.accessibilityReduceMotion) private var lifeSystemReduceMotion
    @Environment(\.operatorLifeReduceMotionOverride) private var lifeReduceMotionOverride
    private var lifeReduceMotion: Bool { lifeSystemReduceMotion || lifeReduceMotionOverride }
    @AppStorage("operatorMotionEnabled") private var lifeMotionEnabled = true
    @StateObject private var life = OperatorLifeRuntime()
    private var lifeVisible: Bool {
        model.selectedTab == 0 && !model.showStories && !model.showOperator && !model.showSettings
        && !model.showAssociation && !model.showRun && !model.showDefense && !model.showWelcome && !model.showReturnBriefing
        && !model.showHaesol && lifeScenePhase == .active && !transitionCovered && model.notice == nil && model.growthCelebration == nil
    }
    private func configureLife() { life.configure(available: lifeVisible, motionEnabled: lifeMotionEnabled, reducedMotion: lifeReduceMotion) }
    private var homeGreeting: String {
        if lifeMotionEnabled, let cue = life.cue { return (model.save.profile.journey?.operatorName ?? "서윤") + "\n" + cue }
        return model.save.profile.expeditions?.briefing?.acknowledged == false ? "다녀오셨어요! 오늘의 기록을 함께 볼까요?" : "오셨네요! 오늘도 함께해요."
    }
    private var homeVersion: String { "HUNTER RUN · \(appVersion)" }
    @ViewBuilder private var homePortrait: some View {
        OperatorLifeStage<OperatorPoseRenderer>(runtime: life)
    }
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("HUNTER RUN").font(.system(.title2, design: .rounded, weight: .black)).italic()
                            Text("헌터 협회 · " + AssociationStage.name(model.save.profile)).font(.caption).foregroundStyle(.white.opacity(0.8))
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(model.save.profile.name).font(.headline).lineLimit(1).minimumScaleFactor(0.8).accessibilityIdentifier("home.profile")
                            Text("\(model.save.profile.growth.rank)급 · Lv.\(model.save.profile.level)").font(.caption).foregroundStyle(Theme.muted)
                            Button { model.showSettings = true } label: {
                                Image(systemName: "gearshape.fill").font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(.white).frame(width: 44, height: 44)
                                    .background(.black.opacity(0.28), in: Circle())
                            }.buttonStyle(.plain).accessibilityLabel("설정").accessibilityIdentifier("home.settings")
                        }
                    }
                    Button {
                        if life.consumeTap() { return }
                        model.operatorChatActivity = life.phase.rawValue
                        model.showOperator = true
                    } label: { Color.clear.frame(maxWidth: .infinity).frame(minHeight: 180).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("오퍼레이터와 대화").accessibilityIdentifier("home.operator").disabled(model.growthLocked)
#if DEBUG && targetEnvironment(simulator)
                        .accessibilityValue(life.testingAccessibilityValue)
#endif
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(homeGreeting)
                            .font(.headline).accessibilityIdentifier("home.greeting")
                        if model.save.profile.expeditions?.briefing?.acknowledged == false {
                            Button { model.openReturnBriefing() } label: {
                                Label("새 귀환 보고", systemImage: "sparkle")
                            }.buttonStyle(.plain).foregroundStyle(Theme.teal).accessibilityIdentifier("home.return")
                        }
                        Button { model.showStories = true } label: {
                            let unread = (model.narratives?.main ?? []).filter { model.save.profile.journey?.unlocked.contains($0.id) == true && model.save.profile.journey?.completed.contains($0.id) != true }.count
                            Label(unread > 0 ? "스토리 · 새 이야기 \(unread)편" : "스토리 · 우리 지부의 기록", systemImage: "book.closed").font(.subheadline).foregroundStyle(Theme.teal)
                        }.buttonStyle(.plain).accessibilityIdentifier("home.stories")
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    if model.recoverable {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("중단된 활동이 있습니다").font(.headline)
                            HStack {
                                Button("활동 복구") { model.recover() }.buttonStyle(.borderedProminent)
                                Button("기록 종료") { model.endRecovered() }.buttonStyle(.bordered)
                            }
                        }.padding().background(Theme.ink.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
                    }
                    ResourceStrip()
                    Text(homeVersion).font(.caption2.monospaced()).foregroundStyle(Theme.muted).accessibilityIdentifier("home.version")
                }.padding(20)
                .frame(width: geo.size.width).frame(minHeight: geo.size.height)
            }.scrollIndicators(.hidden)
                .background {
                    // Artwork can extend beyond its canvas without enlarging the controls.
                    ZStack {
                        Theme.ink.ignoresSafeArea()
                        Image(AssociationStage.artwork(model.save.profile)).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                            .ignoresSafeArea(edges: .top)
                        homePortrait
                            .frame(width: geo.size.width * 1.08, height: geo.size.height * 0.88)
                            .offset(y: -geo.size.height * 0.015)
                        LinearGradient(colors: [.black.opacity(0.5), .clear, Theme.ink], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea()
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .onAppear(perform: configureLife)
                .onDisappear { life.configure(available: false, motionEnabled: lifeMotionEnabled, reducedMotion: lifeReduceMotion) }
                .onChange(of: lifeVisible) { _, _ in configureLife() }
                .onChange(of: lifeMotionEnabled) { _, _ in configureLife() }
                .onChange(of: lifeReduceMotion) { _, _ in configureLife() }
        }
    }
}
struct ActiveRunView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmEnd = false
    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            if let run = model.engine?.session {
                if run.phase == .finished { result(run) }
                else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            HStack {
                                eyebrow(run.simulated ? "SIMULATION" : "HUNTER ASSIGNMENT")
                                Spacer()
                                Text(stateName(run)).font(.caption.bold()).foregroundStyle(Theme.teal)
                            }
                            Text((run.mode ?? .contract).activityTitle(boss: run.boss != nil)).font(.title2.bold())
                            Text(run.isIndoor ? clock(run.activeSeconds) : String(format: "%.2f", run.distance / 1000)).font(.system(size: 64, weight: .light, design: .rounded)).minimumScaleFactor(0.65)
                            Text(run.isIndoor ? run.activityEnvironment.title : "KILOMETERS").font(.caption.monospaced()).foregroundStyle(Theme.muted)
                            HStack {
                                metric(run.isIndoor ? "걸음 수" : "활동시간", run.isIndoor ? "\(run.steps ?? 0)" : clock(run.workoutSeconds ?? run.activeSeconds))
                                Spacer()
                                if run.isIndoor { metric("움직임", model.movement == .walking || model.movement == .running ? "감지 중" : "대기") }
                                else { metric("현재 페이스", model.currentSpeed > 0.5 ? pace(model.currentSpeed) + " /km" : "—") }
                                Spacer()
                                metric("목표", run.goalLabel)
                            }
                            Text(run.isIndoor ? "움직임이 확인된 시간만 인정해요. 걸음 수는 늦게 갱신될 수 있어요." : "움직인 시간 \(clock(run.activeSeconds)) · 현재 페이스는 최근 40초 거리 기준 · 정지하거나 GPS가 불안정하면 — 로 표시해요.").font(.caption2).foregroundStyle(Theme.muted)
                            if !run.isIndoor {
                                HStack {
                                    Label("전체 평균 페이스", systemImage: "speedometer")
                                    Spacer()
                                    Text(averagePace(seconds: run.workoutSeconds ?? run.activeSeconds, distance: run.distance))
                                        .monospacedDigit().foregroundStyle(Theme.teal)
                                }.font(.callout)
                                Text("평균은 일시정지를 제외한 활동시간 기준이에요. 1km마다 거리 안내가 나와요.")
                                    .font(.caption2).foregroundStyle(Theme.muted)
                            }
                            if !run.isIndoor {
                                HStack(spacing: 14) {
                                    Label("움직임 · \(movementName(model.movement))", systemImage: "figure.run")
                                    Label(signalName(model.signal), systemImage: "location")
                                }.font(.caption.bold()).foregroundStyle(Theme.teal).accessibilityIdentifier("activity.movement")
                                if model.signal != .good && !run.simulated {
                                    Text(model.sensor.outdoorSignalHint).font(.caption2).foregroundStyle(Theme.muted)
                                        .accessibilityIdentifier("activity.gps-hint")
                                }
                                if run.mode == .contract || run.mode == .gate {
                                    Text(model.movement == .running && model.signal == .good
                                         ? "달리기와 위치 신호가 확인됐어요. 다음에 몬스터를 만나면 토벌할 수 있어요."
                                         : "달리기가 감지되고 GPS 신호가 좋아야 새 토벌을 시작해요. 조건이 맞지 않으면 조사로 이어질 수 있어요.")
                                        .font(.caption).foregroundStyle(Theme.muted).accessibilityIdentifier("activity.combat-eligibility")
                                }
                            }
                            if run.activityGoal.kind != .free || run.activeTimeLimit != nil { ProgressView(value: run.goalProgress).tint(Theme.teal) }
                            else { Text("자유 활동 · 확보한 성과는 종료할 때 저장됩니다").font(.caption).foregroundStyle(Theme.muted) }
                            if run.isIndoor {
                                Text("실내 활동 보상 50% · 자동 종료까지 \(clock(max(0, (run.activeTimeLimit ?? 3600) - run.activeSeconds)))").font(.caption).foregroundStyle(Theme.teal).accessibilityIdentifier("activity.indoor-limit")
                            }
                            if AccelerationRules.isRecovering(run) {
                                Text(run.intensityCount >= 2 ? "회복 이동 · 이번 활동의 가속을 마쳤어요" : "회복 이동 · 다음 가속까지 \(max(0, Int(ceil(180 - (run.activeSeconds - run.lastIntensityAt)))))초")
                                    .font(.caption).foregroundStyle(Theme.teal).accessibilityIdentifier("activity.recovery")
                            }
                            if let boss = run.boss { BossHPView(name: boss.definition.name, remaining: boss.remainingHP, maximum: boss.maximumHP, phase: boss.phaseName) }
                            VStack(alignment: .leading, spacing: 12) {
                                eyebrow("OPERATOR")
                                Text(run.event?.template.title ?? (run.phase == .calibrating ? "신호를 확인하고 있어요" : "주변을 살펴보고 있어요")).font(.title2.bold())
                                Text(model.operatorCaption ?? eventMessage(run)).foregroundStyle(Theme.muted).accessibilityIdentifier("activity.caption")
                                if run.isIndoor { Text(eventMessage(run)).font(.headline).foregroundStyle(Theme.teal) }
                                if let event = run.event {
                                    if event.battle == nil && event.template.burstSeconds != nil {
                                        Text(event.stage == .armed ? "가속 선택 대기 · 평소 페이스면 유지/조사로 전환" : event.stage == .briefing ? "안내 후 시작해요" : "가속 남은 시간 · \(max(0, Int(ceil((event.template.burstSeconds ?? 10) - event.elapsed))))초")
                                            .font(.headline).foregroundStyle(Theme.teal).accessibilityIdentifier("activity.burst")
                                    }
                                    if let battle = event.battle {
                                        CombatFocusView(run: run, battle: battle, movement: model.movement, signal: model.signal)
                                    } else { ProgressView(value: event.progress).tint(Theme.teal) }
                                    if let battle = event.battle {
                                        Text("몬스터 HP \(Int(event.hp)) / \(Int(event.startingHP)) · 공격 \(battle.attacks)회")
                                            .font(.headline).foregroundStyle(Theme.teal).accessibilityIdentifier("activity.combat.hp")
                                        Text("다음 공격 · \(Int(battle.remainder)) / 75 m")
                                            .font(.caption.monospacedDigit()).accessibilityIdentifier("activity.combat.distance")
                                        if run.boss?.definition.id == "corrupted-hunter", run.lastVerifiedStepAt != nil,
                                           model.movement == .walking || model.signal != .good {
                                            Text("안전 관측 · 확인된 걸음으로 연결을 안정화해요. 시간 기반 진행이며 이동거리에는 더하지 않아요.")
                                                .font(.caption).foregroundStyle(Theme.teal)
                                        } else {
                                            Text(EnduranceGuidance.state(for:run,movement:model.movement,signal:model.signal).message)
                                                .font(.callout).foregroundStyle(Theme.teal).accessibilityIdentifier("activity.combat.status")
                                            Text("전체 이동거리와 별도 · 조우 안내 뒤 인정된 달리기 거리마다 공격해요.")
                                                .font(.caption).foregroundStyle(Theme.muted)
                                        }
                                    } else if event.template.kind == .endurance {
                                        Text("장기전 · 달리기 인정 거리 \(Int(event.traveledDistance ?? 0)) / \(Int(event.template.targetDistance ?? 400)) m")
                                            .font(.caption).foregroundStyle(Theme.teal).accessibilityIdentifier("activity.endurance.distance")
                                        Text("전체 이동거리와 별도 · 조우 후 GPS가 양호한 달리기 구간만 누적해요.")
                                            .font(.caption).foregroundStyle(Theme.muted)
                                        Text(EnduranceGuidance.state(for: run, movement: model.movement, signal: model.signal).message)
                                            .font(.callout).foregroundStyle(Theme.teal).accessibilityIdentifier("activity.endurance.status")
                                    }
                                }
                            }.card()
                            HStack {
                                Label(run.isIndoor ? (model.signal == .good ? "움직임 감지 중" : "움직임을 기다려요") : signalName(model.signal), systemImage: run.isIndoor ? "waveform.path" : "antenna.radiowaves.left.and.right")
                                Spacer()
                                if !run.usesThreeSlotEquipment { Text("HP \(Int(run.hp))").monospacedDigit().accessibilityIdentifier("activity.player.hp") }
                            }.font(.caption).foregroundStyle(Theme.muted)
                            if let notice = model.notice {
                                Text(notice).foregroundStyle(.orange).font(.callout)
                            }
                            if run.manualPause || run.interruption {
                                Button("계속") { model.resume() }.buttonStyle(GameButtonStyle(primary: true))
                            } else {
                                Button("일시정지") { model.pause() }.buttonStyle(GameButtonStyle(primary: true))
                            }
                            Button("활동 종료") { confirmEnd = true }.buttonStyle(GameButtonStyle())
                            if AppModel.testHarness && run.simulated { mockControls }
                        }.padding(24)
                    }
                }
            }
        }
        .environment(\.labyrinthStyle, true)
        .confirmationDialog("확보한 기록과 보상을 저장하고 종료할까요?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("저장하고 종료") { model.finish() }
        }
    }
    private func result(_ run: RunSession) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                eyebrow(run.simulated ? "SIMULATION COMPLETE" : "MISSION REPORT")
                Text("활동 보고").font(.largeTitle.bold())
                HStack { metric(run.isIndoor ? "실내 걸음 수" : "거리", run.isIndoor ? "\(run.steps ?? 0)" : String(format: "%.2f km", run.distance / 1000)); Spacer(); metric(run.isIndoor ? "활동시간" : "경과시간", clock(run.isIndoor ? run.activeSeconds : (run.elapsedSeconds ?? run.activeSeconds))) }
                if !run.isIndoor {
                    HStack { metric("움직인 시간", clock(run.activeSeconds)); Spacer(); metric("전체 평균 페이스", averagePace(seconds: run.elapsedSeconds ?? run.activeSeconds, distance: run.distance)) }
                }
                Text(!run.simulated && !ActivityRecordPolicy.qualifies(run.activeSeconds)
                     ? "활동시간이 3분 미만이라 기록과 보상을 남기지 않았어요."
                     : run.reachedGoal ? "목표 활동을 마쳤습니다." : "확보한 성과를 정리했습니다.")
                    .foregroundStyle(Theme.muted)
                if let report = run.simulated ? PaceLearning.report(run, memory: nil) : model.lastSummary?.paceReport { PaceFeedbackView(report: report, simulated: run.simulated) }
                if run.simulated || ActivityRecordPolicy.qualifies(run.activeSeconds) {
                    ForEach(run.records) { record in
                        HStack { Text(record.title); Spacer(); Text(outcomeName(record.outcome)).foregroundStyle(Theme.teal) }.card()
                    }
                }
                if run.simulated {
                    Text("모의 활동입니다. 실제 경험치와 자원은 변경되지 않았습니다.").foregroundStyle(Theme.muted)
                } else if let summary = model.lastSummary {
                    RunInsightCard(run: summary)
                    ActivityGrowthCard(run: summary)
                    if let gifts = summary.foundGifts, !gifts.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("탐험에서 발견한 작은 선물", systemImage: "gift").font(.headline)
                            ForEach(Array(gifts.enumerated()), id: \.offset) { _, gift in Label(gift.name, systemImage: gift.symbol) }
                            Text("오퍼레이터와 대화할 때 건넬 수 있어요.").font(.caption).foregroundStyle(Theme.muted)
                        }.card().accessibilityIdentifier("activity.found-gifts")
                    }
                    if let completion = summary.completion { Label(completion.title, systemImage: "checkmark.seal.fill").foregroundStyle(Theme.teal) }
                    RewardReceiptView(run: summary)
                    if summary.rewardPercent == 50 { Text("실내 활동 보상 50%가 적용됐어요. 의뢰 완료 보상과 핵심 재료는 그대로예요.").font(.caption).foregroundStyle(Theme.muted) }
                    if let boss = summary.majorBoss { BossReportView(report: boss) }
                    Text("장비 보관함과 지부 관리에서 획득한 자원을 사용할 수 있습니다.").font(.caption).foregroundStyle(Theme.muted)
                }
                if let notice = model.notice {
                    Text(notice).foregroundStyle(.orange)
                    Button("결과 저장 재시도") { model.finish() }.buttonStyle(GameButtonStyle())
                }
                Button("협회로 돌아가기") { model.closeResult(); model.selectedTab = 0 }.buttonStyle(GameButtonStyle(primary: true)).disabled(!model.resultSaved)
            }.padding(24)
        }
    }
    private var mockControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("개발자 센서").font(.headline)
            Picker("이동", selection: $model.mockMovement) {
                Text("달리기").tag(Movement.running); Text("걷기").tag(Movement.walking)
                Text("정지").tag(Movement.stationary); Text("차량").tag(Movement.vehicle)
            }.pickerStyle(.segmented)
            Picker("GPS", selection: $model.mockSignal) {
                Text("양호").tag(Signal.good); Text("약함").tag(Signal.degraded); Text("없음").tag(Signal.unavailable)
            }.pickerStyle(.segmented)
            Text(String(format: "속도 %.1f km/h", model.mockSpeed * 3.6))
            Slider(value: $model.mockSpeed, in: 0...6)
            Picker("진행 속도", selection: $model.mockRate) { Text("1배").tag(1); Text("5배").tag(5); Text("10배").tag(10) }.pickerStyle(.segmented)
            Button("중단 복구 모의 실험") { model.recoveryDrill() }.buttonStyle(GameButtonStyle())
        }.card()
    }
    private func eventMessage(_ run: RunSession) -> String {
        if run.isIndoor {
            guard let event = run.event else { return "편하게 움직이며 훈련 게이트를 조사해요." }
            return event.template.kind == .discovery ? "움직이는 동안 흔적을 조사해요." : "움직임 유지 · 남은 \(max(0, Int(ceil(event.template.duration - event.elapsed))))초"
        }
        guard let event = run.event else { return "편안한 페이스로 함께 이동해요. 잠시 멈춰도 괜찮아요!" }
        if event.stage == .briefing { return "지금 필요한 행동을 안내하고 있어요." }
        if event.battle != nil { return "편안한 달리기를 이어가요. 인정된 거리 75m마다 공격하며, 장비에 따라 필요한 공격 횟수가 달라져요." }
        if event.stage == .armed { return event.template.kind == .boss ? "안전하면 가속 공격을 선택해요. 아니면 유지 공격으로 이어가요." : "안전하면 가속해도 좋아요. 아니면 흔적을 함께 조사해요." }
        if event.template.kind == .endurance { return "달리기로 인정된 거리 \(Int(event.template.targetDistance ?? 400))m를 모아요. 걷거나 쉬는 동안에는 진행도가 유지돼요." }
        if event.template.kind == .ambush { return "더 빨라질 필요 없이 달리기를 이어가요. 멈춰야 할 때는 기다릴게요." }
        return event.template.kind == .discovery ? "주변 흔적을 모으고 있어요!" : "안내받은 페이스로 함께 가요. 멈춰야 할 때는 편하게 멈춰요."
    }
    private func stateName(_ run: RunSession) -> String {
        switch run.phase { case .calibrating: return "준비 중"; case .moving: return "활동 중"; case .paused: return "일시정지"; case .interrupted: return "중단"; case .finished: return "완료" }
    }
    private func movementName(_ movement: Movement) -> String {
        switch movement { case .running: return "달리기"; case .walking: return "걷기"; case .stationary: return "정지"; case .vehicle: return "차량"; case .unknown: return "확인 중" }
    }
}
struct HunterView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HunterDossier()
                    HStack { metric("마정석", "\(model.save.profile.crystals)"); Spacer(); metric("조사 데이터", "\(model.save.profile.research)") }.card()
                    ResourceStrip()
                    NavigationLink { PaceProfileView() } label: { DossierLink(title: "나의 활동 기준", subtitle: "현장 기록으로 맞추는 페이스", icon: "waveform.path") }.accessibilityIdentifier("hunter.pace")
                    NavigationLink { EquipmentView() } label: { DossierLink(title: "장비 보관함", subtitle: "출발 전, 장비를 정비해요", icon: "shield.lefthalf.filled") }.accessibilityIdentifier("hunter.equipment")
                    NavigationLink { ActivityReportView() } label: { DossierLink(title: "운동·성장 리포트", subtitle: "달린 기록과 성장의 발자취", icon: "chart.bar.xaxis") }.accessibilityIdentifier("hunter.report")
                    NavigationLink { RankView() } label: { DossierLink(title: "협회 평가 · 승급", subtitle: "다음 등급으로 가는 심사", icon: "checkmark.seal") }
                        .accessibilityIdentifier("hunter.rank")
                    LoadoutStrip()
                    NavigationLink { HistoryView() } label: { Label("활동 기록 전체 보기", systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity, alignment: .leading).card() }
                    Text("최근 활동").font(.title2.bold())
                    if model.save.profile.runs.isEmpty { Text("첫 의뢰를 마치면 기록이 남습니다.").foregroundStyle(Theme.muted) }
                    ForEach(Array(model.save.profile.runs.prefix(3))) { run in
                        NavigationLink { RunDetailView(run: run) } label: { VStack(alignment: .leading, spacing: 8) {
                            Text(run.date, style: .date)
                            Text(run.mode?.title ?? "현장 사냥").font(.caption).foregroundStyle(Theme.teal)
                            Text(run.activityMeasure + " · " + clock(run.seconds)).font(.title3)
                            Text("EXP +\(run.xp)").foregroundStyle(Theme.teal)
                        }.card() }.buttonStyle(.plain)
                    }
                }.padding(22)
            }.labyrinthScreen(artwork: "TransitionHunterArmory").navigationTitle("헌터").navigationBarTitleDisplayMode(.inline)
        }
    }
}
struct FieldArchiveView: View {
    @EnvironmentObject var model: AppModel
    private var events: [MissionTemplate] {
        var all = model.missions?.modes.values.flatMap(\.events) ?? model.content?.events ?? []
        if let extra = model.missions?.extendedContract { all.append(extra) }
        return Array(Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values).sorted { $0.id < $1.id }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    eyebrow("FIELD ARCHIVE")
                    Text("현장 조사 기록").font(.largeTitle.bold())
                    ForEach(events) { event in
                        let known = model.save.profile.runs.contains { $0.records.contains { $0.catalogID == event.id } }
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: known ? "sparkle.magnifyingglass" : "questionmark.diamond").font(.title).foregroundStyle(Theme.teal)
                            Text(known ? event.title : "미발견 신호").font(.headline)
                            Text(known ? "활동 중 확인한 현상입니다." : "의뢰를 진행하면 조사 기록이 열립니다.").font(.caption).foregroundStyle(Theme.muted)
                            if known && model.unlocked("analysis") {
                                let records = model.save.profile.runs.flatMap(\.records).filter { $0.catalogID == event.id }
                                Text("기준 HP \(Int(event.hp)) · 토벌 \(records.filter { $0.defeated == true }.count)회").font(.caption).foregroundStyle(Theme.teal)
                                Text("누적 피해 \(Int(records.reduce(0) { $0 + $1.damage }))").font(.caption)
                            }
                        }.card()
                    }
                    Text("연구부를 확장하면 발견한 현상의 분석 정보가 열립니다. 개체 일러스트는 도감의 개체 목록에서 확인할 수 있습니다.").font(.caption).foregroundStyle(Theme.muted)
                }.padding(22)
            }.labyrinthScreen().navigationTitle("도감").navigationBarTitleDisplayMode(.inline)
        }
    }
}
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var importing = false
    @State private var exported: URL?
    @State private var pendingImport: URL?
    @State private var confirmImport = false
    @State private var confirmReset = false
    @AppStorage("operatorMotionEnabled") private var operatorMotion = true
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                GameSection("헌터 등록") {
                    Text("헌터 · " + model.save.profile.name)
                    NavigationLink("두 사람의 이름 변경") { RenamePartnersView() }
                    Toggle("오퍼레이터 움직임", isOn: $operatorMotion)
                }
                GameSection("협회 BGM") {
                    Toggle("협회 배경음악", isOn: $model.homeMusicEnabled).onChange(of: model.homeMusicEnabled) { _, _ in model.applyHomeMusic() }
                    Slider(value: $model.homeMusicVolume, in: 0...1).accessibilityLabel("협회 BGM 음량").onChange(of: model.homeMusicVolume) { _, _ in model.applyHomeMusic() }
                    Text(model.musicNotice ?? "활동 준비 화면까지 BGM이 이어집니다. 활동을 시작하면 멈춥니다. 다른 앱의 음악이 재생 중이면 쉬어갑니다.").font(.caption)
                }
                GameSection("오디오") {
                    Slider(value: $model.voiceVolume, in: 0...1).onChange(of: model.voiceVolume) { _, _ in model.applyAudio() }
                    Toggle("안내 중 외부 음악 낮추기", isOn: $model.ducking).onChange(of: model.ducking) { _, _ in model.applyAudio() }
                    Button("안내 음성 미리 듣기") { model.audioTest() }
                    Text("오퍼레이터 · 밝고 다정한 목소리. 상황별 한국어 안내가 오프라인으로 재생돼요.").font(.caption)
                }
                GameSection("위치 및 활동 권한") {
                    Label(model.permissionText, systemImage: "location")
                    Button("위치 권한 확인") { model.authorize() }.accessibilityIdentifier("settings.location")
                    Text("야외 활동 시작 시 권한이 없으면 다시 안내해요. iPhone 설정에서 '앱을 사용하는 동안'과 '정확한 위치'를 허용해주세요.").font(.caption)
                    Text("실내 러닝은 GPS 없이 동작 및 피트니스 센서를 사용해요.").font(.caption)
                }
                GameSection("저장") {
                    Button("백업 파일 만들기") { exported = model.exportSave() }
                    if let exported { ShareLink("백업 공유·저장", item: exported) }
                    Button("백업 불러오기") { importing = true }
                    Text("불러오면 현재 진행도가 선택한 백업으로 교체됩니다. 먼저 백업을 저장해주세요.").font(.caption)
                    Button("진행도 초기화", role: .destructive) { confirmReset = true }.disabled(model.growthLocked)
                }
                GameSection("효과음과 진동") {
                    Slider(value: $model.effectsVolume, in: 0...1).accessibilityLabel("효과음 음량").onChange(of: model.effectsVolume) { _, _ in model.applyFeedbackSettings() }
                    Toggle("버튼 진동", isOn: $model.hapticsEnabled).onChange(of: model.hapticsEnabled) { _, _ in model.applyFeedbackSettings() }
                    Button("효과음 미리 듣기") { model.interfaceFeedback("ui-reward") }
                }
                GameSection("진단") {
                    if let url = model.diagnostics() { ShareLink("진단 정보 내보내기", item: url) }
                    Text("진단 파일에는 원시 GPS 좌표와 헌터명을 넣지 않습니다.").font(.caption)
                }
                GameSection("이용 안내") {
                    Button("첫 이용 안내 다시 보기") { model.replayWelcomeAfterSettings = true; model.showSettings = false }.accessibilityIdentifier("settings.welcome")
                    NavigationLink("활동과 성장 가이드") { FieldGuideView() }
                }
                GameSection("앱 정보") {
                    Text("Hunter Run · \(appVersion)")
                    Text("당신의 발걸음으로 이어지는 지부의 이야기").font(.caption)
                    NavigationLink("데이터와 권한 안내") { DataGuideView() }
                }
                }.padding(20)
            }.labyrinthScreen().buttonStyle(GameButtonStyle()).navigationTitle("설정").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { model.showSettings = false }.buttonStyle(GameControlStyle()).accessibilityIdentifier("settings.close") } }
        }
        .onDisappear { model.stopAudioPreview() }
        .confirmationDialog("모든 활동·장비·이야기 진행도를 초기화할까요?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("진행도 초기화", role: .destructive) { model.resetProgress() }
        } message: { Text("이 기기의 진행도와 자동 복구 사본이 초기화돼요. 보관하려면 먼저 백업 파일을 저장해주세요.") }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { pendingImport = url; confirmImport = true }
        }
        .confirmationDialog("현재 진행도를 선택한 백업으로 교체할까요?", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("백업으로 교체", role: .destructive) {
                if let pendingImport { model.importSave(pendingImport) }
                pendingImport = nil
            }
            Button("취소", role: .cancel) { pendingImport = nil }
        }
    }
}
extension View {
    func card() -> some View {
        modifier(RelicPanel())
    }
}
func eyebrow(_ text: String) -> some View { Text(text).font(.caption.monospaced().weight(.semibold)).tracking(2).foregroundStyle(Theme.teal) }
func metric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 6) { Text(label).font(.caption).foregroundStyle(Theme.muted); Text(value).font(.title3.monospacedDigit().bold()) }
}
func clock(_ seconds: Double) -> String {
    let value = max(0, Int(seconds))
    if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, (value / 60) % 60, value % 60) }
    return String(format: "%02d:%02d", value / 60, value % 60)
}
private func pace(_ speed: Double) -> String { let value = Int(1000 / speed); return String(format: "%d′%02d″", value / 60, value % 60) }
func averagePace(seconds: Double, distance: Double) -> String {
    guard seconds.isFinite, distance.isFinite, seconds >= 30, distance >= 100 else { return "—" }
    return pace(distance / seconds) + " /km"
}
private var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
private func signalName(_ signal: Signal) -> String { switch signal { case .good: return "GPS 양호"; case .degraded: return "GPS 약함"; case .unavailable: return "GPS 대기 / 보조 측정" } }
func outcomeName(_ outcome: Outcome) -> String { switch outcome { case .perfect: return "완벽"; case .success: return "성공"; case .partial: return "부분 확보"; case .fail: return "철수"; case .neutral: return "중립 종료" } }
