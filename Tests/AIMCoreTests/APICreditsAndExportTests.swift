import Foundation
import Testing
@testable import AIMCore

@Suite("API Credits, Keys Directory & Agent Export")
struct APICreditsAndExportTests {
    private let fixedNow = ISO8601DateFormatter().date(from: "2026-12-19T01:10:00Z")!

    @Test("CodexBar claudeplatform parses exact promotional & purchased credits and matches org")
    func testClaudePlatformPromotionalAndPurchased() {
        let json = """
        [
          {
            "provider": "claudeplatform",
            "rateWindowLabels": {
              "primary": "API credit",
              "secondary": "Purchased credit"
            },
            "source": "web",
            "usage": {
              "accountOrganization": "Acme Studio",
              "details": [
                {
                  "title": "Billing",
                  "rows": [{ "label": "This month (UTC)", "value": "$0.00" }]
                }
              ],
              "primary": {
                "resetDescription": "$199.99 of $200.00 left · Expires Jan 17, 2027 (UTC)",
                "usedPercent": 0.005
              },
              "secondary": {
                "resetDescription": "$4.68 of $5.00 left · Expires Nov 22, 2027 (UTC)",
                "usedPercent": 6.4
              },
              "providerCost": {
                "balance": 204.69,
                "currencyCode": "USD"
              },
              "updatedAt": "2026-12-19T01:05:26Z"
            }
          }
        ]
        """

        let parsed = CodexBarParser.parseClaudePlatformBilling(
            data: Data(json.utf8),
            profiles: DemoData.sampleProfiles,
            now: fixedNow
        )

        #expect(parsed != nil)
        #expect(parsed?.matchedProfileID == "claude-work")
        #expect(parsed?.organizationName == "Acme Studio")

        let promo = parsed?.billing.promotionalCredit
        #expect(promo != nil)
        #expect(abs((promo?.grantedUSD ?? 0) - 200.0) < 0.01)
        #expect(abs((promo?.remainingUSD ?? 0) - 199.99) < 0.01)
        #expect(abs((promo?.spentUSD ?? 0) - 0.01) < 0.01)
        #expect(promo?.isEstimated == false)
        #expect(promo?.expiresAt != nil)
        if let exp = promo?.expiresAt {
            let comps = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(secondsFromGMT: 0)!, from: exp)
            #expect(comps.year == 2027)
            #expect(comps.month == 1)
            #expect(comps.day == 17)
        }

        let purch = parsed?.billing.purchasedCredit
        #expect(purch != nil)
        #expect(abs((purch?.remainingUSD ?? 0) - 4.68) < 0.01)
        #expect(purch?.expiresAt != nil)
    }

    @Test("CodexBar claudeplatform matches the individual org when promotional credit is spent")
    func testClaudePlatformExhaustedPromoMatchesIndividualOrg() {
        let json = """
        [
          {
            "provider": "claudeplatform",
            "rateWindowLabels": {
              "secondary": "Purchased credit"
            },
            "source": "web",
            "usage": {
              "accountOrganization": "Alex’s Individual Org",
              "details": [
                {
                  "title": "Billing",
                  "rows": [{ "label": "This month (UTC)", "value": "$199.91" }]
                }
              ],
              "primary": null,
              "secondary": {
                "resetDescription": "$3.70 of $5.50 left · Expires Dec 17, 2027 (UTC)",
                "usedPercent": 32.7
              },
              "providerCost": {
                "balance": 3.71,
                "currencyCode": "USD"
              },
              "updatedAt": "2026-12-19T01:00:00Z"
            }
          }
        ]
        """

        let parsed = CodexBarParser.parseClaudePlatformBilling(
            data: Data(json.utf8),
            profiles: DemoData.sampleProfiles,
            now: fixedNow
        )

        #expect(parsed != nil)
        #expect(parsed?.matchedProfileID == "claude")
        #expect(abs((parsed?.billing.promotionalCredit?.spentUSD ?? 0) - 199.91) < 0.01)
        #expect(abs((parsed?.billing.promotionalCredit?.remainingUSD ?? 0) - 0.09) < 0.01)
        #expect(abs((parsed?.billing.purchasedCredit?.remainingUSD ?? 0) - 3.70) < 0.01)
    }

    @Test("CodexBar googledeveloper parses Cloud credits and ISO expiry/grant dates")
    func testGoogleDeveloperCredits() {
        let json = """
        [
          {
            "provider": "googledeveloper",
            "rateWindowLabels": { "primary": "Cloud credits" },
            "source": "web",
            "usage": {
              "accountEmail": "billing@acme.example",
              "details": [
                {
                  "title": "Billing",
                  "rows": [
                    { "label": "Billing account", "value": "014E1B-FF4C56-4BB66A" },
                    { "label": "Granted", "value": "2026-12-09" }
                  ]
                }
              ],
              "primary": {
                "resetDescription": "$4.70 of $10.00 left · Expires 2027-12-09",
                "usedPercent": 52.99
              },
              "providerCost": { "balance": 4.700562, "currencyCode": "USD" },
              "updatedAt": "2026-12-19T01:05:55Z"
            }
          }
        ]
        """

        let billing = CodexBarParser.parseGoogleDeveloper(data: Data(json.utf8), now: fixedNow)
        #expect(billing != nil)
        #expect(billing?.orgID == "google-cloud")
        #expect(billing?.accountEmail == "billing@acme.example")
        #expect(abs((billing?.promotionalCredit?.remainingUSD ?? 0) - 4.70) < 0.01)
        #expect(abs((billing?.promotionalCredit?.grantedUSD ?? 0) - 10.0) < 0.01)
        #expect(abs((billing?.promotionalCredit?.spentUSD ?? 0) - 5.30) < 0.01)
        #expect(billing?.promotionalCredit?.dateGranted != nil)
        #expect(billing?.promotionalCredit?.expiresAt != nil)
    }

    @Test("Anthropic Admin API parsers map workspaces, API keys, and per-workspace costs")
    func testAnthropicAdminParsers() {
        let wsJSON = """
        { "data": [{ "id": "wrkspc_prod", "name": "Production" }] }
        """
        let costJSON = """
        {
          "data": [
            {
              "results": [
                { "amount": "1250", "workspace_id": "wrkspc_prod" },
                { "amount": "350", "workspace_id": null }
              ]
            }
          ],
          "has_more": false
        }
        """
        let keysJSON = """
        {
          "data": [
            {
              "id": "apikey_1",
              "name": "backend",
              "partial_key_hint": "sk-ant-api03-Qm4...a1Bc",
              "status": "active",
              "workspace_id": null,
              "created_at": "2026-10-10T10:00:00Z"
            },
            {
              "id": "apikey_2",
              "name": "batch-jobs",
              "partial_key_hint": "sk-ant-api03-Zt8...f2De",
              "status": "active",
              "workspace_id": "wrkspc_prod",
              "created_at": "2026-10-10T10:00:00Z"
            },
            {
              "id": "apikey_3",
              "name": "old-key",
              "partial_key_hint": "sk-ant-usr-000...ZZZZ",
              "status": "archived",
              "workspace_id": null
            }
          ]
        }
        """

        let workspaces = AnthropicAdminParser.parseWorkspaces(Data(wsJSON.utf8))
        #expect(workspaces["wrkspc_prod"] == "Production")

        let costPage = AnthropicCostParser.parsePage(Data(costJSON.utf8), workspaces: workspaces)
        #expect(abs((costPage?.spendUSD ?? 0) - 16.0) < 0.01)
        #expect(abs((costPage?.byWorkspace["Production"] ?? 0) - 12.50) < 0.01)
        #expect(abs((costPage?.byWorkspace["Default"] ?? 0) - 3.50) < 0.01)

        let keys = AnthropicAdminParser.parseAPIKeys(
            Data(keysJSON.utf8),
            orgID: "claude-work",
            orgName: "Acme Studio",
            accountEmail: "alex@acme.example",
            workspaces: workspaces,
            workspaceCosts: costPage?.byWorkspace ?? [:]
        )
        #expect(keys.count == 2)
        #expect(keys[0].name == "backend")
        #expect(keys[0].scope == "Default")
        #expect(abs((keys[0].costUSD ?? 0) - 3.50) < 0.01)
        #expect(keys[1].name == "batch-jobs")
        #expect(keys[1].scope == "Production")
        #expect(abs((keys[1].costUSD ?? 0) - 12.50) < 0.01)
    }

    @Test("APIKeyRecord defensively redacts raw keys and AgentSnapshotExporter leaks zero secrets")
    func testZeroSecretLeakInAgentExport() {
        let rawFakeKey = "sk-ant-api03-SUPERSECRETKEYVALUE999888777666XYZQ"
        let record = APIKeyRecord(
            orgID: "claude-work",
            name: "backend",
            keyHint: rawFakeKey,
            scope: "Default",
            localEnvFile: "~/.config/aim/env",
            localEnvVar: "ANTHROPIC_API_KEY"
        )
        #expect(!record.keyHint.contains("SUPERSECRET"))
        #expect(record.keyHint.hasPrefix("sk-ant-api03-S"))
        #expect(record.keyHint.hasSuffix("XYZQ"))

        let poolA = APICreditPoolReport(
            orgID: "claude-work",
            providerFamily: "anthropic",
            displayName: "claude-work",
            organizationName: "Acme Studio",
            promotionalCredit: PromotionalCreditInfo(
                name: "API credit (Ultra)",
                grantedUSD: 200,
                remainingUSD: 199.99,
                spentUSD: 0.01,
                expiresAt: fixedNow.addingTimeInterval(25 * 86_400)
            ),
            purchasedCredit: PurchasedCreditInfo(remainingUSD: 4.68),
            keys: [record]
        )
        let poolB = APICreditPoolReport(
            orgID: "claude",
            providerFamily: "anthropic",
            displayName: "claude",
            organizationName: "Alex’s Individual Org",
            promotionalCredit: PromotionalCreditInfo(
                name: "API credit (Ultra)",
                grantedUSD: 200,
                remainingUSD: 0.09,
                spentUSD: 199.91,
                expiresAt: fixedNow.addingTimeInterval(5 * 86_400)
            )
        )
        let state = DashboardState(
            generatedAt: fixedNow,
            usingDemoData: false,
            demoIsFallback: false,
            settings: .default,
            activeAccounts: [],
            silentAccounts: [],
            activeSections: [],
            ranking: [],
            apiPools: [poolB, poolA],
            suggestions: [],
            diagnostics: [],
            startupWarning: nil
        )

        let data = AgentSnapshotExporter.encodeJSON(from: state, now: fixedNow)
        #expect(data != nil)
        let text = String(decoding: data!, as: UTF8.self)
        #expect(!text.contains("SUPERSECRET"))
        #expect(text.contains("Acme Studio"))
        #expect(text.contains("199.99"))

        let payload = AgentSnapshotExporter.buildPayload(from: state, now: fixedNow)
        #expect(payload.recommended_api_credit?.org_id == "claude-work")
        #expect(payload.recommended_api_credit?.keys.first?.name == "backend")
    }

    @Test("SQLiteStore persists and reloads per-org platform billing cache")
    func testSQLitePlatformCacheRoundTrip() throws {
        let tmp = NSTemporaryDirectory() + "aim-cache-test-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: tmp) }

        let store = try SQLiteStore(path: tmp)
        let entry = CachedPlatformBilling(
            orgID: "claude-work",
            organizationName: "Acme Studio",
            accountEmail: "alex@acme.example",
            capturedAt: fixedNow,
            source: AIMSource.codexbarPlatform,
            promotionalCredit: PromotionalCreditInfo(
                name: "API credit (Ultra)",
                grantedUSD: 200,
                remainingUSD: 199.99,
                spentUSD: 0.01,
                expiresAt: fixedNow.addingTimeInterval(29 * 86_400)
            ),
            purchasedCredit: PurchasedCreditInfo(remainingUSD: 4.68),
            totalBalanceUSD: 204.69,
            monthlySpendUSD: 0.0
        )
        try store.savePlatformCache(["claude-work": entry])

        let reopened = try SQLiteStore(path: tmp)
        let loaded = try reopened.loadPlatformCache()
        #expect(loaded["claude-work"]?.organizationName == "Acme Studio")
        #expect(abs((loaded["claude-work"]?.promotionalCredit?.remainingUSD ?? 0) - 199.99) < 0.01)
        #expect(abs((loaded["claude-work"]?.purchasedCredit?.remainingUSD ?? 0) - 4.68) < 0.01)
    }

    @Test("Scoped sub-window (Fable) is blocked when parent Weekly quota is exhausted and capped otherwise")
    func testScopedSubWindowParentGating() {
        let engine = SurplusEngine(minimumElapsedPercent: 20, minimumSurplusPercent: 15)
        let resets = fixedNow.addingTimeInterval(2 * 86_400) // ~71% elapsed of 7 days

        // Case 1: Weekly exhausted (100% used), Fable untouched (0% used) -> Fable MUST be blocked!
        let weeklyFull = engine.metrics(for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 100, resetsAt: resets), now: fixedNow)
        let fableFree = engine.metrics(for: QuotaWindow(kind: .scopedWeekly, label: "Fable", usedPercent: 0, resetsAt: resets), now: fixedNow)
        let gatedExhausted = engine.applyParentGating([weeklyFull, fableFree])

        #expect(gatedExhausted[1].isBlockedByParent == true)
        #expect(gatedExhausted[1].isUnderUsed == false)
        #expect(gatedExhausted[1].surplusPercent == nil)
        #expect(gatedExhausted[1].health == .silent)

        // Ensure blocked Fable is NOT ranked and generates NO passive opportunity
        let exhaustedReport = AccountReport(
            accountID: "claude-client",
            profileID: "claude-client",
            provider: .claudeProfile,
            displayName: "claude-client",
            subtitle: "",
            sectionTitle: "Anthropic",
            hasSignal: true,
            isStale: false,
            capturedAt: fixedNow,
            source: AIMSource.codexbarCLI,
            sourceLabel: "CodexBar CLI",
            planLabel: "Max 20×",
            accountEmail: nil,
            note: nil,
            sharesPoolID: nil,
            windows: gatedExhausted,
            headline: gatedExhausted[0],
            worstHealth: .critical,
            rolling: nil,
            history: [],
            isUnderUsed: false,
            surplusPercent: nil,
            launchCLI: "claude",
            launchURL: nil
        )
        #expect(engine.rank(reports: [exhaustedReport]).isEmpty)
        let opps = OpportunityEngine.detect(reports: [exhaustedReport], validities: [], suggestions: [], expiryWarningDays: 5, now: fixedNow)
        #expect(opps.isEmpty)

        // Case 2: Weekly at 77% used (23% remaining), Fable at 37% used (63% remaining) -> Fable surplus capped at 23%
        let weeklyTight = engine.metrics(for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 77, resetsAt: resets), now: fixedNow)
        let fableOpen = engine.metrics(for: QuotaWindow(kind: .scopedWeekly, label: "Fable", usedPercent: 37, resetsAt: resets), now: fixedNow)
        let gatedTight = engine.applyParentGating([weeklyTight, fableOpen])
        #expect(gatedTight[1].isBlockedByParent == false)
        #expect((gatedTight[1].surplusPercent ?? 99) <= 23.01)
    }

    @Test("Paid prepaid API keys stay separate from promotional totals and recommendations")
    func testPaidPrepaidKeysSeparatedFromPromotional() {
        let paidOpenAI = APICreditPoolReport(
            orgID: "openai-api",
            billingKind: .paidPrepaid,
            providerFamily: "openai",
            displayName: "API OpenAI",
            organizationName: "OpenAI Platform",
            purchasedCredit: PurchasedCreditInfo(remainingUSD: 50.0),
            totalBalanceUSD: 50.0,
            isLive: true,
            sourceLabel: "API OpenAI",
            statusSummary: "Clé active · 80 modèles"
        )
        let promoAnthropic = APICreditPoolReport(
            orgID: "claude",
            billingKind: .promotional,
            providerFamily: "anthropic",
            displayName: "claude",
            organizationName: "Alex's Org",
            promotionalCredit: PromotionalCreditInfo(name: "API credit", grantedUSD: 200, remainingUSD: 120, spentUSD: 80, expiresAt: fixedNow.addingTimeInterval(10 * 86_400))
        )

        let state = DashboardState(
            generatedAt: fixedNow,
            usingDemoData: false,
            demoIsFallback: false,
            settings: .default,
            activeAccounts: [],
            silentAccounts: [],
            activeSections: [],
            ranking: [],
            apiPools: [promoAnthropic, paidOpenAI],
            suggestions: [],
            diagnostics: [],
            startupWarning: nil
        )

        #expect(abs(state.totalPromotionalRemainingUSD - 120.0) < 0.01)
        #expect(abs(state.totalPaidBalanceUSD - 50.0) < 0.01)

        let payload = AgentSnapshotExporter.buildPayload(from: state, now: fixedNow)
        #expect(payload.api_credit_pools.count == 1)
        #expect(payload.paid_api_keys.count == 1)
        #expect(payload.paid_api_keys.first?.org_id == "openai-api")
        #expect(payload.paid_api_keys.first?.billing_kind == "paid_prepaid")
        #expect(payload.recommended_api_credit?.org_id == "claude")
    }

    @Test("OpenAI and Mammouth parsers handle models, costs and manual snapshots")
    func testOpenAIAndMammouthParsers() {
        let modelsJSON = #"{"data":[{"id":"gpt-5"},{"id":"o4-mini"},{"id":"gpt-4.1"}]}"#
        #expect(OpenAIAPIParser.modelCount(from: Data(modelsJSON.utf8)) == 3)
        #expect(MammouthAPIParser.modelCount(from: Data(modelsJSON.utf8)) == 3)

        let costsJSON = #"{"data":[{"results":[{"amount":{"value":1.25}},{"amount":{"value":2.50}}]}],"has_more":false}"#
        let parsedCosts = OpenAIAPIParser.parseOrganizationCosts(Data(costsJSON.utf8))
        #expect(abs((parsedCosts?.spendUSD ?? 0) - 3.75) < 0.01)

        var cfg = MammouthConfig(enabled: true, planName: "Expert", usedPercent: 30, resetsAt: fixedNow.addingTimeInterval(12 * 86_400))
        cfg.apiCredits = ManualBudgetConfig(monthlyLimit: 10, mode: .balance, manualBalance: 8.5, unit: "USD")
        let snap = ManualSnapshotBuilder.mammouth(config: cfg, apiModelCount: 3, now: fixedNow)
        #expect(snap != nil)
        #expect(snap?.provider == .mammouth)
        #expect(snap?.windows.count == 2)
        #expect(snap?.validities.count == 1)
    }

    @Test("ElevenLabs subscription parser extracts remaining credits, plan and renewal date")
    func testElevenLabsSubscriptionParser() {
        let resetUnix = Int(fixedNow.addingTimeInterval(20 * 86_400).timeIntervalSince1970)
        let json = """
        {
          "tier": "starter",
          "status": "active",
          "character_count": 7500,
          "character_limit": 30000,
          "next_character_count_reset_unix": \(resetUnix),
          "character_refresh_period": "monthly_period",
          "can_extend_character_limit": false
        }
        """
        let snap = ElevenLabsAPIParser.parseSnapshot(Data(json.utf8), now: fixedNow)
        #expect(snap != nil)
        #expect(snap?.provider == .elevenLabs)
        #expect(snap?.planLabel == "Starter")
        #expect(snap?.windows.count == 1)
        #expect(abs((snap?.windows.first?.usedPercent ?? 0) - 25.0) < 0.01)
        #expect(abs((snap?.windows.first?.balance ?? 0) - 22_500.0) < 0.01)
        #expect(snap?.validities.count == 1)
        #expect(snap?.validities.first?.kind == .creditRenewal)
    }

    @Test("Session (5h) windows are excluded from ranking and opportunities when showSessionWindows is false")
    func testSessionWindowsHiddenByDefault() {
        let engine = SurplusEngine()
        let sessionWin = engine.metrics(
            for: QuotaWindow(kind: .session, label: "5 h", usedPercent: 0, resetsAt: fixedNow.addingTimeInterval(1.5 * 3600), windowSeconds: 5 * 3600),
            now: fixedNow
        )
        let weeklyWin = engine.metrics(
            for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 80, resetsAt: fixedNow.addingTimeInterval(3 * 86_400), windowSeconds: 7 * 86_400),
            now: fixedNow
        )
        let report = AccountReport(
            accountID: "claude",
            provider: .claudeProfile,
            displayName: "claude",
            subtitle: "",
            sectionTitle: "Anthropic",
            hasSignal: true,
            isStale: false,
            capturedAt: fixedNow,
            source: AIMSource.codexbarWeb,
            sourceLabel: "CodexBar Web",
            planLabel: nil,
            accountEmail: nil,
            note: nil,
            sharesPoolID: nil,
            windows: [sessionWin, weeklyWin],
            validities: [],
            headline: weeklyWin,
            worstHealth: .moderate,
            rolling: nil,
            history: [],
            isUnderUsed: false,
            surplusPercent: nil,
            launchCLI: "claude",
            launchURL: nil
        )

        #expect(engine.rank(reports: [report], includeSessionWindows: false).isEmpty)
        #expect(engine.rank(reports: [report], includeSessionWindows: true).count == 1)

        let oppsHidden = OpportunityEngine.detect(reports: [report], validities: [], suggestions: [], expiryWarningDays: 5, includeSessionWindows: false, now: fixedNow)
        let oppsShown = OpportunityEngine.detect(reports: [report], validities: [], suggestions: [], expiryWarningDays: 5, includeSessionWindows: true, now: fixedNow)
        #expect(oppsHidden.isEmpty)
        #expect(oppsShown.count == 1)
    }

    @Test("iTerm2 launcher opens a tab inside the Hotkey Window when enabled")
    func testITermHotkeyWindowAppleScript() {
        let hotkeyScript = SessionLauncher.appleScript(shell: "exec claude", terminal: .iterm2, itermOpenInHotkeyWindow: true) ?? ""
        #expect(hotkeyScript.contains("is hotkey window"))
        #expect(hotkeyScript.contains("create tab with profile"))
        #expect(hotkeyScript.contains("reveal hotkey window"))

        let windowScript = SessionLauncher.appleScript(shell: "exec claude", terminal: .iterm2, itermOpenInHotkeyWindow: false) ?? ""
        #expect(!windowScript.contains("is hotkey window"))
        #expect(windowScript.contains("create window with default profile"))
    }

    @Test("CodexBar Claude Web Duet credit parses weekly balance, caches per matched profile, and skips manual placeholder")
    func testCodexBarClaudeDuetCreditLiveAndCached() throws {
        let profiles = [
            AnthropicProfileConfig(id: "claude", displayName: "claude", organizationName: "Personal Org", configDir: "~/.claude", emailHint: "alex@example.com"),
            AnthropicProfileConfig(id: "claude-work", displayName: "claude-work", organizationName: "Acme Studio", configDir: "~/.claude-work", emailHint: "work@acme.example")
        ]
        let webJSON = """
        [
          {
            "provider": "claude",
            "source": "web",
            "usage": {
              "accountEmail": "work@acme.example",
              "accountOrganization": "Acme Studio",
              "secondary": {
                "usedPercent": 100,
                "windowMinutes": 10080,
                "resetsAt": "2026-12-21T09:00:00Z"
              },
              "details": [
                {
                  "title": "Claude Duet credit",
                  "rows": [
                    {
                      "id": "claude-duet-credit",
                      "label": "Claude Duet credit",
                      "value": "$375.25 of $500.00 remaining",
                      "secondaryValue": "Resets 2026-12-21T09:00:00Z",
                      "usageValue": 375.25,
                      "progress": {
                        "used": 124.75,
                        "total": 500
                      }
                    }
                  ]
                }
              ]
            }
          }
        ]
        """
        let data = Data(webJSON.utf8)
        let billing = CodexBarParser.parseClaudeWebDuetBilling(data: data, profiles: profiles, now: fixedNow)
        #expect(billing != nil)
        #expect(billing?.orgID == "claude-work")
        #expect(abs((billing?.duetCredit?.limitUSD ?? 0) - 500.0) < 0.01)
        #expect(abs((billing?.duetCredit?.remainingUSD ?? 0) - 375.25) < 0.01)
        #expect(abs((billing?.duetCredit?.spentUSD ?? 0) - 124.75) < 0.01)
        #expect(billing?.duetCredit?.isExpiry == false)

        // When parsed against a different profile (`claude`), mismatched email payload is rejected outright
        let primarySnap = CodexBarParser.parseClaudeProfile(data: data, profile: profiles[0], sourceTag: AIMSource.codexbarWeb, home: "/tmp", now: fixedNow)
        #expect(primarySnap == nil)

        // Built overlay for `claude-work` emits live `.trial` window & validity notice, and suppresses synthetic placeholder
        let built = CodexBarParser.buildWindowsAndValidities(from: billing!, profile: profiles[1], now: fixedNow)
        #expect(built.windows.count == 1)
        #expect(built.windows.first?.kind == .trial)
        #expect(abs((built.windows.first?.balance ?? 0) - 375.25) < 0.01)
        #expect(built.validities.count == 1)

        let extras = ManualSnapshotBuilder.anthropicProfileExtras(profile: profiles[1], existingWindows: built.windows, now: fixedNow, home: "/tmp")
        #expect(extras.windows.contains(where: { $0.kind == .trial }) == false)

        // Raw `maple_sundial` parsing also works and ignores expired entries
        let rawMaple = JSON.parse(Data(#"{"maple_sundial":{"started":true,"limit_dollars":500,"remaining_dollars":350,"resets_at":"2026-12-22T14:00:00Z","ends_at":"2027-01-09T07:59:59Z"}}"#.utf8))!
        let parsedRaw = CodexBarParser.parseDuetCredit(from: rawMaple, now: fixedNow)
        #expect(abs((parsedRaw?.remainingUSD ?? 0) - 350.0) < 0.01)
        #expect(parsedRaw?.isExpiry == false)

        let expiredMaple = JSON.parse(Data(#"{"maple_sundial":{"started":true,"limit_dollars":500,"remaining_dollars":350,"resets_at":"2026-12-01T14:00:00Z","ends_at":"2026-12-05T07:59:59Z"}}"#.utf8))!
        #expect(CodexBarParser.parseDuetCredit(from: expiredMaple, now: fixedNow) == nil)
    }

    @Test("Autopilot triggers only for auto-armed tasks within deadline window and deduplicates per cycle")
    func testAutopilotEngineRulesAndDedup() {
        let engine = SurplusEngine()
        let resetIn8h = fixedNow.addingTimeInterval(8 * 3600)
        let resetIn20h = fixedNow.addingTimeInterval(20 * 3600)

        let grokWin = engine.metrics(
            for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 75, resetsAt: resetIn8h, windowSeconds: 7 * 86_400),
            now: fixedNow
        )
        let grokReport = AccountReport(
            accountID: "grok",
            provider: .grok,
            displayName: "Grok / Grok Build",
            subtitle: "",
            sectionTitle: "xAI & Grok",
            hasSignal: true,
            isStale: false,
            capturedAt: fixedNow,
            source: AIMSource.grok,
            sourceLabel: "grok CLI",
            planLabel: "Premium",
            accountEmail: nil,
            note: nil,
            sharesPoolID: nil,
            windows: [grokWin],
            validities: [],
            headline: grokWin,
            worstHealth: .moderate,
            rolling: nil,
            history: [],
            isUnderUsed: false,
            surplusPercent: nil,
            launchCLI: "grok",
            launchURL: nil
        )

        // Blocked Fable on exhausted Claude account must never trigger autopilot
        let exhaustedWeekly = engine.metrics(
            for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 100, resetsAt: resetIn8h, windowSeconds: 7 * 86_400),
            now: fixedNow
        )
        let blockedFable = engine.metrics(
            for: QuotaWindow(kind: .scopedWeekly, label: "Fable", usedPercent: 0, resetsAt: resetIn8h, windowSeconds: 7 * 86_400),
            now: fixedNow
        )
        let gatedClaudeWins = engine.applyParentGating([exhaustedWeekly, blockedFable])
        let blockedClaudeReport = AccountReport(
            accountID: "claude-blocked",
            provider: .claudeProfile,
            displayName: "claude-blocked",
            subtitle: "",
            sectionTitle: "Anthropic",
            hasSignal: true,
            isStale: false,
            capturedAt: fixedNow,
            source: AIMSource.codexbarCLI,
            sourceLabel: "CodexBar CLI",
            planLabel: "Max 20×",
            accountEmail: nil,
            note: nil,
            sharesPoolID: nil,
            windows: gatedClaudeWins,
            validities: [],
            headline: gatedClaudeWins.first,
            worstHealth: .critical,
            rolling: nil,
            history: [],
            isUnderUsed: false,
            surplusPercent: nil,
            launchCLI: "claude",
            launchURL: nil
        )

        // Far reset (20h > 12h) must not trigger
        let farWin = engine.metrics(
            for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 40, resetsAt: resetIn20h, windowSeconds: 7 * 86_400),
            now: fixedNow
        )
        let farCodexReport = AccountReport(
            accountID: "chatgpt-codex",
            provider: .chatgptCodex,
            displayName: "ChatGPT / Codex",
            subtitle: "",
            sectionTitle: "OpenAI",
            hasSignal: true,
            isStale: false,
            capturedAt: fixedNow,
            source: AIMSource.codexbar,
            sourceLabel: "CodexBar",
            planLabel: "Pro",
            accountEmail: nil,
            note: nil,
            sharesPoolID: nil,
            windows: [farWin],
            validities: [],
            headline: farWin,
            worstHealth: .healthy,
            rolling: nil,
            history: [],
            isUnderUsed: true,
            surplusPercent: 30,
            launchCLI: "codex",
            launchURL: nil
        )

        let manualOnlyTask = ManualTask(id: "t-manual", title: "Do not auto-run", autoLaunch: false, priority: .high)
        let autoTask = ManualTask(id: "t-auto", title: "Audit unit tests", projectPath: "/tmp/demo", autoLaunch: true, priority: .normal, affinity: .auto)

        // Disabled config => nothing
        let disabledCfg = AutopilotConfig(enabled: false, triggerHoursBeforeReset: 12, minimumRemainingPercent: 15)
        #expect(AutopilotEngine.evaluate(reports: [grokReport, blockedClaudeReport, farCodexReport], tasks: [manualOnlyTask, autoTask], existingRuns: [], config: disabledCfg, now: fixedNow).isEmpty)

        // Enabled config => triggers ONLY for grok + autoTask
        let enabledCfg = AutopilotConfig(enabled: true, triggerHoursBeforeReset: 12, minimumRemainingPercent: 15, maxLaunchesPerCycle: 1)
        let hits = AutopilotEngine.evaluate(reports: [grokReport, blockedClaudeReport, farCodexReport], tasks: [manualOnlyTask, autoTask], existingRuns: [], config: enabledCfg, now: fixedNow)
        #expect(hits.count == 1)
        #expect(hits.first?.account.accountID == "grok")
        #expect(hits.first?.task.id == "t-auto")

        // Deduplication once recorded for the same reset cycle
        let priorRun = AutopilotRunRecord(
            cycleKey: hits[0].cycleKey,
            launchedAt: fixedNow.addingTimeInterval(-300),
            accountID: "grok",
            accountName: "Grok / Grok Build",
            windowLabel: "Hebdo",
            remainingPercent: 25,
            hoursUntilReset: 8,
            taskID: "t-auto",
            taskTitle: "Audit unit tests",
            succeeded: true,
            summary: "ok"
        )
        let afterDedup = AutopilotEngine.evaluate(reports: [grokReport], tasks: [autoTask], existingRuns: [priorRun], config: enabledCfg, now: fixedNow)
        #expect(afterDedup.isEmpty)
    }

    @Test("Autopilot launcher writes prompt file, passes CLI prompt flag, and keeps Hotkey launch silent by default")
    func testAutopilotLauncherAndSQLitePersistence() throws {
        let tmpHome = FileManager.default.temporaryDirectory.appendingPathComponent("aim-ap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpHome, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpHome) }

        let win = SurplusEngine().metrics(
            for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 70, resetsAt: fixedNow.addingTimeInterval(6 * 3600), windowSeconds: 7 * 86_400),
            now: fixedNow
        )
        let agyAccount = AccountReport(
            accountID: "antigravity-gemini",
            provider: .antigravityGemini,
            displayName: "Antigravity · Gemini",
            subtitle: "",
            sectionTitle: "Google & Gemini",
            hasSignal: true,
            isStale: false,
            capturedAt: fixedNow,
            source: AIMSource.agy,
            sourceLabel: "agy CLI",
            planLabel: nil,
            accountEmail: nil,
            note: nil,
            sharesPoolID: nil,
            windows: [win],
            validities: [],
            headline: win,
            worstHealth: .moderate,
            rolling: nil,
            history: [],
            isUnderUsed: false,
            surplusPercent: nil,
            launchCLI: "agy",
            launchURL: nil
        )
        let task = ManualTask(id: "t1", title: "Improve docs", projectPath: "/tmp/repo", autoLaunch: true)
        let candidate = AutopilotCandidate(cycleKey: "agy|weekly|123", account: agyAccount, window: win, task: task, hoursUntilReset: 6, remainingPercent: 30, reason: "Antigravity : 30 % restant")

        var settings = AppSettings.default
        settings.autopilot.enabled = true
        settings.autopilot.revealHotkeyWindow = false

        let plan = SessionLauncher.autopilotPlan(candidate: candidate, settings: settings, home: tmpHome.path, runID: "run-test-1")
        #expect(plan != nil)
        #expect(plan?.copiesPrompt == false)
        #expect(plan?.promptFilePath != nil)
        #expect(FileManager.default.fileExists(atPath: plan?.promptFilePath ?? ""))
        #expect(plan?.shellCommand?.contains("exec agy --prompt-interactive \"$AIM_PROMPT\"") == true)
        #expect(plan?.appleScript?.contains("is hotkey window") == true)
        #expect(plan?.appleScript?.contains("reveal hotkey window") == false)

        // Verify SQLite persistence of ManualTask.autoLaunch and AutopilotRunRecord
        let dbPath = tmpHome.appendingPathComponent("aim.sqlite").path
        let store = try SQLiteStore(path: dbPath)
        try store.upsertTask(task)
        let loadedTasks = try store.loadTasks()
        #expect(loadedTasks.first?.autoLaunch == true)

        let record = AutopilotRunRecord(
            id: "run-test-1",
            cycleKey: candidate.cycleKey,
            launchedAt: fixedNow,
            accountID: agyAccount.accountID,
            accountName: agyAccount.displayName,
            windowLabel: "Hebdo",
            remainingPercent: 30,
            hoursUntilReset: 6,
            taskID: task.id,
            taskTitle: task.title,
            promptFilePath: plan?.promptFilePath,
            succeeded: true,
            summary: "Launched"
        )
        try store.saveAutopilotRuns([record])
        let reloaded = try store.loadAutopilotRuns()
        #expect(reloaded.count == 1)
        #expect(reloaded.first?.cycleKey == candidate.cycleKey)
    }

    @Test("ProviderFocus isolates accounts, pools, validities and skips blocked windows for best headroom")
    func testProviderFocusFilteringAndHeadroom() {
        let engine = SurplusEngine()
        let claudeExhausted = engine.metrics(
            for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 100, resetsAt: fixedNow.addingTimeInterval(24 * 3600), windowSeconds: 7 * 86_400),
            now: fixedNow
        )
        var blockedFable = engine.metrics(
            for: QuotaWindow(kind: .scopedWeekly, label: "Fable", usedPercent: 0, resetsAt: fixedNow.addingTimeInterval(24 * 3600), windowSeconds: 7 * 86_400),
            now: fixedNow
        )
        blockedFable.isBlockedByParent = true
        let openClawWin = engine.metrics(
            for: QuotaWindow(kind: .monthly, label: "Mensuel", usedPercent: 10, resetsAt: fixedNow.addingTimeInterval(10 * 86_400), windowSeconds: 30 * 86_400),
            now: fixedNow
        )

        let claudeAcc = AccountReport(
            accountID: "claude",
            provider: .claudeProfile,
            displayName: "claude",
            subtitle: "",
            sectionTitle: "Anthropic",
            hasSignal: true,
            isStale: false,
            capturedAt: fixedNow,
            source: AIMSource.codexbarWeb,
            sourceLabel: "CodexBar Web",
            planLabel: "Max 20×",
            accountEmail: nil,
            note: nil,
            sharesPoolID: nil,
            windows: [claudeExhausted, blockedFable],
            validities: [],
            headline: claudeExhausted,
            worstHealth: .critical,
            rolling: nil,
            history: [],
            isUnderUsed: false,
            surplusPercent: nil,
            launchCLI: "claude",
            launchURL: nil
        )
        let geminiAcc = AccountReport(
            accountID: "gemini-openclaw",
            provider: .geminiOpenClaw,
            displayName: "Gemini · OpenClaw",
            subtitle: "",
            sectionTitle: "Google & Gemini",
            hasSignal: true,
            isStale: false,
            capturedAt: fixedNow,
            source: AIMSource.openClaw,
            sourceLabel: "OpenClaw",
            planLabel: "OpenClaw",
            accountEmail: nil,
            note: nil,
            sharesPoolID: nil,
            windows: [openClawWin],
            validities: [],
            headline: openClawWin,
            worstHealth: .surplus,
            rolling: nil,
            history: [],
            isUnderUsed: true,
            surplusPercent: 50,
            launchCLI: nil,
            launchURL: nil
        )

        let anthropicPool = APICreditPoolReport(
            orgID: "claude",
            billingKind: .promotional,
            providerFamily: "anthropic",
            displayName: "claude",
            organizationName: "Example Org",
            promotionalCredit: PromotionalCreditInfo(name: "Promo", grantedUSD: 200, remainingUSD: 150, spentUSD: 50)
        )
        let xaiPaidPool = APICreditPoolReport(
            orgID: "xai-api",
            billingKind: .paidPrepaid,
            providerFamily: "xai",
            displayName: "API xAI",
            organizationName: "xAI",
            purchasedCredit: PurchasedCreditInfo(remainingUSD: 25),
            isLive: true
        )

        let state = DashboardState(
            generatedAt: fixedNow,
            usingDemoData: false,
            demoIsFallback: false,
            settings: .default,
            activeAccounts: [claudeAcc, geminiAcc],
            silentAccounts: [],
            activeSections: [],
            ranking: [],
            validities: [
                ValidityNotice(id: "v1", accountID: "gemini-openclaw", accountName: "Gemini · OpenClaw", title: "Fin pilote", kind: .trialExpiry, date: fixedNow.addingTimeInterval(20 * 86_400))
            ],
            opportunities: [],
            apiPools: [anthropicPool, xaiPaidPool],
            localEnvKeys: [],
            discoveredProjects: [],
            suggestions: [],
            diagnostics: [],
            startupWarning: nil
        )

        #expect(state.availableProviderFamilies == [ProviderFamily.anthropic, .gemini, .xai])

        let anthropicFocus = state.providerFocus(for: .anthropic, now: fixedNow)
        #expect(anthropicFocus.accounts.count == 1)
        #expect(anthropicFocus.promotionalRemainingUSD == 150)
        #expect(anthropicFocus.bestRemainingPercent == 0) // skips blocked 100% Fable window

        let geminiFocus = state.providerFocus(for: .gemini, now: fixedNow)
        #expect(geminiFocus.accounts.count == 1)
        #expect(geminiFocus.bestAccountID == "gemini-openclaw")
        #expect(geminiFocus.bestRemainingPercent == 90)
        #expect(geminiFocus.validities.count == 1)

        let xaiFocus = state.providerFocus(for: .xai, now: fixedNow)
        #expect(xaiFocus.accounts.isEmpty)
        #expect(xaiFocus.paidBalanceUSD == 25)
    }

    @Test("CodexBar --all-accounts Claude Web maps Duet credits independently to every matched Anthropic profile")
    func testClaudeWebAllAccountsDuetMapping() {
        let p1 = AnthropicProfileConfig(id: "claude", displayName: "claude", organizationName: "Org One", configDir: "~/.claude", emailHint: "one@example.com")
        let p2 = AnthropicProfileConfig(id: "claude-two", displayName: "claude-two", organizationName: "Org Two", configDir: "~/.claude-two", emailHint: "two@example.com")
        let p3 = AnthropicProfileConfig(id: "claude-three", displayName: "claude-three", organizationName: "Org Three", configDir: "~/.claude-three", emailHint: "three@example.com")

        let json = """
        [
          {
            "provider": "claude",
            "usage": {
              "accountEmail": "one@example.com",
              "secondary": {"usedPercent": 67, "resetsAt": "2026-12-22T22:00:00Z", "windowMinutes": 10080},
              "details": [{"title": "Claude Duet credit", "rows": [{"id": "claude-duet-credit", "label": "Claude Duet credit", "value": "$350.00 of $500.00 remaining", "secondaryValue": "Resets 2026-12-22T22:00:00Z", "usageValue": 350.0, "progress": {"total": 500, "used": 150}}]}]
            }
          },
          {
            "provider": "claude",
            "usage": {
              "accountEmail": "two@example.com",
              "secondary": {"usedPercent": 81, "resetsAt": "2026-12-20T07:00:00Z", "windowMinutes": 10080},
              "details": [{"title": "Claude Duet credit", "rows": [{"id": "claude-duet-credit", "label": "Claude Duet credit", "value": "$390.00 of $500.00 remaining", "secondaryValue": "Resets 2026-12-20T07:00:00Z", "usageValue": 390.0, "progress": {"total": 500, "used": 110}}]}]
            }
          },
          {
            "provider": "claude",
            "usage": {
              "accountEmail": "three@example.com",
              "secondary": {"usedPercent": 100, "resetsAt": "2026-12-21T09:00:00Z", "windowMinutes": 10080},
              "details": [{"title": "Claude Duet credit", "rows": [{"id": "claude-duet-credit", "label": "Claude Duet credit", "value": "$500.00 of $500.00 remaining", "secondaryValue": "Resets 2026-12-21T09:00:00Z", "usageValue": 500.0, "progress": {"total": 500, "used": 0}}]}]
            }
          }
        ]
        """
        let parsedAll = CodexBarParser.parseClaudeAllAccounts(data: Data(json.utf8), profiles: [p1, p2, p3], home: "/tmp", now: fixedNow)
        #expect(parsedAll.snapshots.count == 3)
        #expect(parsedAll.snapshots.first(where: { $0.accountID == "claude" })?.windows.first?.remainingPercent == 33)
        #expect(parsedAll.snapshots.first(where: { $0.accountID == "claude-two" })?.windows.first?.remainingPercent == 19)
        #expect(parsedAll.snapshots.first(where: { $0.accountID == "claude-three" })?.windows.first?.remainingPercent == 0)

        #expect(parsedAll.billings.count == 3)
        #expect(parsedAll.billings.first(where: { $0.orgID == "claude" })?.duetCredit?.remainingUSD == 350.0)
        #expect(parsedAll.billings.first(where: { $0.orgID == "claude-two" })?.duetCredit?.remainingUSD == 390.0)
        #expect(parsedAll.billings.first(where: { $0.orgID == "claude-three" })?.duetCredit?.remainingUSD == 500.0)

        // Strict email mismatch safeguard: single-profile call must not assign one@example.com data to claude-two
        let wrongMatch = CodexBarParser.parseClaudeProfile(data: Data(json.utf8), profile: p2, sourceTag: AIMSource.codexbarCLI, home: "/tmp", now: fixedNow)
        #expect(wrongMatch == nil)
    }

    @Test("Multi-account OpenAI subscription API credits support prorated first cycle, monthly rollover, validities, and Admin API spend")
    func testMultiAccountOpenAISubscriptionCreditsAndRollover() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("aim-openai-multi-\(UUID().uuidString)")
        let envDir = tmpDir.appendingPathComponent(".config/aim")
        try FileManager.default.createDirectory(at: envDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try "OPENAI_API_KEY=sk-proj-primary1111111111111111111111ekIA\n".write(
            to: envDir.appendingPathComponent("env"),
            atomically: true,
            encoding: .utf8
        )
        try "OPENAI_API_KEY=sk-proj-second22222222222222222222222ufgA\n".write(
            to: envDir.appendingPathComponent("worker.env"),
            atomically: true,
            encoding: .utf8
        )

        let cycle1End = fixedNow.addingTimeInterval(4 * 86_400)   // Dec 23, 2026 (prorated first cycle)
        let grantedAt = fixedNow.addingTimeInterval(-12 * 3600)   // Linked today mid-cycle
        let cycle2End = fixedNow.addingTimeInterval(18 * 86_400)

        let orgPrimary = OpenAIOrgConfig(
            id: "openai-api",
            displayName: "API OpenAI",
            organizationName: "Personal Org",
            emailHint: "primary@example.com",
            linkedAccountID: "chatgpt-codex",
            subscriptionBenefitEnabled: true,
            recurringMonthlyUSD: 100,
            apiBudget: ManualBudgetConfig(
                monthlyLimit: 18.0,          // Prorated first-month grant
                mode: .balance,
                manualBalance: 18.0,
                unit: "USD",
                dateGranted: grantedAt,
                validUntil: cycle1End,
                purchasedBalanceUSD: 6.04,   // Separate prepaid balance
                purchasedExpiresAt: fixedNow.addingTimeInterval(285 * 86_400)
            )
        )
        let orgSecondary = OpenAIOrgConfig(
            id: "openai-openclaw",
            displayName: "openai-openclaw",
            organizationName: "Secondary Org",
            emailHint: "secondary@acme.example",
            linkedAccountID: "chatgpt-openclaw",
            subscriptionBenefitEnabled: true,
            recurringMonthlyUSD: 100,
            apiBudget: ManualBudgetConfig(
                monthlyLimit: 100.0,
                mode: .balance,
                manualBalance: 85.0,
                unit: "USD",
                dateGranted: fixedNow.addingTimeInterval(-12 * 86_400),
                validUntil: cycle2End
            )
        )

        // Verify per-org SecretAccount slot naming and resolution
        #expect(orgPrimary.apiKeySecretAccount.rawValue == "openai")
        #expect(orgPrimary.adminSecretAccount.rawValue == "openai-admin")
        #expect(orgSecondary.apiKeySecretAccount.rawValue == "openai-openclaw")
        #expect(orgSecondary.adminSecretAccount.rawValue == "openai-admin-openclaw")
        #expect(orgSecondary.adminSecretAccount.environmentNames == ["OPENAI_ADMIN_KEY_OPENCLAW"])

        let secretStore = MemorySecretStore(initial: [
            .openaiAdmin: "sk-admin-primary",
            SecretAccount.openaiAPI(orgID: "openai-openclaw"): "sk-proj-sec"
        ])

        final class StartTimeBox: @unchecked Sendable { var value: String? }
        let capturedStartTime = StartTimeBox()
        let http = MockHTTP { url, headers in
            let auth = headers["Authorization"] ?? ""
            if url.path == "/v1/organization/projects" && auth.contains("sk-admin-primary") {
                return HTTPResponse(status: 200, body: Data(#"{"data":[{"id":"proj_1","name":"Default project","status":"active"}]}"#.utf8))
            }
            if url.path == "/v1/organization/costs" && auth.contains("sk-admin-primary") {
                let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
                capturedStartTime.value = comps?.queryItems?.first(where: { $0.name == "start_time" })?.value
                return HTTPResponse(
                    status: 200,
                    body: Data(#"{"data":[{"results":[{"amount":{"value":3.50},"project_id":"proj_1"}]}],"has_more":false}"#.utf8)
                )
            }
            if url.path == "/v1/organization/projects/proj_1/api_keys" {
                return HTTPResponse(
                    status: 200,
                    body: Data(#"{"data":[{"id":"key_1","name":"main-key","redacted_value":"sk-proj-******ekIA","created_at":1790000000}]}"#.utf8)
                )
            }
            if url.path == "/v1/models" {
                return HTTPResponse(status: 200, body: Data(#"{"data":[{"id":"gpt-5"},{"id":"o4-mini"}]}"#.utf8))
            }
            return HTTPResponse(status: 404, body: Data())
        }

        let memStore = MemoryStore()
        var settings = AppSettings.default
        settings.autoDemoFallback = false
        settings.openaiOrgs = [orgPrimary, orgSecondary]
        settings.localKeyAssignments["worker.env|OPENAI_API_KEY"] = "openai-openclaw"
        try memStore.saveSettings(settings)

        let exportPath = tmpDir.appendingPathComponent("quotas.json").path
        let engine = AIMEngine(
            store: memStore,
            secrets: secretStore,
            coordinator: QuotaCoordinator(runner: StubRunner(), http: http),
            scanner: ProjectScanner(),
            home: tmpDir.path,
            agentExportPath: exportPath
        )

        let state = await engine.refresh(now: fixedNow)

        // Costs query must start at `dateGranted` (mid-cycle link), not start of calendar month
        #expect(capturedStartTime.value == "\(Int(grantedAt.timeIntervalSince1970))")

        let primaryPool = state.promotionalPools.first(where: { $0.orgID == "openai-api" })
        let secondaryPool = state.promotionalPools.first(where: { $0.orgID == "openai-openclaw" })
        #expect(primaryPool != nil)
        #expect(secondaryPool != nil)

        // Primary org: 18.00 prorated grant - 3.50 live Admin API spend = 14.50 remaining, + 6.04 separate prepaid
        #expect(abs((primaryPool?.promotionalGrantedUSD ?? 0) - 18.0) < 0.01)
        #expect(abs((primaryPool?.promotionalSpentUSD ?? 0) - 3.5) < 0.01)
        #expect(abs((primaryPool?.promotionalRemainingUSD ?? 0) - 14.5) < 0.01)
        #expect(abs((primaryPool?.purchasedCredit?.remainingUSD ?? 0) - 6.04) < 0.01)
        #expect(primaryPool?.purchasedCredit?.expiresAt != nil)
        #expect(primaryPool?.promotionalCredit?.appliesTo?.contains("Codex") == true)
        #expect(primaryPool?.keys.first?.localEnvFile == "~/.config/aim/env")

        // Secondary org: 85.00 manual remaining / 100.00 granted, with worker.env key attached
        #expect(abs((secondaryPool?.promotionalRemainingUSD ?? 0) - 85.0) < 0.01)
        #expect(secondaryPool?.keys.contains(where: { $0.localEnvFile == "~/.config/aim/worker.env" }) == true)

        // Both expiring OpenAI pools appear in Validities and OpenAI ProviderFocusSummary
        #expect(state.validities.contains(where: { $0.accountID == "openai-api" && $0.kind == .creditRenewal }))
        #expect(state.validities.contains(where: { $0.accountID == "openai-openclaw" && $0.kind == .creditRenewal }))
        let openAIFocus = state.providerFocus(for: .openai, now: fixedNow)
        #expect(openAIFocus.promotionalPools.count == 2)
        #expect(abs(openAIFocus.promotionalRemainingUSD - 99.5) < 0.01)

        // Exported quotas.json places both in `api_credit_pools` (not `paid_api_keys`) and picks earliest-expiring `openai-api`
        let payload = AgentSnapshotExporter.buildPayload(from: state, now: fixedNow)
        #expect(payload.api_credit_pools.contains(where: { $0.org_id == "openai-api" }))
        #expect(payload.api_credit_pools.contains(where: { $0.org_id == "openai-openclaw" }))
        #expect(!payload.paid_api_keys.contains(where: { $0.org_id == "openai-api" }))
        #expect(payload.recommended_api_credit?.org_id == "openai-api")

        // Fast-forward 6 days past `cycle1End`: prorated 18 $ cycle expires and automatically renews to full 100 $/month!
        let afterRenewal = fixedNow.addingTimeInterval(6 * 86_400)
        let renewedState = await engine.preview(now: afterRenewal)
        let renewedPrimary = renewedState.promotionalPools.first(where: { $0.orgID == "openai-api" })
        #expect(abs((renewedPrimary?.promotionalGrantedUSD ?? 0) - 100.0) < 0.01)
        #expect(abs((renewedPrimary?.promotionalRemainingUSD ?? 0) - 100.0) < 0.01)
        #expect((renewedPrimary?.promotionalCredit?.expiresAt ?? .distantPast) > afterRenewal)
    }
}
