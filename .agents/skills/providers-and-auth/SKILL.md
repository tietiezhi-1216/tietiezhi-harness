---
name: providers-and-auth
description: 14 家主流 AI 厂商配置（含 Magpie 本地网关）、ModelCatalog、ThinkingLevelMapper、WireAdapters 多协议流式适配及 Keychain/CLI 凭据发现安全边界。
---

# 多厂商接入、思考等级与凭据发现规范

## 1. 支持厂商与协议矩阵（`VendorID` & `ModelCatalog`）

`ProviderModels.swift` 定义了 14 个 `VendorID`（全部 `CaseIterable, Identifiable`）：

| VendorID | 默认协议 (`WireProtocol`) | 默认环境变量 |
| :--- | :--- | :--- |
| `.openai` | `.openAIResponses` | `OPENAI_API_KEY` |
| `.anthropic` | `.anthropicMessages` | `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` |
| `.googleGemini` | `.geminiGenerateContent` | `GEMINI_API_KEY`, `GOOGLE_API_KEY` |
| `.deepseek` | `.openAIChatCompletions` | `DEEPSEEK_API_KEY` |
| `.qwen` | `.openAIChatCompletions` | `DASHSCOPE_API_KEY`, `QWEN_API_KEY` |
| `.zhipu` | `.openAIChatCompletions` | `ZHIPUAI_API_KEY`, `ZHIPU_API_KEY` |
| `.moonshot` | `.openAIChatCompletions` | `MOONSHOT_API_KEY` |
| `.xai` | `.openAIChatCompletions` | `XAI_API_KEY` |
| `.groq` | `.openAIChatCompletions` | `GROQ_API_KEY` |
| `.openrouter` | `.openAIChatCompletions` | `OPENROUTER_API_KEY` |
| `.magpie` | `.openAIChatCompletions` | `MAGPIE_API_KEY` 或 `~/.config/magpie/` 自动发现（默认 `http://127.0.0.1:3425/v1`） |
| `.mistral` | `.openAIChatCompletions` | `MISTRAL_API_KEY` |
| `.ollama` | `.openAIChatCompletions` | 本地免鉴权（`http://127.0.0.1:11434/v1`） |
| `.customOpenAICompatible` | `.openAIChatCompletions` | `CUSTOM_OPENAI_API_KEY` |

`ModelCatalog` 提供内置模型元数据（上下文窗口、最大输出、思考能力、单百万 Token 价格）并支持合并用户配置的 `ProviderConfig.customModelIDs`。

## 2. 思考等级协议映射（`ThinkingLevelMapper`）

统一 6 档 `ThinkingLevel`：`.off` / `.minimal` / `.low` / `.medium` / `.high` / `.xhigh`：

- **`.openAIResponses`**：`reasoning: ["effort": effort]`（`.off` 时移除）。
- **`.openAIChatCompletions`**：`reasoning_effort`（`.minimal/.low -> "low"`，`.medium -> "medium"`，`.high/.xhigh -> "high"`；`.off` 时移除）。
- **`.anthropicMessages`**：非 `.off` 时设置 `thinking: ["type": "enabled", "budget_tokens": budget]`（`1024 / 2048 / 4096 / 10240 / 24576`），且强制保证 `max_tokens >= budget + 2048`。
- **`.geminiGenerateContent`**：设置 `generationConfig.thinkingConfig = ["thinkingBudget": budget]`（`.off -> 0`，其余 `1024 / 2048 / 8192 / 16384 / 24576`）。

## 3. 多协议与 `authMode` 路由（`WireAdapters` & `LLMProviderClient`）

`WireAdapters.buildURLRequest(for:)` 与 `SSEEventParser` 统一处理 4 种协议与 `authMode`：

- **OpenAI Responses**：`authMode == "chatgpt_oauth"` 且未覆盖默认 Base URL 时，自动路由至 `WireAdapters.codexResponsesEndpoint`（`https://chatgpt.com/backend-api/codex/responses`）。
- **OpenAI Chat Completions**：默认附带 `stream_options: ["include_usage": true]`，若服务商省略最终 `usage` 块，由 `AgentRunner.resolveEffectiveUsage` 自动使用本地字节估算兜底。
- **Anthropic Messages**：
  - `authMode == "api_key"`：`x-api-key: <secret>` + `anthropic-version: 2023-06-01`
  - `authMode == "claude_oauth"`：`Authorization: Bearer <secret>` + `anthropic-beta: oauth-2025-04-20`
  - `authMode == "bearer_token"`：`Authorization: Bearer <secret>`
- **Gemini**：`authMode == "google_oauth"` 使用 `Authorization: Bearer <secret>`；否则使用 `x-goog-api-key: <secret>`，请求 `:streamGenerateContent?alt=sse`。

## 4. 凭据发现与安全红线（`CredentialStore.swift`）

- **应用内置 Keychain (`SecurityKeychainStorage`)**：service 为 `"com.tietiezhi.harness.api-keys"`，使用常规登录钥匙串 API，**禁止设置 `kSecUseDataProtectionKeychain`**，以免 ad-hoc 签名触发 `errSecMissingEntitlement (-34018)`。
- **被动发现 vs 按需解析（防止启动弹窗）**：
  - `discoverCredentials()` 仅检查元数据与掩码预览（`DiscoveredCredential`，不含明文密钥）。
  - 对外部 Keychain 项（如 `"Claude Code-credentials"`），被动发现阶段**严禁传入 `kSecReturnData: true`**，仅通过 `kSecReturnAttributes: true` 探测存在性（`maskedPreview = "Keychain item present"`），避免临时签名构建在启动或打开设置时弹出 `securityd` ACL 授权对话框。
  - 仅在用户发送消息或显式测试时才调用 `resolveSecret(for:)` 于内存读取密钥；UI、SQLite 与日志严禁落盘任何明文密钥。
- **本地 CLI 兼容路径**（可通过注入 `homeDirectory` / `environment` / `keychain` / `externalKeychainReader` 在测试中 100% 隔离）：
  - OpenAI：`~/.codex/auth.json`（`OPENAI_API_KEY` 或 `tokens.access_token`/`id_token`）及 `~/.codex/config.toml` Base URL 提示。
  - Anthropic：Keychain `"Claude Code-credentials"`、`~/.claude/.credentials.json`、`~/.claude/settings.json`（`ANTHROPIC_AUTH_TOKEN` / `ANTHROPIC_API_KEY` / `ANTHROPIC_BASE_URL`）。
  - Gemini：`~/.gemini/oauth_creds.json`（`access_token`）。
  - Magpie：`~/.config/magpie/gateway.json`（监听端口 Base URL 提示，默认 `http://127.0.0.1:3425/v1`）与 `~/.config/magpie/caller-keys.json`（优先选择无模型受限列表的调用密钥，对应 `CredentialSourceKind.magpieLocal`）。
