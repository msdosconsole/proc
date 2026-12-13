import AppIntents
import Foundation

struct CloseAllIntent: AppIntent {
    static let title: LocalizedStringResource = "Закрыть все процессы"
    static let description = IntentDescription("Штатно завершает доступные процессы с учётом исключений.")
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @available(macOS 26, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @available(macOS 27, *)
    static var allowedExecutionTargets: ExecutionTargets { .main }

    @MainActor
    func perform() async throws -> IntentResultContainer<Never, Never, Never, Never> {
        #if PROCESSDESK_APP
        return try await perform(using: ProcessModel.shared)
        #else
        throw WidgetCommandError.appUnavailable
        #endif
    }

    #if PROCESSDESK_APP
    @MainActor
    func perform(using model: ProcessModel) async throws -> IntentResultContainer<Never, Never, Never, Never> {
        try await model.closeAllFromWidget()
        return .result()
    }
    #endif
}

enum WidgetCommandError: LocalizedError {
    case appUnavailable
    case busy

    var errorDescription: String? {
        switch self {
        case .appUnavailable: "Откройте «Проц» и повторите действие."
        case .busy: "В «Проц» уже открыто подтверждение или выполняется завершение."
        }
    }
}
