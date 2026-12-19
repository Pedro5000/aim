import Foundation

public struct LaunchPlan: Equatable, Sendable {
    public var accountID: String
    public var accountName: String
    public var title: String
    public var prompt: String
    public var workingDirectory: String?
    public var terminal: TerminalApp
    public var shellCommand: String?
    public var appleScript: String?
    public var openURL: String?
    public var openAppPath: String?
    public var copiesPrompt: Bool
    public var summary: String
    public var environmentName: String?

    public init(
        accountID: String,
        accountName: String,
        title: String,
        prompt: String,
        workingDirectory: String?,
        terminal: TerminalApp,
        shellCommand: String?,
        appleScript: String?,
        openURL: String?,
        openAppPath: String? = nil,
        copiesPrompt: Bool,
        summary: String,
        environmentName: String? = nil
    ) {
        self.accountID = accountID
        self.accountName = accountName
        self.title = title
        self.prompt = prompt
        self.workingDirectory = workingDirectory
        self.terminal = terminal
        self.shellCommand = shellCommand
        self.appleScript = appleScript
        self.openURL = openURL
        self.openAppPath = openAppPath
        self.copiesPrompt = copiesPrompt
        self.summary = summary
        self.environmentName = environmentName
    }
}

public enum LaunchSafety {
    public static func isSafeExecutable(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9._-]{1,32}$"#, options: .regularExpression) != nil
    }

    public static func isSafeEnvKey(_ value: String) -> Bool {
        value.range(of: #"^[A-Z][A-Z0-9_]{1,48}$"#, options: .regularExpression) != nil
    }

    public static func isSafeWebURL(_ value: String) -> Bool {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http"
    }

    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: " ")
    }
}

public enum SessionLauncher {
    public static func craftPrompt(
        taskTitle: String,
        detail: String,
        projectName: String?,
        account: AccountReport,
        category: SuggestionCategory?,
        isPassive: Bool = false
    ) -> String {
        var lines: [String] = []
        if let projectName { lines.append("Projet : \(projectName)") }
        lines.append("Compte : \(account.displayName)")
        lines.append("Objectif : \(taskTitle)")
        let trimmedDetail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDetail.isEmpty { lines.append(trimmedDetail) }
        if let category { lines.append("Catégorie : \(category.title)") }
        if isPassive {
            lines.append("Mode passif : analyse d'abord le dépôt, propose un plan court (3 à 5 étapes) puis exécute proprement les améliorations sûres et vérifiables (tests verts).")
        } else {
            lines.append("Propose d'abord un plan bref (3 à 5 étapes) puis attends ma validation avant d'appliquer des modifications étendues.")
        }
        let full = lines.joined(separator: "\n")
        return full.count > 4000 ? String(full.prefix(4000)) : full
    }

    public static func plan(
        taskTitle: String,
        detail: String,
        projectPath: String?,
        account: AccountReport,
        terminal: TerminalApp,
        itermOpenInHotkeyWindow: Bool = true,
        category: SuggestionCategory? = nil,
        isPassive: Bool = false,
        promptOverride: String? = nil,
        passAPIKey: Bool = true
    ) -> LaunchPlan {
        let projectName = projectPath.map { ($0 as NSString).lastPathComponent }
        let prompt = promptOverride ?? craftPrompt(
            taskTitle: taskTitle,
            detail: detail,
            projectName: projectName,
            account: account,
            category: category,
            isPassive: isPassive
        )

        if account.provider == .claudeDuet {
            let appPath = "/Applications/Claude Duet.app"
            if FileManager.default.fileExists(atPath: appPath) {
                return LaunchPlan(
                    accountID: account.accountID,
                    accountName: account.displayName,
                    title: taskTitle,
                    prompt: prompt,
                    workingDirectory: projectPath,
                    terminal: terminal,
                    shellCommand: nil,
                    appleScript: nil,
                    openURL: nil,
                    openAppPath: appPath,
                    copiesPrompt: true,
                    summary: "Copie le brief et ouvre Claude Duet.app"
                )
            }
        }

        if let url = account.launchURL ?? account.provider.defaultLaunchURL, LaunchSafety.isSafeWebURL(url) {
            return LaunchPlan(
                accountID: account.accountID,
                accountName: account.displayName,
                title: taskTitle,
                prompt: prompt,
                workingDirectory: projectPath,
                terminal: terminal,
                shellCommand: nil,
                appleScript: nil,
                openURL: url,
                copiesPrompt: true,
                summary: "Copie le brief et ouvre \(url)"
            )
        }

        guard let executable = account.launchCLI ?? account.provider.defaultLaunchCLI,
              LaunchSafety.isSafeExecutable(executable) else {
            return LaunchPlan(
                accountID: account.accountID,
                accountName: account.displayName,
                title: taskTitle,
                prompt: prompt,
                workingDirectory: projectPath,
                terminal: terminal,
                shellCommand: nil,
                appleScript: nil,
                openURL: nil,
                copiesPrompt: true,
                summary: "Brief copié dans le presse-papiers."
            )
        }

        let envName = passAPIKey ? account.launchEnvironmentName : nil
        let shell = singleLineShellCommand(
            executable: executable,
            projectPath: projectPath,
            environmentName: envName,
            envOverrides: account.launchEnvOverrides
        )
        let script = appleScript(shell: shell, terminal: terminal, itermOpenInHotkeyWindow: itermOpenInHotkeyWindow)
        let profileNote = account.launchEnvOverrides["CLAUDE_CONFIG_DIR"].map { " (profil \((($0 as NSString).lastPathComponent)))" } ?? ""
        let envNote = envName.map { " (\($0) lu depuis le trousseau)" } ?? ""
        let targetDesc = (terminal == .iterm2 && itermOpenInHotkeyWindow)
            ? "un onglet \(terminal.title) (Hotkey)"
            : terminal.title
        return LaunchPlan(
            accountID: account.accountID,
            accountName: account.displayName,
            title: taskTitle,
            prompt: prompt,
            workingDirectory: projectPath,
            terminal: terminal,
            shellCommand: shell,
            appleScript: script,
            openURL: nil,
            copiesPrompt: true,
            summary: "Ouvre \(targetDesc) avec `\(executable)`\(profileNote)\(envNote). Brief copié dans le presse-papiers.",
            environmentName: envName
        )
    }

    public static func singleLineShellCommand(
        executable: String,
        projectPath: String?,
        environmentName: String? = nil,
        envOverrides: [String: String] = [:]
    ) -> String {
        var parts: [String] = []
        if let projectPath, !projectPath.isEmpty {
            parts.append("cd \(LaunchSafety.shellQuote(projectPath))")
        }
        for (k, v) in envOverrides.sorted(by: { $0.key < $1.key }) where LaunchSafety.isSafeEnvKey(k) {
            parts.append("export \(k)=\(LaunchSafety.shellQuote(v))")
        }
        if let envSnippet = keychainExportSnippet(environmentName) {
            parts.append(envSnippet)
        }
        parts.append("printf '%s\\n' 'AIM · Brief copié dans le presse-papiers (Cmd+V).'")
        switch executable {
        case "cursor":
            parts.append("cursor .")
        case "zsh":
            parts.append("exec /bin/zsh -l")
        default:
            parts.append("exec \(executable)")
        }
        return parts.joined(separator: " && ")
    }

    public static func keychainExportSnippet(_ environmentName: String?) -> String? {
        guard let environmentName,
              let account = SecretAccount.fixed.first(where: { $0.primaryEnvironmentName == environmentName }) else {
            return nil
        }
        let service = LaunchSafety.shellQuote(AIMVersion.keychainService)
        let acct = LaunchSafety.shellQuote(account.rawValue)
        return "if [ -z \"${\(environmentName):-}\" ]; then \(environmentName)=\"$(/usr/bin/security find-generic-password -s \(service) -a \(acct) -w 2>/dev/null || true)\"; fi; export \(environmentName)"
    }

    public static func appleScript(
        shell: String,
        terminal: TerminalApp,
        itermOpenInHotkeyWindow: Bool = true
    ) -> String? {
        let escaped = LaunchSafety.appleScriptEscape(shell)
        switch terminal {
        case .terminal:
            return """
            tell application "Terminal"
                activate
                do script "\(escaped)"
            end tell
            """
        case .iterm2:
            if itermOpenInHotkeyWindow {
                return """
                tell application "iTerm"
                    set targetWindow to missing value
                    repeat with w in windows
                        try
                            if (is hotkey window of w) then
                                set targetWindow to w
                                exit repeat
                            end if
                        end try
                    end repeat
                    if targetWindow is not missing value then
                        tell targetWindow
                            set profName to ""
                            try
                                set profName to hotkey window profile
                            end try
                            if profName is not "" then
                                set newTab to (create tab with profile profName)
                            else
                                set newTab to (create tab with default profile)
                            end if
                            tell current session of newTab
                                write text "\(escaped)"
                            end tell
                            reveal hotkey window
                        end tell
                        activate
                    else if (count of windows) > 0 then
                        tell current window
                            set newTab to (create tab with default profile)
                            tell current session of newTab
                                write text "\(escaped)"
                            end tell
                        end tell
                        activate
                    else
                        activate
                        create window with default profile
                        tell current session of current window
                            write text "\(escaped)"
                        end tell
                    end if
                end tell
                """
            }
            return """
            tell application "iTerm"
                activate
                create window with default profile
                tell current session of current window
                    write text "\(escaped)"
                end tell
            end tell
            """
        case .ghostty:
            return nil
        }
    }

    public static func ghosttyArguments(shell: String) -> [String] {
        ["-na", "Ghostty", "--args", "-e", "/bin/zsh", "-lc", shell]
    }
}
