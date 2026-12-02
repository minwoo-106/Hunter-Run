import Foundation

struct HaesolReceipt: Codable {
    let stageID: Int
    let difficulty: Int
    let won: Bool
    let first: Bool
    let xp: Int
    let coins: Int
    let kills: Int
    let seconds: Double
    let previousLevel: Int
    var recoveredCoins: Int?
    var defeated: Bool?
    var fieldCoins: Int { recoveredCoins ?? 0 }
}

struct HaesolArchive: Codable {
    var profile = HaesolProfile()
    var battle: HaesolBattle?
    var runID: UUID?
    var receipt: HaesolReceipt?
    var briefingStage: Int?
    var difficulty = 0
    var line = 0
    var showingAfterword = false
    var dialogueEdition: Int? = 2
    // 완료·이전 저장은 nil이어서 나중에 페이지를 늘려도 프롤로그가 다시 열리지 않는다.
    var prologuePage: Int? = 0
    var loadout: [String] = ["draw","orbit","knife"]
    var startingSkill = "draw"
    var discoveredAwakenings: Set<String>?

    var pendingProloguePage: Int? {
        guard battle == nil, receipt == nil, briefingStage == nil,
              let page = prologuePage, HaesolPrologue.pages.indices.contains(page) else { return nil }
        return page
    }

    mutating func advancePrologue() -> Bool {
        guard let page = pendingProloguePage else { return false }
        prologuePage = page + 1 < HaesolPrologue.pages.count ? page + 1 : nil
        return true
    }

    mutating func beginBattle(using generator: inout some RandomNumberGenerator) -> Bool {
        guard battle == nil, receipt == nil, let id = briefingStage,
              HaesolCampaign.stages.indices.contains(id - 1),
              profile.canEnter(HaesolCampaign.stages[id - 1], difficulty: difficulty) else { return false }
        let eligible = profile.skills
        guard let first = eligible.randomElement(using: &generator) else { return false }
        battle = HaesolBattle(stageID: id, difficulty: difficulty, availableSkills: eligible,
                              startingSkill: first, training: profile.powerRank,
                              seed: UInt64.random(in: 1...UInt64.max, using: &generator),
                              speedTraining: profile.speedRank, hasSun: profile.hasSunrise,
                              hasFlame: profile.cleared.contains(6))
        runID = UUID()
        briefingStage = nil
        line = 0
        return true
    }

    mutating func settleBattle(won: Bool) -> Bool {
        guard let run = battle, let id = runID,
              HaesolCampaign.stages.indices.contains(run.stageID - 1) else { return false }
        let stage = HaesolCampaign.stages[run.stageID - 1]
        let previousLevel = profile.level
        guard let reward = profile.settle(runID: id, stage: stage, difficulty: run.difficulty,
                                         victory: won, elapsed: run.elapsed, fieldCoins: run.salvageCollected) else { return false }
        receipt = HaesolReceipt(stageID: stage.id, difficulty: run.difficulty, won: won, first: reward.firstClear,
                                xp: reward.experience, coins: reward.coins, kills: run.kills, seconds: run.elapsed,
                                previousLevel: previousLevel, recoveredCoins: run.salvageCollected, defeated: run.outcome == "lost")
        battle = nil
        runID = nil
        line = 0
        showingAfterword = false
        return true
    }

    mutating func prepareRetry() -> Bool {
        guard battle == nil, let result = receipt, (1...36).contains(result.stageID),
              profile.canEnter(HaesolCampaign.stages[result.stageID - 1], difficulty: result.difficulty) else { return false }
        briefingStage = result.stageID
        difficulty = result.difficulty
        receipt = nil
        line = 0
        showingAfterword = false
        return true
    }

    fileprivate var valid: Bool {
        let ids = [battle?.stageID, receipt?.stageID, briefingStage].compactMap { $0 }
        return ids.count <= 1 && ids.allSatisfy { (1...36).contains($0) }
            && (battle == nil) == (runID == nil)
            && (0...2).contains(difficulty) && line >= 0
    }
}

/// 두 파일에 번갈아 기록해 쓰기 도중 앱이 종료되어도 직전 출격을 복구한다.
struct HaesolRepository {
    private struct Slot: Codable {
        let schema: Int
        let revision: Int
        let state: HaesolArchive
    }
    let directory: URL
    private(set) var revision = 0
    init(directory: URL) { self.directory = directory }
    private func url(_ index: Int) -> URL { directory.appendingPathComponent("record-\(index).json") }

    mutating func load() throws -> HaesolArchive {
        var latest: Slot?
        var found = false
        for index in 0...1 where FileManager.default.fileExists(atPath: url(index).path) {
            found = true
            guard let data = try? Data(contentsOf: url(index)),
                  let slot = try? JSONDecoder().decode(Slot.self, from: data),
                  slot.schema == 1, slot.revision > (latest?.revision ?? 0),
                  slot.state.valid else { continue }
            latest = slot
        }
        if let latest {
            revision = latest.revision
            var state = latest.state
            if let discoveries = state.discoveredAwakenings {
                state.discoveredAwakenings = Set(discoveries.map(HaesolBattle.currentAwakeningID))
            }
            state.battle?.restoreFlame(unlocked: state.profile.cleared.contains(6))
            if state.dialogueEdition == nil {
                // 이전 결말 6쪽을 전부 읽은 상태는 엔딩 카드였다. 추가 대사가 재개 위치를 되감지 않게 한다.
                if state.receipt?.stageID == 36, state.showingAfterword,
                   let final = HaesolCampaign.stages.last {
                    let previousPages = [0, 1, 5, 6, 7, final.outro.count - 1]
                    state.line = previousPages.indices.contains(state.line) ? previousPages[state.line] : final.outro.count
                }
                state.dialogueEdition = 2
            }
            return state
        }
        if found { throw CocoaError(.fileReadCorruptFile) }
        return HaesolArchive()
    }

    mutating func store(_ state: HaesolArchive) throws {
        guard state.valid else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let next = revision + 1
        let data = try JSONEncoder().encode(Slot(schema: 1, revision: next, state: state))
        try data.write(to: url(next % 2), options: .atomic)
        revision = next
    }
}
