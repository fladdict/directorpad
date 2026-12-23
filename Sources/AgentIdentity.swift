import Darwin
import Foundation
import Security

// A clientInfo.name can be chosen by any stdio client. Only a known, running,
// signed launcher can own a reusable grant. Never key a decision by PID or name.
enum AgentApp: String, Codable, CaseIterable, Identifiable {
    case chatGPT, claude, codex
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chatGPT: return "ChatGPT"
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }

    static func parent(of pid: pid_t) -> pid_t? {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue:info))
        guard proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,size) == size, info.pbi_ppid > 1 else { return nil }
        return pid_t(info.pbi_ppid)
    }

    private enum SignedLauncher {
        case chatGPT, claude, codex, openAIHelper, claudeHelper

        static func identify(_ pid: pid_t) -> Self? {
            guard pid > 1 else { return nil }
            let flags = SecCSFlags(rawValue:0)
            var guest: SecCode?
            let attributes = [kSecGuestAttributePid as String:pid] as CFDictionary
            guard SecCodeCopyGuestWithAttributes(nil,attributes,flags,&guest) == errSecSuccess,
                  let guest else { return nil }

            // Check an explicit requirement against the live process. Looking up
            // the name of an enclosing .app (or just its path) is insufficient.
            func matches(_ team: String, _ identifiers: [String]) -> Bool {
                let ids = identifiers.map { "identifier \"\($0)\"" }.joined(separator:" or ")
                let expression = "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and (\(ids))"
                var requirement: SecRequirement?
                guard SecRequirementCreateWithString(expression as CFString,flags,&requirement) == errSecSuccess,
                      let requirement else { return false }
                return SecCodeCheckValidity(guest,flags,requirement) == errSecSuccess
            }
            if matches("2DC432GLL2",["com.openai.codex","com.openai.chat"]) { return .chatGPT }
            if matches("2DC432GLL2",["codex"]) { return .codex }
            if matches("Q6L2SF6YDW",["com.anthropic.claudefordesktop"]) { return .claude }
            if matches("2DC432GLL2",["com.openai.codex.helper","com.openai.sky.app"]) { return .openAIHelper }
            if matches("Q6L2SF6YDW",["com.anthropic.claudefordesktop.helper"]) { return .claudeHelper }
            return nil
        }
    }

    // Follow only recognized signed helpers. A shell, python or node somewhere
    // below a trusted app must not inherit that app's access.
    static func identify(launcher pid: pid_t) -> Self? {
        guard let direct = SignedLauncher.identify(pid) else { return nil }
        switch direct {
        case .chatGPT: return .chatGPT
        case .claude: return .claude
        case .claudeHelper:
            guard let owner = parent(of:pid), SignedLauncher.identify(owner) == .claude else { return nil }
            return .claude
        case .openAIHelper, .codex:
            var current = pid
            for _ in 0..<3 {
                guard let owner = parent(of:current), let parentApp = SignedLauncher.identify(owner) else { break }
                if parentApp == .chatGPT { return .chatGPT }
                guard parentApp == .openAIHelper else { break }
                current = owner
            }
            return direct == .codex ? .codex : nil
        }
    }
}
