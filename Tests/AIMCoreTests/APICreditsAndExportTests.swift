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
}
