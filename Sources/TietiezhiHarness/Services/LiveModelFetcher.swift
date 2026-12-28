import Foundation
import TietiezhiHarnessCore

/// Fetches live available model IDs from a configured provider's `/models` endpoint.
public enum LiveModelFetcher {
    public struct FetchResult: Sendable {
        public let modelIDs: [String]
        public let message: String
    }

    public static func fetchModels(
        vendor: VendorID,
        baseURL: String,
        secret: String?,
        authMode: String?
    ) async throws -> FetchResult {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmedBase.isEmpty else {
            return FetchResult(modelIDs: [], message: "Base URL 为空")
        }

        let endpointString: String
        if vendor == .googleGemini {
            endpointString = "\(trimmedBase)/models"
        } else {
            endpointString = "\(trimmedBase)/models"
        }

        guard var components = URLComponents(string: endpointString) else {
            return FetchResult(modelIDs: [], message: "无效的接口地址：\(endpointString)")
        }

        if vendor == .googleGemini, let secret, !secret.isEmpty, authMode != "google_oauth" {
            var items = components.queryItems ?? []
            items.append(URLQueryItem(name: "key", value: secret))
            components.queryItems = items
        }

        guard let url = components.url else {
            return FetchResult(modelIDs: [], message: "无法构建请求 URL")
        }

        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let secret, !secret.isEmpty {
            switch vendor {
            case .anthropic:
                if authMode == "bearer_token" || authMode == "claude_oauth" {
                    request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
                } else {
                    request.setValue(secret, forHTTPHeaderField: "x-api-key")
                }
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            case .googleGemini:
                if authMode == "google_oauth" {
                    request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
                }
            default:
                request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
            }
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            return FetchResult(modelIDs: [], message: "无 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            return FetchResult(modelIDs: [], message: "拉取失败（HTTP \(http.statusCode)）")
        }

        let ids = parseModelIDs(from: data)
        return FetchResult(
            modelIDs: ids,
            message: ids.isEmpty ? "接口未返回可用模型" : "已同步 \(ids.count) 个在线模型"
        )
    }

    private static func parseModelIDs(from data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        var found: [String] = []
        // OpenAI / Anthropic / OpenRouter / Ollama compatible format: { "data": [ { "id": "..." } ] }
        if let items = json["data"] as? [[String: Any]] {
            for item in items {
                if let id = item["id"] as? String, !id.isEmpty {
                    found.append(id)
                }
            }
        }
        // Gemini / Ollama native format: { "models": [ { "name": "models/gemini-..." } ] }
        if found.isEmpty, let models = json["models"] as? [[String: Any]] {
            for item in models {
                if let rawName = (item["name"] as? String) ?? (item["id"] as? String), !rawName.isEmpty {
                    let clean = rawName.hasPrefix("models/") ? String(rawName.dropFirst("models/".count)) : rawName
                    found.append(clean)
                }
            }
        }

        var seen: Set<String> = []
        let unique = found.filter { seen.insert($0).inserted }
        let groups = unique.filter { $0.hasPrefix("group/") }.sorted()
        let others = unique.filter { !$0.hasPrefix("group/") }.sorted()
        return groups + others
    }
}
