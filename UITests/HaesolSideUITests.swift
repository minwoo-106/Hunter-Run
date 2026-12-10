import XCTest

final class HaesolSideUITests: XCTestCase {
    @MainActor private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor private func openSideStory(_ app: XCUIApplication) {
        let activity = app.buttons["nav.2"]
        XCTAssertTrue(activity.waitForExistence(timeout: 12))
        activity.tap()
        let choice = app.segmentedControls["activity.destination"].buttons["외전"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        let enter = app.buttons["activity.haesol.enter"]
        XCTAssertTrue(enter.waitForExistence(timeout: 5))
        enter.tap()
    }

    @MainActor private func launchCamp(_ extra: [String] = [], readPrologue: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-skip-title", "--ui-testing-skip-welcome",
            "--ui-testing-silent-audio", "--ui-testing-save", UUID().uuidString] + extra
        app.launch()
        openSideStory(app)
        if readPrologue && !extra.contains("--ui-testing-haesol-report-36") {
            finishPrologue(app)
        }
        return app
    }

    @MainActor private func finishPrologue(_ app: XCUIApplication) {
        let next = app.buttons["haesol.prologue.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        for _ in 0..<10 where next.exists { next.tap() }
        XCTAssertTrue(app.buttons["haesol.brief"].waitForExistence(timeout: 4))
    }

    @MainActor func testCampusRemembersItsPageAndOnlyOpensAutomaticallyOnce() {
        let app = launchCamp(readPrologue: false)
        let next = app.buttons["haesol.prologue.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        let art = app.images["haesol.prologue.art"]
        let back = app.buttons["haesol.prologue.back"]
        XCTAssertTrue(art.exists)
        XCTAssertTrue(back.isHittable && next.isHittable)
        XCTAssertGreaterThanOrEqual(art.frame.minY + 1, back.frame.maxY)
        XCTAssertTrue(art.frame.intersects(app.staticTexts["haesol.prologue.line"].frame))
        XCTAssertGreaterThanOrEqual(art.frame.maxX, next.frame.maxX - 1)
        capture("프롤로그")
        next.tap()
        let line = app.staticTexts["haesol.prologue.line"].label
        app.terminate()
        app.launch()
        openSideStory(app)
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["haesol.prologue.line"].label, line)
        finishPrologue(app)
        app.buttons["haesol.home"].tap()
        let codex = app.buttons["nav.4"]
        XCTAssertTrue(codex.waitForExistence(timeout: 8))
        codex.tap()
        openSideStory(app)
        XCTAssertTrue(app.buttons["haesol.brief"].waitForExistence(timeout: 8))
        XCTAssertFalse(next.exists)
        app.buttons["haesol.home"].tap()
        XCTAssertTrue(app.buttons["activity.haesol.enter"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["nav.2"].isSelected)
        openSideStory(app)
        XCTAssertTrue(app.buttons["haesol.brief"].waitForExistence(timeout: 8))
        app.buttons["haesol.tab.수첩"].tap()
        app.buttons["haesol.journal.prologue"].tap()
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["haesol.prologue.line"].label.contains("난 강해솔, 스물둘"))
    }

    @MainActor private func deploy(_ app: XCUIApplication) {
        let next = app.buttons["haesol.next"]
        for _ in 0..<48 {
            if app.buttons["haesol.pause"].exists { break }
            guard next.waitForExistence(timeout: 2) else { break }
            XCTAssertTrue(next.isHittable)
            next.tap()
        }
        XCTAssertTrue(app.buttons["haesol.pause"].waitForExistence(timeout: 5))
    }

    @MainActor private func withdraw(_ app: XCUIApplication) {
        app.buttons["haesol.pause"].tap()
        app.buttons["haesol.retreat"].tap()
        let confirm = app.buttons["현재 성과로 귀환"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.buttons["haesol.retry"].waitForExistence(timeout: 5))
    }

    @MainActor func testFirstBriefingShowsSpeakerThenPersistsOnReturnAndRelaunch() {
        let app = launchCamp()
        let brief = app.buttons["haesol.brief"]
        XCTAssertTrue(brief.waitForExistence(timeout: 8))
        brief.tap()
        let speaker = app.staticTexts["haesol.speaker"]
        XCTAssertTrue(speaker.waitForExistence(timeout: 4))
        XCTAssertFalse(speaker.label.isEmpty)
        capture("작전 브리핑")
        app.buttons["haesol.next"].tap()
        let expectedSpeaker = speaker.label
        XCTAssertFalse(expectedSpeaker.isEmpty)
        let line = app.staticTexts["haesol.line"].label
        app.terminate()
        app.launch()
        openSideStory(app)
        XCTAssertTrue(speaker.waitForExistence(timeout: 8))
        XCTAssertEqual(speaker.label, expectedSpeaker)
        XCTAssertEqual(app.staticTexts["haesol.line"].label, line)
        app.buttons["haesol.briefBack"].tap()
        XCTAssertTrue(brief.waitForExistence(timeout: 5))
        app.buttons["haesol.tab.수첩"].tap()
        app.buttons["기술"].tap()
        XCTAssertTrue(app.staticTexts["haesol.journal.skills"].exists)
        capture("수첩")
        app.buttons["동료"].tap()
        XCTAssertFalse(app.buttons["haesol.journal.bond.3"].exists)
        XCTAssertFalse(app.staticTexts["앞치마 주머니"].exists)
        let unlockHint = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "3번 작전을 마치면")).firstMatch
        XCTAssertTrue(unlockHint.waitForExistence(timeout: 3))
        app.buttons["쉬는 날"].tap()
        XCTAssertFalse(app.buttons["haesol.journal.life.2"].exists)
        XCTAssertFalse(app.staticTexts["알람이 일곱 번 울린 토요일"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "2번 작전을 마치면 다음 쉬는 날")).firstMatch.exists)
    }

    @MainActor func testWithdrawCanRetrySameMissionThenOpenTraining() {
        let app = launchCamp()
        let brief = app.buttons["haesol.brief"]
        XCTAssertTrue(brief.waitForExistence(timeout: 8))
        brief.tap()
        deploy(app)
        withdraw(app)
        XCTAssertEqual(app.images["haesol.report.art"].label, "22세 해솔 · 작전 미완료")
        capture("철수 정산")
        XCTAssertLessThanOrEqual(app.images["haesol.report.art"].frame.maxX,
                                 app.buttons["haesol.retry"].frame.minX + 1)
        XCTAssertTrue(app.descendants(matching: .any)["haesol.receipt.coins"].firstMatch.exists)
        app.buttons["haesol.retry"].tap()
        XCTAssertTrue(app.buttons["haesol.pause"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["haesol.speaker"].exists)
        withdraw(app)
        app.buttons["haesol.retry.brief"].tap()
        XCTAssertTrue(app.staticTexts["haesol.speaker"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["haesol.speaker"].label.isEmpty)
        deploy(app)
        withdraw(app)
        app.buttons["haesol.report.training"].tap()
        XCTAssertTrue(app.staticTexts["haesol.training"].waitForExistence(timeout: 4))
        capture("훈련소")
        app.buttons["haesol.tab.작전"].tap()
        XCTAssertTrue(brief.isHittable)
    }

    @MainActor func testFinalReportKeepsEndingReadableAfterRelaunch() {
        let app = launchCamp(["--ui-testing-haesol-report-36"])
        let afterword = app.buttons["haesol.afterword"]
        XCTAssertTrue(afterword.waitForExistence(timeout: 10))
        XCTAssertEqual(app.images["haesol.report.art"].label, "28세 해솔 · 승리")
        let rows = app.descendants(matching: .any)
        XCTAssertEqual(rows["haesol.receipt.field"].firstMatch.value as? String, "+0")
        XCTAssertEqual(rows["haesol.receipt.coins"].firstMatch.value as? String,
                       rows["haesol.receipt.base"].firstMatch.value as? String)
        XCTAssertFalse(app.buttons["haesol.retry"].exists)
        capture("승리 정산")
        afterword.tap()
        let next = app.buttons["haesol.next"]
        let finish = app.buttons["haesol.ending.finish"]
        let illustration = app.images["haesol.ending.illustration"]
        var reachedIllustration = false
        for _ in 0..<48 {
            if finish.exists { break }
            guard next.waitForExistence(timeout: 2) else { break }
            let line = app.staticTexts["haesol.line"]
            if line.label.contains("한꺼번에 빨려 들어갔다") { reachedIllustration = true }
            XCTAssertEqual(illustration.exists, reachedIllustration)
            if reachedIllustration { XCTAssertTrue(illustration.frame.intersects(line.frame)) }
            next.tap()
        }
        XCTAssertTrue(reachedIllustration)
        XCTAssertTrue(finish.waitForExistence(timeout: 4))
        capture("엔딩")
        app.terminate()
        app.launch()
        openSideStory(app)
        XCTAssertTrue(finish.waitForExistence(timeout: 8))
        finish.tap()
        XCTAssertTrue(app.buttons["haesol.brief"].waitForExistence(timeout: 4))
        app.buttons["haesol.tab.수첩"].tap()
        let journal = app.buttons["haesol.journal.outro"]
        XCTAssertTrue(journal.waitForExistence(timeout: 4))
        if !journal.isHittable { app.scrollViews.firstMatch.swipeUp() }
        journal.tap()
        let page = app.staticTexts["haesol.line"]
        XCTAssertTrue(page.waitForExistence(timeout: 4))
        let first = page.label
        app.buttons["haesol.next"].tap()
        XCTAssertNotEqual(page.label, first)
        for _ in 0..<12 {
            if illustration.exists { break }
            app.buttons["haesol.next"].tap()
        }
        XCTAssertTrue(illustration.exists)
        capture("마지막 삽화")
        XCTAssertTrue(page.label.contains("한꺼번에 빨려 들어갔다"))
        app.buttons["haesol.briefBack"].tap()
        XCTAssertTrue(journal.waitForExistence(timeout: 3))
        app.buttons["동료"].tap()
        let firstBond = app.buttons["haesol.journal.bond.3"]
        XCTAssertTrue(firstBond.waitForExistence(timeout: 3))
        firstBond.tap()
        XCTAssertTrue(app.staticTexts["앞치마 주머니"].waitForExistence(timeout: 3))
        XCTAssertTrue(page.label.contains("앞치마 끈"))
        capture("인연 대화")
        app.buttons["haesol.next"].tap()
        XCTAssertEqual(app.staticTexts["haesol.speaker"].label, "도겸 · 전사")
        app.buttons["haesol.briefBack"].tap()
        XCTAssertTrue(firstBond.waitForExistence(timeout: 3))
        app.buttons["쉬는 날"].tap()
        let firstDay = app.buttons["haesol.journal.life.2"]
        XCTAssertTrue(firstDay.waitForExistence(timeout: 3))
        firstDay.tap()
        let dayArt = app.images["haesol.life.illustration"]
        XCTAssertTrue(dayArt.waitForExistence(timeout: 3))
        capture("쉬는 날")
        XCTAssertTrue(page.label.contains("그만 울리라고"))
        XCTAssertTrue(dayArt.frame.intersects(page.frame))
        app.buttons["haesol.next"].tap()
        XCTAssertTrue(page.label.contains("일곱 번째 알람"))
        app.buttons["haesol.briefBack"].tap()
        XCTAssertTrue(firstDay.waitForExistence(timeout: 3))
    }

    @MainActor func testFirstSortieCanPauseExitAndRecoverWithoutStartingAgain() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-skip-title", "--ui-testing-skip-welcome", "--ui-testing-silent-audio",
            "--ui-testing-save", UUID().uuidString]
        app.launch()
        openSideStory(app)
        finishPrologue(app)
        let brief = app.buttons["haesol.brief"]
        XCTAssertTrue(brief.waitForExistence(timeout: 10))
        capture("첫 캠프")
        app.buttons["haesol.profile.open"].tap()
        let closeProfile = app.buttons["haesol.profile.close"]
        XCTAssertTrue(closeProfile.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["최대 체력"].exists)
        capture("출격 전 능력치")
        closeProfile.tap()
        XCTAssertTrue(brief.isHittable)
        brief.tap()
        deploy(app)
        let pause = app.buttons["haesol.pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        let zone = app.descendants(matching: .any)["haesol.joystick"].firstMatch
        let offers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "haesol.card."))
        // 시작 기술이 회전검이면 화면을 읽는 동안 첫 무리가 쓰러져 성장 선택이 먼저 열릴 수 있다.
        var moved = false
        for _ in 0..<8 {
            if offers.firstMatch.exists {
                offers.firstMatch.tap()
                app.buttons["haesol.growth.confirm"].tap()
                continue
            }
            guard zone.waitForExistence(timeout: 1) else { continue }
            let bounds = zone.frame
            XCTAssertGreaterThan(bounds.width, 200)
            XCTAssertGreaterThan(bounds.height, 150)
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: bounds.minX + bounds.width * 0.66, dy: bounds.minY + bounds.height * 0.62))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 42, dy: -18)))
            moved = true
            break
        }
        XCTAssertTrue(moved, "성장 선택을 마치면 넓은 이동 영역으로 돌아와야 합니다.")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "해솔 첫 출격"; shot.lifetime = .keepAlways; add(shot)
        pause.tap()
        XCTAssertTrue(app.buttons["haesol.saveExit"].waitForExistence(timeout: 3))
        for key in ["level", "active", "passive"] {
            XCTAssertTrue(app.staticTexts["haesol.stats." + key].exists)
        }
        let rank = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "haesol.stats.rank.")).firstMatch
        XCTAssertTrue(rank.exists)
        XCTAssertTrue(rank.label.contains("/6"))
        capture("일시정지")
        app.buttons["haesol.saveExit"].tap()
        XCTAssertTrue(app.buttons["activity.haesol.enter"].waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        openSideStory(app)
        let resume = app.buttons["haesol.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8)); resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 4))
    }

    @MainActor func testGrowthCardsAndSoundSettingsFitLandscape() {
        let app = launchCamp(["--ui-testing-haesol-cards"], readPrologue: false)
        let resume = app.buttons["haesol.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        app.buttons["외전 설정"].tap()
        let done = app.buttons["완료"]
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        capture("외전 설정")
        done.tap()
        resume.tap()
        let card = app.buttons["haesol.card.draw"]
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        XCTAssertTrue(card.isHittable)
        let confirm = app.buttons["haesol.growth.confirm"]
        XCTAssertFalse(confirm.isEnabled)
        card.tap()
        XCTAssertTrue(card.isSelected)
        XCTAssertTrue(confirm.isEnabled)
        app.buttons["haesol.pause"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["haesol.stats.level"].exists)
        XCTAssertTrue(app.staticTexts["haesol.stats.rank.draw"].label.contains("1/"))
        resume.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let other = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", "haesol.card.", "haesol.card.draw")).firstMatch
        XCTAssertTrue(other.isHittable)
        other.tap()
        XCTAssertTrue(other.isSelected)
        card.tap()
        XCTAssertTrue(card.isSelected)
        XCTAssertFalse(other.isSelected)
        XCTAssertTrue(confirm.isHittable)
        XCTAssertGreaterThan(confirm.frame.minY, card.frame.midY)
        XCTAssertTrue(app.frame.contains(confirm.frame))
        capture("전투 성장 카드 선택과 확인")
        confirm.tap()
        XCTAssertFalse(card.exists)
        app.buttons["haesol.pause"].tap()
        XCTAssertTrue(app.staticTexts["haesol.stats.rank.draw"].label.contains("2/"))
    }
}
