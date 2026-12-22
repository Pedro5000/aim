import Foundation

enum ClaudeUsageCache {
    static func read(profile: AnthropicProfileConfig, home: String, now: Date) -> AccountSnapshot? {
        let dir = profile.configDir.hasPrefix("~/")
            ? (home as NSString).appendingPathComponent(String(profile.configDir.dropFirst(2)))
            : profile.configDir
        let isDefault = profile.configDir == "~/.claude"
        let path = ((isDefault ? home : dir) as NSString).appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let root = JSON.parse(data),
              let account = root["oauthAccount"],
              let cache = root["cachedUsageUtilization"],
              let id = account["accountUuid"]?.string, !id.isEmpty, id == cache["accountUuid"]?.string,
              let captured = AIMDateParser.parse(cache["fetchedAtMs"]),
              (0...86_400).contains(now.timeIntervalSince(captured)),
              let usage = cache["utilization"] else { return nil }

        let email = account["emailAddress"]?.string
        if let hint = profile.emailHint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty,
           email?.caseInsensitiveCompare(hint) != .orderedSame { return nil }

        let limits = usage["limits"]?.array ?? []
        let weekly = limits.first { $0["kind"]?.string == "weekly_all" } ?? usage["seven_day"]
        guard let weekly, let parent = window(weekly, kind: .weekly, now: now) else { return nil }
        var windows = [parent]
        for limit in limits where limit["kind"]?.string == "weekly_scoped" {
            guard let label = limit["scope"]?["model"]?["display_name"]?.string, !label.isEmpty,
                  let scoped = window(limit, kind: .scopedWeekly, label: label, now: now),
                  !windows.contains(where: { $0.label == label }) else { continue }
            windows.append(scoped)
        }
        return AccountSnapshot(
            accountID: profile.id, provider: .claudeProfile, displayName: profile.displayName,
            capturedAt: captured, source: AIMSource.localClaude, windows: windows,
            planLabel: AIMFormat.planDisplayName(account["planDisplayName"]?.string),
            accountEmail: email, launchCLI: "claude",
            launchEnvOverrides: isDefault ? [:] : ["CLAUDE_CONFIG_DIR": dir]
        )
    }

    private static func window(
        _ limit: JSONValue, kind: WindowKind, label: String? = nil, now: Date
    ) -> QuotaWindow? {
        guard let used = JSONWalk.firstNumber(limit, keys: ["percent_precise", "percent", "utilization_precise", "utilization"]),
              (0...100).contains(used),
              let reset = AIMDateParser.parse(limit["resets_at"]), reset > now else { return nil }
        return QuotaMath.normalize(QuotaWindow(kind: kind, label: label, usedPercent: used, resetsAt: reset))
    }
}
