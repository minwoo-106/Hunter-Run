import SwiftUI
import AVFoundation
import UIKit

final class HaesolOrientation: NSObject, UIApplicationDelegate {
    @MainActor private static var mask: UIInterfaceOrientationMask = .portrait
    @MainActor func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Self.mask }
    @MainActor static func setLandscape(_ enabled: Bool) {
        mask = enabled ? .landscape : .portrait
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }) else { return }
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}

@MainActor final class HaesolRuntime: ObservableObject {
    enum Screen { case entrance, prologue, camp, briefing, battle, report, afterword, ending }
    @Published private(set) var screen: Screen = .entrance {
        didSet {
            guard oldValue != screen else { return }
            overlayScore = nil
            sound.changeScene()
            updateScore()
        }
    }
    @Published var error: String?
    private(set) var archive = HaesolArchive()
    private var writer: HaesolSaveWriter?
    private var saveGeneration = 0
    private(set) var loadFailed = false
    var steering = CGVector.zero
    var aiming: HaesolPoint?
    let sound = HaesolSound()
    var haptic = true
    private var nextPulse = 0.0
    private var nextLayer = 0.0
    private func pulse(_ style:UIImpactFeedbackGenerator.FeedbackStyle, strong:Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        guard haptic, strong || now >= nextPulse else { return }
        nextPulse = now + (strong ? 0.42 : 0.32)
        UIImpactFeedbackGenerator(style:style).impactOccurred()
    }
    private var nextHUD = 0.0
    private var nextSave = 0.0
    private var active = true
    private var audioInterrupted = false
    private var overlayScore: HaesolScore?
    private var interruption: NSObjectProtocol?
    var profile: HaesolProfile { archive.profile }
    var battle: HaesolBattle? { archive.battle }
    var stage: HaesolStage {
        let id = archive.battle?.stageID ?? archive.receipt?.stageID ?? archive.briefingStage ?? 1
        return HaesolCampaign.stages[id - 1]
    }
    var dialogue: [HaesolLine] { screen == .afterword ? stage.outro : stage.intro }

    init() {
        do {
            let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            var directory = base.appendingPathComponent("HunterRun/Haesol", isDirectory: true)
            #if DEBUG && targetEnvironment(simulator)
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "--ui-testing-save"), args.indices.contains(i + 1),
               let id = UUID(uuidString: args[i + 1]) {
                directory = FileManager.default.temporaryDirectory.appendingPathComponent("HunterRunUITests/\(id.uuidString)/Haesol", isDirectory: true)
            }
            #endif
            var disk = HaesolRepository(directory: directory)
            archive = try disk.load()
            #if DEBUG && targetEnvironment(simulator)
            if let i = args.firstIndex(of: "--ui-testing-save"), args.indices.contains(i + 1),
               UUID(uuidString: args[i + 1]) != nil, disk.revision == 0 {
                if args.contains("--ui-testing-haesol-report-36") {
                    archive = try Self.endingTestArchive()
                    try disk.store(archive)
                } else if args.contains("--ui-testing-haesol-cards") {
                    let run = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw", "orbit", "knife"],
                                           startingSkill: "draw", training: 0, seed: 39)
                    var state = try JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as? [String: Any] ?? [:]
                    state["xp"] = run.nextXP
                    archive.prologuePage = nil
                    archive.runID = UUID()
                    archive.battle = try JSONDecoder().decode(HaesolBattle.self, from: JSONSerialization.data(withJSONObject: state))
                    try disk.store(archive)
                }
            }
            #endif
            archive.battle?.setPaused(true)
            writer = HaesolSaveWriter(disk)
        } catch {
            loadFailed = true
            self.error = "해솔의 출격 기록을 열지 못했어요. 본편으로 돌아갔다 다시 열어주세요."
        }
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.audioInterrupted = true
                    self.pause()
                case .ended:
                    self.audioInterrupted = false
                    if options.contains(.shouldResume) { self.updateScore() }
                @unknown default: break
                }
            }
        }
    }
    deinit { if let interruption { NotificationCenter.default.removeObserver(interruption) } }
    #if DEBUG && targetEnvironment(simulator)
    /// UI 회귀용 새 임시 저장소에서만, 실제 보상·해금 규칙을 거쳐 마지막 보고서에 도착한다.
    private static func endingTestArchive() throws -> HaesolArchive {
        var archive = HaesolArchive()
        archive.prologuePage = nil
        for stage in HaesolCampaign.stages {
            if stage.id > 1 {
                let previous = HaesolCampaign.stages[stage.id - 2]
                while !archive.profile.canEnter(stage, difficulty: 0) {
                    guard archive.profile.settle(runID: UUID(), stage: previous, difficulty: 0,
                                                 victory: true, elapsed: previous.duration) != nil
                    else { throw CocoaError(.coderInvalidValue) }
                }
            }
            let before = archive.profile.level
            guard let reward = archive.profile.settle(runID: UUID(), stage: stage, difficulty: 0,
                                                      victory: true, elapsed: stage.duration)
            else { throw CocoaError(.coderInvalidValue) }
            if stage.id == 36 {
                archive.receipt = HaesolReceipt(stageID: stage.id, difficulty: 0, won: true, first: reward.firstClear,
                                                xp: reward.experience, coins: reward.coins, kills: 0,
                                                seconds: stage.duration, previousLevel: before)
            }
        }
        return archive
    }
    #endif
    private func updateScore() {
        guard active, !audioInterrupted, error == nil else { return }
        if let overlayScore { sound.track(overlayScore); return }
        switch screen {
        case .entrance: break
        case .camp: sound.track(.camp)
        case .prologue, .ending, .report: sound.track(.story)
        case .briefing: sound.track(stage.isSpecial ? .tension : .story)
        case .afterword: sound.track(stage.id == 36 ? .tension : .story)
        case .battle:
            if battle?.paused == false { sound.track(stage.isSpecial ? .rank : .patrol) }
            else { sound.quiet() }
        }
    }
    func storyPage(_ line: HaesolLine?, tense: Bool = false) {
        let score: HaesolScore = tense ? .tension : .story
        if overlayScore != score {
            overlayScore = score
            updateScore()
        }
        guard active, !audioInterrupted else { return }
        if let line { sound.speak(line) } else { sound.finishPage() }
    }
    func endStoryOverlay() {
        guard overlayScore != nil else { return }
        overlayScore = nil
        sound.finishPage()
        updateScore()
    }
    func enter() {
        guard screen == .entrance else { return }
        if archive.receipt != nil {
            let atEnding = archive.showingAfterword && stage.id == 36 && archive.line >= stage.outro.count
            screen = atEnding ? .ending : (archive.showingAfterword ? .afterword : .report)
        }
        else if archive.battle != nil { screen = .battle }
        else if archive.briefingStage != nil { screen = .briefing }
        else if archive.pendingProloguePage != nil && !loadFailed { screen = .prologue }
        else { screen = .camp }
        if screen == .briefing || screen == .afterword { playLine() }
    }
    func nextProloguePage() {
        guard screen == .prologue else { return }
        var copy = archive
        guard copy.advancePrologue() else { return }
        if commit(copy), copy.pendingProloguePage == nil { screen = .camp }
    }
    @discardableResult private func commit(_ candidate: HaesolArchive) -> Bool {
        guard !loadFailed, let writer else { return false }
        saveGeneration += 1
        do {
            try writer.store(candidate)
            archive = candidate
            objectWillChange.send()
            return true
        } catch {
            saveFailed()
            return false
        }
    }
    private func saveFailed() {
        archive.battle?.setPaused(true); steering = .zero; aiming = nil; sound.quiet()
        error = "출격 기록을 저장하지 못했어요. 저장 공간을 확인한 뒤 다시 시도해주세요."
    }
    private func checkpoint() {
        saveGeneration += 1
        let generation = saveGeneration
        writer?.checkpoint(archive) { [weak self] in
            guard let self, self.saveGeneration == generation else { return }
            self.saveFailed()
        }
    }
    func learn(_ id: String) {
        var copy = archive
        guard copy.profile.train(id) else { return }
        if commit(copy) { sound.effect("HSReward") }
    }
    func brief(_ stage: HaesolStage, difficulty: Int) {
        guard archive.battle == nil, archive.receipt == nil, profile.canEnter(stage, difficulty: difficulty) else { return }
        var copy = archive
        copy.briefingStage = stage.id; copy.line = 0; copy.difficulty = difficulty
        if commit(copy) { screen = .briefing; playLine() }
    }
    private func playLine() {
        guard active, !audioInterrupted, dialogue.indices.contains(archive.line) else { return }
        sound.speak(dialogue[archive.line])
    }
    func turnPage() {
        guard screen == .briefing || screen == .afterword else { return }
        if archive.line + 1 < dialogue.count {
            var copy = archive; copy.line += 1
            if commit(copy) { playLine() }
        } else if screen == .afterword && stage.id == 36 {
            var copy = archive; copy.line = stage.outro.count
            if commit(copy) { screen = .ending }
        } else if screen == .afterword { finishReport() } else { deploy() }
    }
    func cancelBriefing() {
        var copy = archive; copy.briefingStage = nil; copy.line = 0
        if commit(copy) { screen = .camp }
    }
    func deploy() {
        guard screen == .briefing, archive.battle == nil, profile.canEnter(stage, difficulty: archive.difficulty) else { return }
        startBattle(archive)
    }
    private func startBattle(_ prepared: HaesolArchive) {
        var copy = prepared
        var generator = SystemRandomNumberGenerator()
        guard copy.beginBattle(using: &generator) else { return }
        if commit(copy) {
            screen = .battle; steering = .zero; aiming = nil; nextSave = 8; nextHUD = 0
        }
    }
    func tick(_ delta: Double, viewport: HaesolViewport) {
        guard active, screen == .battle, archive.battle?.paused == false, archive.battle?.cards.isEmpty == true else { return }
        let events = archive.battle?.advance(seconds: delta, moveX: Double(steering.dx), moveY: Double(steering.dy), viewport: viewport) ?? []
        play(events)
        guard let run = archive.battle else { return }
        if run.outcome != "playing" { settle(won: run.outcome == "won"); return }
        if !run.cards.isEmpty { steering = .zero; aiming = nil }
        nextHUD -= delta; nextSave -= delta
        if nextSave <= 0 || !run.cards.isEmpty {
            nextSave = 8
            checkpoint()
        }
        if nextHUD <= 0 || !run.cards.isEmpty { nextHUD = 0.15; objectWillChange.send() }
    }
    func rerollCards() {
        guard battle?.canReroll == true else { return }
        var copy = archive
        copy.battle?.reroll()
        _ = commit(copy)
    }
    func autoGrowth(_ enabled: Bool) {
        var copy = archive
        copy.battle?.setAutoGrowth(enabled)
        _ = commit(copy)
    }
    func pick(_ id: String) {
        guard let run = battle, !run.paused, run.cards.contains(where: { $0.id == id }) else { return }
        var copy = archive; copy.battle?.choose(id)
        if let forms = copy.battle?.awakenings.values {
            copy.discoveredAwakenings = (copy.discoveredAwakenings ?? []).union(forms)
        }
        if commit(copy) {
            if copy.battle?.awakenings.count != run.awakenings.count {
                sound.effect("HSAscend"); pulse(.medium,strong:true)
            } else { sound.effect("HSReward") }
        }
    }
    private func play(_ events: [HaesolHit]) {
        guard !events.isEmpty else { return }
        let kinds = Set(events.map(\.kind))
        // 한 동작의 타격 지점이 여러 개여도 첫 충돌음만 재생한다.
        if let impact = events.first(where:{ $0.kind == "bossImpact" && $0.bossBeat == 0 }) {
            sound.effect(impact.bossUltimate == true ? "HSMeteorImpact" : "HSArmor")
        }
        for role in HaesolCompanion.allCases where kinds.contains(role.skill) {
            switch role {
            case .warrior: sound.effect("HSPatrolGuard")
            case .archer: sound.effect("HSPatrolArrow")
            case .mage: sound.effect("HSPatrolCrystal")
            case .cleric: sound.effect("HSPatrolBloom")
            }
        }
        if !kinds.isDisjoint(with: ["salvage", "fieldMagnet"]) { sound.effect("HSFieldCoin") }
        if kinds.contains("fieldChest") { sound.effect("HSReward") }
        if kinds.contains("sunBeam") { sound.effect("HSSunrise") }
        let now = ProcessInfo.processInfo.systemUptime
        let bossDown = events.contains { $0.fallenBoss == true }
        if bossDown { sound.effect("HSCollapse") }
        if kinds.contains("sun") || bossDown { pulse(.heavy,strong:true) }
        else if kinds.contains("hurt") { pulse(.rigid) }
        else if !kinds.isDisjoint(with:["sunset","lionClash","awakening","echo"]) { pulse(.medium) }
        else if kinds.contains("draw") { pulse(.light) }
        if kinds.contains("awakening") { sound.effect("HSAscend") }
        if now >= nextLayer && !bossDown && !kinds.contains("sun") {
            let variant = String((events.first?.id ?? 0)%3)
            var layer:String?
            if !kinds.isDisjoint(with:["hurt","break","quakeBed","bossImpact","sunset"]) { layer = "HSFracture" }
            else if !kinds.isDisjoint(with:["crosswind","worldRoll","crescent","lionFlank","ripple"]) { layer = "HSCinder" }
            else if !kinds.isDisjoint(with:["draw","guardblade","breakout","prismReturn","echo"]) { layer = "HSEdge" }
            if let layer {
                sound.effect(layer+variant)
                nextLayer = now+0.21
            }
        }
        if kinds.contains("break") { sound.effect("HSArmor") }
        else if kinds.contains("kill") { sound.effect("HSCrit") }
        else if kinds.contains("hit") { sound.effect("HSHit") }
        // 같은 비도에 묶인 적들은 한 프레임에 들어온다. 지속 피해는 별도 소리를 내지 않는다.
        let burningKnot = events.contains { $0.kind == "thread" && $0.flame == true }
        if burningKnot { sound.effect("HSFlameKnot") }
        if events.contains(where: { $0.kind == "crosswind" && $0.flame == true }) { sound.effect("HSFlameStream") }
        if kinds.contains("sunset") { sound.effect("HSMeteorImpact") }
        if kinds.contains("lionRoar") { sound.effect("HSVocalRoar") }
        else if !kinds.isDisjoint(with: ["lionCharge","lionFlank"]) { sound.effect("HSFlameLion") }
        if events.contains(where: { $0.kind == "echo" && $0.flame == true }) { sound.effect("HSSolarCut") }
        else if !kinds.isDisjoint(with: ["draw","echo","duel","smash","crescent","scabbard","breakout"]) { sound.effect("HSSlash") }
        else if !kinds.isDisjoint(with: ["orbit","twin","ripple","worldRoll"]) { sound.effect("HSOrbit") }
        else if !kinds.isDisjoint(with: ["knife","pursuit","splitKnife"]) || (kinds.contains("thread") && !burningKnot) { sound.effect("HSKnife") }
        else if kinds.contains("shutter") { sound.effect("HSStake") }
    }
    func ignite() {
        guard active, archive.battle?.paused == false, battle?.cards.isEmpty == true, battle?.sunReady == true else { aiming = nil; return }
        let events = archive.battle?.castSun(at: aiming) ?? []
        aiming = nil; play(events); _ = commit(archive)
    }
    @discardableResult func pause() -> Bool {
        steering = .zero; aiming = nil; sound.quiet()
        guard archive.battle != nil else { return true }
        archive.battle?.setPaused(true); return commit(archive)
    }
    func resume() {
        guard active, !audioInterrupted, error == nil, archive.battle != nil else { return }
        if let run = archive.battle, run.outcome != "playing" { settle(won: run.outcome == "won"); return }
        archive.battle?.setPaused(false)
        if commit(archive) { updateScore() }
    }
    func sceneActive(_ value: Bool) {
        active = value
        if value { updateScore() }
        else if battle?.paused == false { pause() }
        else { sound.quiet() }
    }
    func withdraw() {
        guard let run = battle else { return }
        settle(won: run.outcome == "won")
    }
    private func settle(won: Bool) {
        var copy = archive
        guard copy.settleBattle(won: won) else { return }
        if commit(copy) {
            steering = .zero; aiming = nil; screen = .report
            if won { sound.effect("HSReward") }
        }
    }
    func retryFromReport(showBriefing: Bool = false) {
        var copy = archive
        guard screen == .report, copy.prepareRetry() else { return }
        if showBriefing {
            if commit(copy) { screen = .briefing; playLine() }
            return
        }
        startBattle(copy)
    }
    func readAfterword() {
        guard archive.receipt?.won == true else { return }
        var copy = archive; copy.showingAfterword = true; copy.line = 0
        if commit(copy) { screen = .afterword; playLine() }
    }
    func finishReport() {
        var copy = archive; copy.receipt = nil; copy.line = 0; copy.showingAfterword = false
        if commit(copy) { screen = .camp }
    }
}
