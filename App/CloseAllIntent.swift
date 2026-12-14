import AppIntents
import Foundation

enum WidgetReview: String {
    case quitAll = "processdesk://review-quit-all"
    case forceQuitAll = "processdesk://review-force-all"

    static let widgetKind = "ProcessDesk.Actions"
    var url: URL { URL(string: rawValue)! }
}

struct CloseAllIntent: AppIntent {
    static let title: LocalizedStringResource = "Quit All Processes"
    static let description = IntentDescription("Quits eligible processes normally, respecting your exclusions.")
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
        case .appUnavailable: String(localized: "Open Proc and try again.")
        case .busy: String(localized: "Proc is already showing a confirmation or quitting processes.")
        }
    }
}
