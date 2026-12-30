import XCTest
@testable import AIMCore

final class UsageActionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func window(
        _ kind: WindowKind = .weekly,
        label: String? = nil,
        used: Double?,
        resetIn hours: Double?,
        balance: String? = nil,
        validUntil: Date? = nil
    ) -> WindowMetrics {
        let engine = SurplusEngine()
        let resetsAt = hours.map { now.addingTimeInterval($0 * 3600) }
        var raw = QuotaWindow(kind: kind, usedPercent: used, resetsAt: resetsAt)
        raw.label = label ?? kind.defaultLabel
        raw.validUntil = validUntil
        var metrics = engine.metrics(for: raw, now: now)
        if let balance { metrics.balanceText = balance; metrics.hasSignal = true }
        return metrics
    }

    private func account(
        _ id: String,
        provider: ProviderKind = .antigravityGemini,
        windows: [WindowMetrics],
        source: String = AIMSource.agy,
        capturedAt: Date? = nil
    ) -> AccountReport {
        let gated = SurplusEngine().applyParentGating(windows)
        return AccountReport(
            accountID: id, provider: provider, displayName: id, subtitle: "", sectionTitle: "",
            hasSignal: true, isStale: false, capturedAt: capturedAt ?? now, source: source, sourceLabel: source,
            planLabel: nil, accountEmail: nil, note: nil, sharesPoolID: nil, windows: gated,
            headline: gated.first(where: { $0.kind == .weekly }) ?? gated.first,
            worstHealth: gated.map(\.health).max() ?? .silent, rolling: nil, history: [],
            isUnderUsed: gated.contains(where: \.isUnderUsed), surplusPercent: nil,
            launchCLI: provider == .claudeProfile ? "claude" : "agy", launchURL: nil
        )
    }

    private func pool(_ id: String, remaining: Double, expiresIn days: Double, estimated: Bool = false) -> APICreditPoolReport {
        var report = APICreditPoolReport(
            orgID: id, billingKind: .promotional, providerFamily: "anthropic",
            displayName: id, organizationName: id, isLive: true, sourceLabel: "test"
        )
        report.promotionalCredit = PromotionalCreditInfo(
            name: "API credit", grantedUSD: 200, remainingUSD: remaining, spentUSD: 200 - remaining,
            expiresAt: now.addingTimeInterval(days * 86_400), isEstimated: estimated
        )
        return report
    }

    // MARK: Risk

    func testRiskSeparatesImminentLossFromExhaustion() {
        XCTAssertEqual(window(used: 81, resetIn: 4).lossRisk(now: now), .imminent)
        XCTAssertEqual(window(used: 100, resetIn: 4).lossRisk(now: now), .exhausted)
        XCTAssertEqual(window(used: 97, resetIn: 4).lossRisk(now: now), .onPace, "3 % left is not worth an alert")
        XCTAssertEqual(window(used: nil, resetIn: 4).lossRisk(now: now), .unknown)
    }

    func testUnderUseLateInCycleIsLikelyLossButEarlyIsAvailable() {
        // 7-day window: 120 h left means about 29 % elapsed, 24 h left means about 86 % elapsed.
        XCTAssertEqual(window(used: 5, resetIn: 120).lossRisk(now: now), .available)
        XCTAssertEqual(window(used: 30, resetIn: 60).lossRisk(now: now), .likely)
        XCTAssertEqual(window(used: 60, resetIn: 60).lossRisk(now: now), .onPace)
    }

    func testBlockedScopedQuotaIsGrey() {
        let acc = account("claude", provider: .claudeProfile, windows: [
            window(used: 100, resetIn: 30),
            window(.scopedWeekly, used: 47, resetIn: 30)
        ], source: AIMSource.codexbarWeb)
        XCTAssertEqual(acc.windows.first { $0.kind == .scopedWeekly }?.lossRisk(now: now), .blocked)
        XCTAssertEqual(acc.lossRisk(now: now), .exhausted)
    }

    func testExpectedRemainingMarksRegularConsumption() throws {
        // 42 h before the end of a 168 h cycle: 75 % of the time has elapsed.
        let w = window(used: 50, resetIn: 42)
        XCTAssertEqual(try XCTUnwrap(w.expectedRemainingPercent), 25, accuracy: 0.01)
    }

    // MARK: Actions

    func testExpiringDuetComesBeforeLargeReserveWithDistantReset() {
        let reserve = account("compte-b", windows: [window(used: 15, resetIn: 120)])
        let claude = account("compte-a", provider: .claudeProfile, windows: [
            window(used: 70, resetIn: 120),
            window(.trial, label: "Claude Duet", used: 46, resetIn: 5, balance: "270,12 / 500 $")
        ], source: AIMSource.codexbarWeb)

        let actions = UsageActionEngine.actions(
            accounts: [reserve, claude], pools: [], opportunities: [], expiryWarningDays: 5, now: now
        )
        XCTAssertEqual(actions.first?.id, "duet:compte-a")
        XCTAssertEqual(actions.first?.risk, .imminent)
        XCTAssertEqual(actions.first?.amount, "270,12 $")
        XCTAssertEqual(actions.first?.target, .openDuet(accountID: "compte-a"))
        let reserveAction = actions.first { $0.id.hasPrefix("quota:compte-b") }
        XCTAssertEqual(reserveAction?.risk, .available)
    }

    func testFableExhaustionKeepsWeeklyActionableOutsideFable() throws {
        let claude = account("claude", provider: .claudeProfile, windows: [
            window(used: 93, resetIn: 6),
            window(.scopedWeekly, used: 100, resetIn: 6)
        ], source: AIMSource.codexbarWeb)
        let actions = UsageActionEngine.actions(accounts: [claude], pools: [], opportunities: [], expiryWarningDays: 5, now: now)
        let action = try XCTUnwrap(actions.first)
        XCTAssertEqual(action.risk, .imminent)
        XCTAssertEqual(action.amount, "7 %")
        XCTAssertEqual(action.notes, ["hors Fable"])
        XCTAssertEqual(action.target, .launch(accountID: "claude"))
    }

    func testUnknownAndExhaustedAccountsProduceNoAction() {
        let unknown = account("claude", provider: .claudeProfile, windows: [
            window(.scopedWeekly, used: 20, resetIn: 6)
        ], source: AIMSource.codexbarWeb)
        let empty = account("vide", windows: [window(used: 100, resetIn: 6)])
        let actions = UsageActionEngine.actions(accounts: [unknown, empty], pools: [], opportunities: [], expiryWarningDays: 5, now: now)
        XCTAssertTrue(actions.isEmpty)
    }

    func testExpiringPromotionalPoolIsListedAndDistantOneIsNot() {
        let actions = UsageActionEngine.actions(
            accounts: [],
            pools: [
                pool("soon", remaining: 120, expiresIn: 3, estimated: true),
                pool("week", remaining: 200, expiresIn: 6.5),
                pool("later", remaining: 200, expiresIn: 40)
            ],
            opportunities: [], expiryWarningDays: 5, now: now
        )
        XCTAssertEqual(actions.map(\.id), ["pool:soon", "pool:week"])
        XCTAssertEqual(actions.first?.risk, .likely)
        XCTAssertEqual(actions.first?.family, .anthropic)
        XCTAssertTrue(actions.first?.deadlineIsEstimated == true)
    }

    func testUrgentRowsAreOrderedByDeadline() {
        let a = account("a", windows: [window(used: 50, resetIn: 20)])
        let b = account("b", windows: [window(used: 50, resetIn: 3)])
        let actions = UsageActionEngine.actions(accounts: [a, b], pools: [], opportunities: [], expiryWarningDays: 5, now: now)
        XCTAssertEqual(actions.map(\.title), ["b", "a"])
    }

    func testCollapsedQueueKeepsEveryUrgencyInDeadlineOrder() {
        let available = account("later", windows: [window(used: 15, resetIn: 120)])
        let pools = (1...7).reversed().map { pool("org-\($0)", remaining: 120, expiresIn: Double($0)) }
        let actions = UsageActionEngine.actions(
            accounts: [available], pools: pools, opportunities: [], expiryWarningDays: 7, now: now
        )
        let (visible, suggestions) = actions.recommendationGroups
        XCTAssertEqual(visible.map(\.id), (1...7).map { "pool:org-\($0)" })
        XCTAssertEqual((visible + suggestions).map(\.id), actions.map(\.id))
        XCTAssertEqual(actions.count, 8)
        XCTAssertTrue(suggestions.recommendationGroups.urgent.isEmpty)
        XCTAssertTrue([UsageAction]().recommendationGroups.urgent.isEmpty)
    }

    func testNineSuggestionsRemainAvailableWithOrWithoutAnUrgency() {
        let accounts = (1...9).map { account("demo-\($0)", windows: [window(used: 15, resetIn: 120)]) }
        let credit = pool("soon", remaining: 100, expiresIn: 2)
        for pools in [[], [credit]] {
            let actions = UsageActionEngine.actions(
                accounts: accounts, pools: pools, opportunities: [], expiryWarningDays: 5, now: now
            )
            let (urgent, suggestions) = actions.recommendationGroups
            XCTAssertEqual(urgent.count, pools.count)
            XCTAssertEqual(suggestions.map(\.title), accounts.map(\.displayName))
            XCTAssertEqual((urgent + suggestions).map(\.id), actions.map(\.id))
        }
    }

    func testSharedWeeklyResetRequiresBothWindowsAndSameMinute() throws {
        let parent = window(used: 30, resetIn: 48)
        let child = window(.scopedWeekly, used: 10, resetIn: 48)
        let trial = window(.trial, used: 25, resetIn: 12)
        var near = child
        near.resetsAt = try XCTUnwrap(child.resetsAt).addingTimeInterval(5)
        XCTAssertEqual([parent, near, trial].sharedWeeklyReset, parent.resetsAt)
        XCTAssertNil([parent, trial].sharedWeeklyReset)
        XCTAssertNil([child].sharedWeeklyReset)
        XCTAssertNil([parent, window(.scopedWeekly, used: 10, resetIn: 47)].sharedWeeklyReset)
        XCTAssertNil([parent, window(.scopedWeekly, used: 10, resetIn: nil)].sharedWeeklyReset)
        XCTAssertNil([window(used: 30, resetIn: -1), window(.scopedWeekly, used: 10, resetIn: -1)].sharedWeeklyReset)
    }

    func testPaceDifferenceUsesSignedPointsOnlyForUsableGauges() {
        XCTAssertEqual(window(used: 40, resetIn: 84).paceDifference, 10)
        XCTAssertEqual(window(used: 62, resetIn: 84).paceDifference, -12)
        XCTAssertNil(window(used: 100, resetIn: 84).paceDifference)
        XCTAssertNil(window(used: nil, resetIn: 84).paceDifference)
        XCTAssertNil(window(used: 60, resetIn: -1).paceDifference)
        let gated = account("blocked", windows: [
            window(used: 100, resetIn: 84), window(.scopedWeekly, used: 10, resetIn: 84)
        ])
        XCTAssertNil(gated.windows.last?.paceDifference)
    }

    func testCompactResetUsesLocalCalendarAndCountdown() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18)))
        XCTAssertEqual(AIMFormat.compactReset(date.addingTimeInterval(93 * 3600), now: date, calendar: calendar),
                       "Dim. 15 h · dans 3 j 21 h")
        XCTAssertEqual(AIMFormat.compactReset(date.addingTimeInterval(9 * 3600 + 300), now: date, calendar: calendar),
                       "Demain 3 h 05 · dans 9 h 05")
        XCTAssertEqual(AIMFormat.compactReset(date, now: date, calendar: calendar), "Réinitialisation imminente")
    }

    func testCreditLimitIsNotABalanceAndZeroIsAReading() {
        var config = ManualBudgetConfig(monthlyLimit: 200, mode: .balance)
        XCTAssertNil(config.reportedCredit(defaultLimit: 100))
        XCTAssertEqual(AIMFormat.reportedUSD(nil), "Non relevé")
        config.manualBalance = 0
        XCTAssertEqual(AIMFormat.reportedUSD(config.reportedCredit(defaultLimit: 100)?.remaining), "0 $")
        config.mode = .spend
        XCTAssertNil(config.reportedCredit(defaultLimit: 100))
        config.manualSpend = 0
        XCTAssertEqual(config.reportedCredit(defaultLimit: 100)?.remaining, 200)
        config.manualSpend = 13.92
        XCTAssertEqual(AIMFormat.reportedUSD(config.reportedCredit(defaultLimit: 100)?.remaining), "186,08 $")
    }

    func testCompactForecastKeepsFullExplanation() {
        var stats = RollingStats(configuredDays: 7, observedDays: 5.9, sampleCount: 20, totalConsumedPercent: 120,
                                 averageDailyPercent: 20, paceRatio: nil, summary: "", estimatedHoursToExhaustion: 50)
        XCTAssertEqual(stats.exhaustionDuration, "~2,1 j")
        XCTAssertEqual(stats.exhaustionLabel, "~2,1 j à ce rythme")
        stats.estimatedHoursToExhaustion = nil
        XCTAssertNil(stats.exhaustionDuration)
        XCTAssertNil(stats.exhaustionLabel)
    }

    // MARK: Ledger

    func testLedgerCountsUnusedQuotaAndFlagsCyclesWithoutClosingReading() {
        var acc = account("a", windows: [window(used: 10, resetIn: 100)])
        let day: TimeInterval = 86_400
        let fullEnd = now.addingTimeInterval(-20 * day)
        let leftoverEnd = now.addingTimeInterval(-13 * day)
        let blindEnd = now.addingTimeInterval(-6 * day)
        func sample(_ used: Double, before end: Date, hours: Double, drift: TimeInterval = 0) -> UsageSample {
            UsageSample(accountID: "a", windowKind: .weekly, label: "Hebdo",
                        capturedAt: end.addingTimeInterval(-hours * 3600), usedPercent: used,
                        resetsAt: end.addingTimeInterval(drift))
        }
        acc.history = [
            sample(60, before: fullEnd, hours: 30), sample(100, before: fullEnd, hours: 2, drift: 40),
            sample(40, before: leftoverEnd, hours: 50), sample(72, before: leftoverEnd, hours: 1),
            sample(20, before: blindEnd, hours: 48),
            UsageSample(accountID: "a", windowKind: .scopedWeekly, label: "Fable",
                        capturedAt: leftoverEnd.addingTimeInterval(-3600), usedPercent: 10, resetsAt: leftoverEnd)
        ]

        let cycles = WasteLedger.cycles(for: acc, now: now, since: now.addingTimeInterval(-30 * day))
        XCTAssertEqual(cycles.count, 3)
        XCTAssertEqual(cycles.map(\.unusedPercent), [0, 28, nil])

        let summary = WasteLedger.summary(accounts: [acc], now: now)
        XCTAssertEqual(summary.first?.documentedCycles.count, 2)
        XCTAssertEqual(try XCTUnwrap(summary.first?.averageUnusedPercent), 14, accuracy: 0.01)
    }

    // MARK: Format

    func testDeadlineUsesLocalWallClock() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Manila")!
        let base = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 20))! // Wednesday
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        XCTAssertEqual(AIMFormat.deadline(at(23, 22), now: base, calendar: cal), "aujourd'hui à 22 h")
        XCTAssertEqual(AIMFormat.deadline(at(24, 6), now: base, calendar: cal), "demain à 6 h")
        XCTAssertEqual(AIMFormat.deadline(at(25, 16, 30), now: base, calendar: cal), "vendredi à 16 h 30")
        XCTAssertEqual(AIMFormat.deadline(at(31, 9), now: base, calendar: cal), "le 31 déc. à 9 h")
        XCTAssertEqual(AIMFormat.shortDeadline(at(23, 22), now: base, calendar: cal), "22 h")
        XCTAssertEqual(AIMFormat.shortDeadline(at(25, 16, 30), now: base, calendar: cal), "vendredi 16 h 30")
    }
}
