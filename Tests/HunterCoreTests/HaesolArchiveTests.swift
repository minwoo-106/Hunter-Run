import Foundation
import XCTest
@testable import HunterCore

final class HaesolArchiveTests: XCTestCase {
    func testRewrittenDialogueRestartsOnlyTheOpenSceneOnce() throws {
        var repo = HaesolRepository(directory: directory())
        var old = HaesolArchive()
        old.dialogueEdition = 2
        old.briefingStage = 2
        old.line = 2
        try repo.store(old)
        var current = try repo.load()
        XCTAssertEqual(current.briefingStage, 2)
        XCTAssertEqual(current.line, 0)
        current.line = 3
        try repo.store(current)
        XCTAssertEqual(try repo.load().line, 3)

        old.briefingStage = nil
        old.showingAfterword = true
        for id in [2, 36] {
            old.receipt = HaesolReceipt(stageID: id, difficulty: 0, won: true, first: true,
                                        xp: 180, coins: 50, kills: 77, seconds: 600, previousLevel: 3)
            old.line = 7
            try repo.store(old)
            let restored = try repo.load()
            XCTAssertEqual(restored.line, id == 36 ? 7 : 0)
            XCTAssertEqual(restored.receipt?.stageID, id)
            XCTAssertEqual(restored.receipt?.coins, 50)
            XCTAssertTrue(restored.showingAfterword)
        }
    }

    private func directory() -> URL {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: location) }
        return location
    }

    func testInterruptedLatestWriteFallsBackToPreviousRunWithoutOverwritingIt() throws {
        let location = directory()
        var repo = HaesolRepository(directory: location)
        var state = try repo.load()
        state.runID = UUID()
        state.battle = HaesolBattle(stageID: 1, difficulty: 0, availableSkills: ["draw"], startingSkill: "draw", training: 0, seed: 3)
        _ = state.battle?.advance(seconds: 0.1, moveX: 1, moveY: 0)
        try repo.store(state)
        state.battle?.setPaused(true)
        try repo.store(state)
        try Data("{".utf8).write(to: location.appendingPathComponent("record-0.json"))
        var reopened = HaesolRepository(directory: location)
        let restored = try reopened.load()
        XCTAssertEqual(restored.runID, state.runID)
        XCTAssertEqual(restored.battle?.elapsed, state.battle?.elapsed)
        XCTAssertEqual(restored.battle?.paused, false)
        XCTAssertEqual(reopened.revision, 1)
    }

    func testSettledReceiptAndProfileRecoverTogether() throws {
        let location = directory()
        let id = UUID(), stage = HaesolCampaign.stages[0]
        var state = HaesolArchive()
        let reward = try XCTUnwrap(state.profile.settle(runID: id, stage: stage, difficulty: 0, victory: true, elapsed: 600))
        state.receipt = HaesolReceipt(stageID: 1, difficulty: 0, won: true, first: true, xp: reward.experience, coins: reward.coins, kills: 42, seconds: 600, previousLevel: 1)
        state.line = 1; state.showingAfterword = true
        state.discoveredAwakenings = ["echo"]
        var repo = HaesolRepository(directory: location); try repo.store(state)
        var reopen = HaesolRepository(directory: location)
        var output = try reopen.load()
        XCTAssertEqual(output.receipt?.coins, output.profile.coins)
        XCTAssertEqual(output.line, 1)
        XCTAssertTrue(output.showingAfterword)
        XCTAssertEqual(output.discoveredAwakenings, ["echo"])
        XCTAssertNil(output.profile.settle(runID: id, stage: stage, difficulty: 0, victory: true, elapsed: 600))
    }

    func testRemovedAwakeningsShareTheirSuccessorsNotebookEntryAfterReload() throws {
        var state = HaesolArchive()
        state.discoveredAwakenings = ["duel", "echo", "twin", "thread"]
        var repo = HaesolRepository(directory: directory())
        try repo.store(state)
        let restored = try repo.load()
        XCTAssertEqual(restored.discoveredAwakenings, ["echo", "ripple", "thread"])
        try repo.store(restored)
        XCTAssertEqual(try repo.load().discoveredAwakenings, restored.discoveredAwakenings)
    }

    func testInvalidSaveCannotReplaceUsableRecordAndCorruptPairNeverResets() throws {
        let location = directory()
        var repo = HaesolRepository(directory: location)
        var state = HaesolArchive(); state.briefingStage = 1
        try repo.store(state)
        state.briefingStage = 100
        XCTAssertThrowsError(try repo.store(state))
        XCTAssertEqual(try repo.load().briefingStage, 1)
        for i in 0...1 { try Data("invalid".utf8).write(to: location.appendingPathComponent("record-\(i).json")) }
        XCTAssertThrowsError(try repo.load())
    }
}
