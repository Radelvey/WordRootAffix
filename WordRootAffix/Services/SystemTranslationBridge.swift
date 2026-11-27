import Foundation
import SwiftUI
import Observation
import Translation

/// 把 SwiftUI 的 `.translationTask` 桥接成普通的 async 调用。
/// ContentView 里挂着 `.translationTask(bridge.configuration) { await bridge.run(session:) }`，
/// 有请求时触发它，由它在闭包里依次完成翻译。
@MainActor
@Observable
final class SystemTranslationBridge {

    final class Request {
        let id = UUID()
        let text: String
        private var continuation: CheckedContinuation<String, Error>?

        init(text: String, continuation: CheckedContinuation<String, Error>) {
            self.text = text
            self.continuation = continuation
        }

        var isFinished: Bool { continuation == nil }

        func finish(_ result: Result<String, Error>) {
            guard let c = continuation else { return }
            continuation = nil
            c.resume(with: result)
        }
    }

    var configuration: TranslationSession.Configuration?

    @ObservationIgnored private var pending: [Request] = []
    @ObservationIgnored private var isProcessing = false

    func translate(_ text: String, target: String) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            let request = Request(text: text, continuation: continuation)
            pending.append(request)
            scheduleTimeout(for: request)
            trigger(target: target)
        }
    }

    /// 由 `.translationTask` 的闭包调用
    func run(session: TranslationSession) async {
        isProcessing = true
        defer { isProcessing = false }

        while !pending.isEmpty {
            let request = pending.removeFirst()
            if request.isFinished { continue }
            do {
                let response = try await session.translate(request.text)
                request.finish(.success(response.targetText))
            } catch is CancellationError {
                if !request.isFinished { pending.insert(request, at: 0) }
                return
            } catch {
                if Task.isCancelled {
                    if !request.isFinished { pending.insert(request, at: 0) }
                    return
                }
                request.finish(.failure(AppTranslationError.system(error.localizedDescription)))
            }
        }
    }

    private func trigger(target: String) {
        let targetLanguage = Locale.Language(identifier: target)
        if configuration == nil || configuration?.target != targetLanguage {
            configuration = TranslationSession.Configuration(
                source: Locale.Language(identifier: "en"),
                target: targetLanguage
            )
        } else if !isProcessing {
            configuration?.invalidate()
        }
    }

    private func scheduleTimeout(for request: Request) {
        Task { [weak self] in
            // 首次使用时用户可能要下载语言包，所以给得宽松一些
            try? await Task.sleep(for: .seconds(90))
            guard let self else { return }
            if !request.isFinished {
                self.pending.removeAll { $0.id == request.id }
                request.finish(.failure(AppTranslationError.timeout))
            }
        }
    }
}
