import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.aiEnabled) private var aiEnabled = false
    @AppStorage(SettingsKey.baseURL) private var baseURL = ""
    @AppStorage(SettingsKey.model) private var model = ""
    @AppStorage(SettingsKey.targetLanguage) private var targetLanguage = "zh-Hans"
    @AppStorage(SettingsKey.fontScale) private var fontScale: Double = 1.0

    @State private var apiKey = ""
    @State private var testing = false
    @State private var testMessage: String?
    @State private var testSucceeded = false

    private var apiReady: Bool {
        aiEnabled && !baseURL.trimmed.isEmpty && !model.trimmed.isEmpty && !apiKey.trimmed.isEmpty
    }

    var body: some View {
        Form {
            Section {
                Toggle("启用 AI 翻译接口", isOn: $aiEnabled)
                Text(apiReady
                     ? "当前翻译来源：API（\(model.trimmed)）。调用失败时会自动回退到系统翻译。"
                     : "当前翻译来源：系统翻译（Translation 框架）。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } header: {
                Text("翻译来源")
            }

            Section {
                TextField("Base URL", text: $baseURL, prompt: Text("例如 https://api.openai.com/v1"))
                SecureField("API Key", text: $apiKey, prompt: Text("sk-…"))
                TextField("模型名", text: $model, prompt: Text("例如 gpt-4o-mini"))

                HStack {
                    Button {
                        Task { await runTest() }
                    } label: {
                        if testing {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("测试中…")
                            }
                        } else {
                            Text("测试连接")
                        }
                    }
                    .disabled(testing)

                    if let message = testMessage {
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(testSucceeded ? Color.green : Color.red)
                            .lineLimit(2)
                    }
                }
            } header: {
                Text("API（OpenAI 兼容）")
            } footer: {
                Text("请求会发送到 {Base URL}/chat/completions。Key 保存在系统钥匙串，不会写入配置文件。")
            }

            Section("翻译成") {
                Picker("目标语言", selection: $targetLanguage) {
                    ForEach(LanguageOption.all) { option in
                        Text(option.displayName).tag(option.code)
                    }
                }
            }

            Section("显示") {
                HStack {
                    Text("文字大小")
                    Slider(value: $fontScale, in: 0.8...2.0, step: 0.05)
                    Text("\(Int((fontScale * 100).rounded()))%")
                        .monospacedDigit()
                        .frame(width: 50, alignment: .trailing)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540)
        .padding(.vertical, 6)
        .onAppear {
            apiKey = KeychainStore.load() ?? ""
        }
        .onChange(of: apiKey) { _, newValue in
            KeychainStore.save(newValue)
        }
    }

    private func runTest() async {
        testing = true
        testMessage = nil
        defer { testing = false }
        let result = await TranslationService.shared.testAPI()
        switch result {
        case .success(let text):
            testSucceeded = true
            testMessage = "连接成功：inspect → \(text)"
        case .failure(let error):
            testSucceeded = false
            testMessage = error.localizedDescription
        }
    }
}
