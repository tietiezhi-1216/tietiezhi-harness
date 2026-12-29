import Foundation
import Security

public protocol KeychainStorageProtocol: Sendable {
    func saveSecret(_ secret: String, for vendor: VendorID) throws
    func readSecret(for vendor: VendorID) throws -> String?
    func hasSecret(for vendor: VendorID) throws -> Bool
    func deleteSecret(for vendor: VendorID) throws
}

public protocol ExternalKeychainReaderProtocol: Sendable {
    func hasItem(service: String, account: String?) -> Bool
    func readSecret(service: String, account: String?) -> String?
}

public enum KeychainStorageError: Error, LocalizedError, Sendable {
    case encodingFailed
    case unhandledStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Failed to encode secret as UTF-8"
        case .unhandledStatus(let status):
            return "Keychain operation failed with status \(status)"
        }
    }
}

public final class SecurityKeychainStorage: KeychainStorageProtocol, Sendable {
    public static let defaultService = "com.tietiezhi.harness.api-keys"
    private let service: String

    public init(service: String = SecurityKeychainStorage.defaultService) {
        self.service = service
    }

    public func saveSecret(_ secret: String, for vendor: VendorID) throws {
        guard let data = secret.data(using: .utf8) else { throw KeychainStorageError.encodingFailed }
        let query = baseQuery(for: vendor)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainStorageError.unhandledStatus(addStatus) }
        } else if status != errSecSuccess {
            throw KeychainStorageError.unhandledStatus(status)
        }
    }

    public func readSecret(for vendor: VendorID) throws -> String? {
        var query = baseQuery(for: vendor)
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainStorageError.unhandledStatus(status) }
        guard let data = result as? Data, let secret = String(data: data, encoding: .utf8), !secret.isEmpty else { return nil }
        return secret
    }

    public func hasSecret(for vendor: VendorID) throws -> Bool {
        var query = baseQuery(for: vendor)
        query[kSecReturnAttributes as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw KeychainStorageError.unhandledStatus(status) }
        return true
    }

    public func deleteSecret(for vendor: VendorID) throws {
        let status = SecItemDelete(baseQuery(for: vendor) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound { throw KeychainStorageError.unhandledStatus(status) }
    }

    private func baseQuery(for vendor: VendorID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: vendor.rawValue]
    }
}

public final class InMemoryKeychainStorage: KeychainStorageProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [VendorID: String]

    public init(initial: [VendorID: String] = [:]) { self.storage = initial }
    public func saveSecret(_ secret: String, for vendor: VendorID) throws { lock.withLock { storage[vendor] = secret } }
    public func readSecret(for vendor: VendorID) throws -> String? {
        lock.withLock { storage[vendor].flatMap { $0.isEmpty ? nil : $0 } }
    }
    public func hasSecret(for vendor: VendorID) throws -> Bool {
        lock.withLock { storage[vendor].map { !$0.isEmpty } ?? false }
    }
    public func deleteSecret(for vendor: VendorID) throws { lock.withLock { _ = storage.removeValue(forKey: vendor) } }
}

public final class SecurityExternalKeychainReader: ExternalKeychainReaderProtocol, Sendable {
    public init() {}

    public func hasItem(service: String, account: String?) -> Bool {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        var result: AnyObject?
        return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
    }

    public func readSecret(service: String, account: String?) -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8),
              !str.isEmpty else {
            return nil
        }
        return str
    }
}

public struct ResolvedCredential: Sendable, Equatable {
    public let descriptor: DiscoveredCredential
    public let secret: String?

    public init(descriptor: DiscoveredCredential, secret: String?) {
        self.descriptor = descriptor
        self.secret = secret
    }
}

public final class CredentialDiscoveryService: Sendable {
    public let homeDirectory: URL
    public let environment: [String: String]
    public let keychain: KeychainStorageProtocol
    public let externalKeychainReader: ExternalKeychainReaderProtocol

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        keychain: KeychainStorageProtocol = SecurityKeychainStorage(),
        externalKeychainReader: ExternalKeychainReaderProtocol = SecurityExternalKeychainReader()
    ) {
        self.homeDirectory = homeDirectory
        self.environment = environment
        self.keychain = keychain
        self.externalKeychainReader = externalKeychainReader
    }

    public static func redactedPreview(_ secret: String) -> String {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.count <= 8 { return "***" }
        return "\(trimmed.prefix(4))••••\(trimmed.suffix(4))"
    }

    public func discoverCredentials(preferences: [VendorID: AuthSourcePreference] = [:]) -> [DiscoveredCredential] {
        VendorID.allCases.compactMap { bestCredential(for: $0, preference: preferences[$0] ?? .auto) }
    }

    public func discoverAllCandidates(for vendor: VendorID) -> [DiscoveredCredential] {
        var candidates: [DiscoveredCredential] = []
        if let kc = discoverAppKeychain(for: vendor) { candidates.append(kc) }
        candidates.append(contentsOf: discoverCLICredentials(for: vendor))
        if let env = discoverEnvironmentCredential(for: vendor) { candidates.append(env) }
        if vendor == .ollama {
            candidates.append(DiscoveredCredential(
                vendor: .ollama, sourceKind: .localNoAuth, sourceDetail: "本地 Ollama 默认免鉴权",
                maskedPreview: "无需凭据", authMode: "none", baseURLHint: VendorID.ollama.defaultBaseURL, isAvailable: true
            ))
        }
        return candidates
    }

    public func bestCredential(for vendor: VendorID, preference: AuthSourcePreference = .auto) -> DiscoveredCredential? {
        if preference == .none {
            return vendor == .ollama ? discoverAllCandidates(for: .ollama).first(where: { $0.sourceKind == .localNoAuth }) : nil
        }
        let candidates = discoverAllCandidates(for: vendor)
        switch preference {
        case .auto: return candidates.first
        case .keychain: return candidates.first { $0.sourceKind == .keychain }
        case .cliCredential:
            return candidates.first {
                switch $0.sourceKind {
                case .codexCLI, .claudeCodeKeychain, .claudeCodeFile, .claudeSettingsEnv, .geminiCLI, .magpieLocal: return true
                case .keychain, .environment, .localNoAuth: return false
                }
            }
        case .environment: return candidates.first { $0.sourceKind == .environment }
        case .none: return nil
        }
    }

    public func resolveSecret(for vendor: VendorID, preference: AuthSourcePreference = .auto) -> ResolvedCredential? {
        guard let descriptor = bestCredential(for: vendor, preference: preference) else { return nil }
        return resolveSecret(for: descriptor)
    }

    public func resolveSecret(for descriptor: DiscoveredCredential) -> ResolvedCredential? {
        let secret = resolveSecretValue(for: descriptor)
        if descriptor.sourceKind != .localNoAuth && (secret == nil || secret?.isEmpty == true) { return nil }
        return ResolvedCredential(descriptor: descriptor, secret: secret)
    }

    // MARK: - Passive Discovery Helpers (No external kSecReturnData)

    private func discoverAppKeychain(for vendor: VendorID) -> DiscoveredCredential? {
        guard (try? keychain.hasSecret(for: vendor)) == true else {
            return nil
        }
        return DiscoveredCredential(
            vendor: vendor,
            sourceKind: .keychain,
            sourceDetail: "应用内置 Keychain (\(SecurityKeychainStorage.defaultService))",
            maskedPreview: "应用 Keychain 已配置",
            authMode: "api_key",
            isAvailable: true
        )
    }

    private func discoverEnvironmentCredential(for vendor: VendorID) -> DiscoveredCredential? {
        for key in vendor.environmentVariableKeys {
            if let value = environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                let authMode = (vendor == .anthropic && key == "ANTHROPIC_AUTH_TOKEN") ? "bearer_token" : "api_key"
                return DiscoveredCredential(
                    vendor: vendor,
                    sourceKind: .environment,
                    sourceDetail: "环境变量 $\(key)",
                    maskedPreview: Self.redactedPreview(value),
                    authMode: authMode,
                    isAvailable: true
                )
            }
        }
        return nil
    }

    private func discoverCLICredentials(for vendor: VendorID) -> [DiscoveredCredential] {
        switch vendor {
        case .openai:
            return discoverCodexCLI()
        case .anthropic:
            return discoverClaudeCLI()
        case .googleGemini:
            return discoverGeminiCLI()
        case .magpie:
            return discoverMagpieLocal()
        default:
            return []
        }
    }

    private func discoverCodexCLI() -> [DiscoveredCredential] {
        let authURL = homeDirectory.appendingPathComponent(".codex/auth.json")
        guard let json = readJSONDictionary(at: authURL) else { return [] }
        let baseHint = parseCodexConfigBaseURL()

        if let apiKey = trimmedString(json["OPENAI_API_KEY"]) {
            return [DiscoveredCredential(
                vendor: .openai, sourceKind: .codexCLI,
                sourceDetail: "~/.codex/auth.json (OPENAI_API_KEY)",
                maskedPreview: Self.redactedPreview(apiKey), authMode: "api_key",
                baseURLHint: baseHint, isAvailable: true
            )]
        }

        if let tokens = json["tokens"] as? [String: Any],
           let token = trimmedString(tokens["access_token"]) ?? trimmedString(tokens["id_token"]) {
            return [DiscoveredCredential(
                vendor: .openai, sourceKind: .codexCLI,
                sourceDetail: "~/.codex/auth.json (ChatGPT OAuth)",
                maskedPreview: Self.redactedPreview(token), authMode: "chatgpt_oauth",
                baseURLHint: baseHint, isAvailable: true
            )]
        }
        return []
    }

    private func discoverClaudeCLI() -> [DiscoveredCredential] {
        var results: [DiscoveredCredential] = []
        let baseHint = readClaudeSettingsBaseURL()

        // Passive metadata-only check: NEVER read secret data from external Keychain items during discovery
        if externalKeychainReader.hasItem(service: "Claude Code-credentials", account: nil) {
            results.append(DiscoveredCredential(
                vendor: .anthropic, sourceKind: .claudeCodeKeychain,
                sourceDetail: "macOS Keychain \"Claude Code-credentials\"",
                maskedPreview: "Keychain item present", authMode: "claude_oauth",
                baseURLHint: baseHint, isAvailable: true
            ))
        }

        let credsURL = homeDirectory.appendingPathComponent(".claude/.credentials.json")
        if let json = readJSONDictionary(at: credsURL),
           let oauth = json["claudeAiOauth"] as? [String: Any],
           let accessToken = trimmedString(oauth["accessToken"]) {
            results.append(DiscoveredCredential(
                vendor: .anthropic, sourceKind: .claudeCodeFile,
                sourceDetail: "~/.claude/.credentials.json",
                maskedPreview: Self.redactedPreview(accessToken), authMode: "claude_oauth",
                baseURLHint: baseHint, isAvailable: true
            ))
        }

        let settingsURL = homeDirectory.appendingPathComponent(".claude/settings.json")
        if let json = readJSONDictionary(at: settingsURL), let env = json["env"] as? [String: Any] {
            if let authToken = trimmedString(env["ANTHROPIC_AUTH_TOKEN"]) {
                results.append(DiscoveredCredential(
                    vendor: .anthropic, sourceKind: .claudeSettingsEnv,
                    sourceDetail: "~/.claude/settings.json (ANTHROPIC_AUTH_TOKEN)",
                    maskedPreview: Self.redactedPreview(authToken), authMode: "bearer_token",
                    baseURLHint: baseHint, isAvailable: true
                ))
            } else if let apiKey = trimmedString(env["ANTHROPIC_API_KEY"]) {
                results.append(DiscoveredCredential(
                    vendor: .anthropic, sourceKind: .claudeSettingsEnv,
                    sourceDetail: "~/.claude/settings.json (ANTHROPIC_API_KEY)",
                    maskedPreview: Self.redactedPreview(apiKey), authMode: "api_key",
                    baseURLHint: baseHint, isAvailable: true
                ))
            }
        }
        return results
    }

    private func discoverGeminiCLI() -> [DiscoveredCredential] {
        let credsURL = homeDirectory.appendingPathComponent(".gemini/oauth_creds.json")
        guard let json = readJSONDictionary(at: credsURL),
              let token = trimmedString(json["access_token"]) else {
            return []
        }
        return [DiscoveredCredential(
            vendor: .googleGemini, sourceKind: .geminiCLI,
            sourceDetail: "~/.gemini/oauth_creds.json",
            maskedPreview: Self.redactedPreview(token), authMode: "google_oauth",
            isAvailable: true
        )]
    }

    private func discoverMagpieLocal() -> [DiscoveredCredential] {
        guard let entry = readMagpieCallerKeyEntry() else { return [] }
        let baseURLHint = readMagpieGatewayBaseURL()
        return [DiscoveredCredential(
            vendor: .magpie, sourceKind: .magpieLocal,
            sourceDetail: "~/.config/magpie/caller-keys.json (\(entry.name))",
            maskedPreview: Self.redactedPreview(entry.secret), authMode: "api_key",
            baseURLHint: baseURLHint, isAvailable: true
        )]
    }

    private func readMagpieGatewayBaseURL() -> String {
        let gatewayURL = homeDirectory.appendingPathComponent(".config/magpie/gateway.json")
        guard let json = readJSONDictionary(at: gatewayURL),
              let addr = trimmedString(json["addr"]),
              let colonIdx = addr.lastIndex(of: ":") else {
            return VendorID.magpie.defaultBaseURL
        }
        let portString = addr[addr.index(after: colonIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = Int(portString), (1...65535).contains(port) else {
            return VendorID.magpie.defaultBaseURL
        }
        return "http://127.0.0.1:\(port)/v1"
    }

    private func readMagpieCallerKeyEntry() -> (name: String, secret: String)? {
        let keysURL = homeDirectory.appendingPathComponent(".config/magpie/caller-keys.json")
        guard let data = try? Data(contentsOf: keysURL),
              let rawArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }
        let validEntries: [(name: String, secret: String, hasModelRestriction: Bool)] = rawArray.compactMap { item in
            guard let secret = trimmedString(item["secret"]) else { return nil }
            let name = trimmedString(item["name"]) ?? "Magpie"
            let models = item["models"] as? [Any]
            let restricted = !(models?.isEmpty ?? true)
            return (name: name, secret: secret, hasModelRestriction: restricted)
        }
        if let preferred = validEntries.first(where: { !$0.hasModelRestriction && $0.name.caseInsensitiveCompare("Magpie") == .orderedSame }) {
            return (preferred.name, preferred.secret)
        }
        if let unrestricted = validEntries.first(where: { !$0.hasModelRestriction }) {
            return (unrestricted.name, unrestricted.secret)
        }
        if let first = validEntries.first {
            return (first.name, first.secret)
        }
        return nil
    }

    // MARK: - On-Demand Secret Resolution

    private func resolveSecretValue(for descriptor: DiscoveredCredential) -> String? {
        switch descriptor.sourceKind {
        case .keychain:
            return try? keychain.readSecret(for: descriptor.vendor)
        case .codexCLI:
            guard let json = readJSONDictionary(at: homeDirectory.appendingPathComponent(".codex/auth.json")) else { return nil }
            if let apiKey = trimmedString(json["OPENAI_API_KEY"]) { return apiKey }
            if let tokens = json["tokens"] as? [String: Any] {
                return trimmedString(tokens["access_token"]) ?? trimmedString(tokens["id_token"])
            }
            return nil
        case .claudeCodeKeychain:
            guard let raw = externalKeychainReader.readSecret(service: "Claude Code-credentials", account: nil) else { return nil }
            if let data = raw.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let oauth = json["claudeAiOauth"] as? [String: Any], let token = trimmedString(oauth["accessToken"]) {
                    return token
                }
                if let token = trimmedString(json["accessToken"]) { return token }
            }
            return trimmedString(raw)
        case .claudeCodeFile:
            guard let json = readJSONDictionary(at: homeDirectory.appendingPathComponent(".claude/.credentials.json")),
                  let oauth = json["claudeAiOauth"] as? [String: Any] else { return nil }
            return trimmedString(oauth["accessToken"])
        case .claudeSettingsEnv:
            guard let json = readJSONDictionary(at: homeDirectory.appendingPathComponent(".claude/settings.json")),
                  let env = json["env"] as? [String: Any] else { return nil }
            return trimmedString(env["ANTHROPIC_AUTH_TOKEN"]) ?? trimmedString(env["ANTHROPIC_API_KEY"])
        case .geminiCLI:
            guard let json = readJSONDictionary(at: homeDirectory.appendingPathComponent(".gemini/oauth_creds.json")) else { return nil }
            return trimmedString(json["access_token"])
        case .magpieLocal:
            return readMagpieCallerKeyEntry()?.secret
        case .environment:
            return descriptor.vendor.environmentVariableKeys.compactMap { trimmedString(environment[$0]) }.first
        case .localNoAuth:
            return nil
        }
    }

    private func trimmedString(_ value: Any?) -> String? {
        guard let str = value as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func readJSONDictionary(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }

    private func readClaudeSettingsBaseURL() -> String? {
        guard let json = readJSONDictionary(at: homeDirectory.appendingPathComponent(".claude/settings.json")),
              let env = json["env"] as? [String: Any] else { return nil }
        return trimmedString(env["ANTHROPIC_BASE_URL"])
    }

    private enum CodexTOMLSection {
        case topLevel
        case modelProvider(String)
        case other
    }

    private func parseCodexConfigBaseURL() -> String? {
        guard let text = try? String(contentsOf: homeDirectory.appendingPathComponent(".codex/config.toml"), encoding: .utf8) else {
            return nil
        }
        return Self.parseCodexConfigBaseURL(from: text)
    }

    internal static func parseCodexConfigBaseURL(from text: String) -> String? {
        var section: CodexTOMLSection = .topLevel
        var selectedProvider: String?
        var topLevelBaseURL: String?
        var providerBaseURLs: [String: String] = [:]

        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = stripTOMLComment(rawLine).trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("[") {
                if trimmed.hasPrefix("[[") && trimmed.hasSuffix("]]") {
                    section = .other
                } else if trimmed.hasSuffix("]") {
                    let header = trimmed.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                    if header.hasPrefix("model_providers."),
                       let provider = parseTOMLProviderSegment(String(header.dropFirst("model_providers.".count))) {
                        section = .modelProvider(provider)
                    } else {
                        section = .other
                    }
                }
                continue
            }

            let parts = trimmed.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            guard let value = unquoteTOMLValue(String(parts[1])) else { continue }

            switch section {
            case .topLevel:
                if key == "model_provider" { selectedProvider = value }
                else if key == "base_url" || key == "openai_base_url" { topLevelBaseURL = value }
            case .modelProvider(let provider):
                if key == "base_url" || key == "openai_base_url" { providerBaseURLs[provider] = value }
            case .other:
                break
            }
        }

        if let selectedProvider {
            return providerBaseURLs[selectedProvider] ?? topLevelBaseURL
        }
        return topLevelBaseURL ?? providerBaseURLs["openai"]
    }

    private static func stripTOMLComment(_ line: Substring) -> String {
        var result = ""
        var inSingle = false, inDouble = false, escaped = false
        for ch in line {
            if escaped { result.append(ch); escaped = false; continue }
            if inDouble && ch == "\\" { result.append(ch); escaped = true; continue }
            if ch == "\"" && !inSingle { inDouble.toggle(); result.append(ch); continue }
            if ch == "'" && !inDouble { inSingle.toggle(); result.append(ch); continue }
            if ch == "#" && !inSingle && !inDouble { break }
            result.append(ch)
        }
        return result
    }

    private static func parseTOMLProviderSegment(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2 {
            let inner = String(trimmed.dropFirst().dropLast())
            return inner.isEmpty ? nil : inner
        }
        if trimmed.hasPrefix("'") && trimmed.hasSuffix("'") && trimmed.count >= 2 {
            let inner = String(trimmed.dropFirst().dropLast())
            return inner.isEmpty ? nil : inner
        }
        return trimmed.contains(".") ? nil : trimmed
    }

    private static func unquoteTOMLValue(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2 {
            let unescaped = String(trimmed.dropFirst().dropLast())
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
            return unescaped.isEmpty ? nil : unescaped
        }
        if trimmed.hasPrefix("'") && trimmed.hasSuffix("'") && trimmed.count >= 2 {
            let inner = String(trimmed.dropFirst().dropLast())
            return inner.isEmpty ? nil : inner
        }
        return trimmed
    }
}
