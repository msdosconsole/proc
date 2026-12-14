import AppIntents
import SwiftUI
import WidgetKit

struct ProcessWidgetEntry: TimelineEntry {
    let date: Date
}

struct ProcessWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProcessWidgetEntry {
        ProcessWidgetEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (ProcessWidgetEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ProcessWidgetEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}

struct ProcessWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family

    private var accent: Color {
        scheme == .dark ? Color(red: 0.78, green: 0.72, blue: 1) : Color(red: 0.36, green: 0.25, blue: 0.70)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("Proc", systemImage: "cpu")
                .font(.system(size: 21, weight: .semibold))
                .widgetAccentable()
            Spacer(minLength: 1)
            if family == .systemMedium {
                HStack(spacing: 8) { closeAll; forceReview }
            } else {
                closeAll
                forceReview
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [accent.opacity(0.17), Color(nsColor: .windowBackgroundColor)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }

    private var closeAll: some View {
        Group {
            if WidgetSigning.supportsDirectQuit {
                Button(intent: CloseAllIntent()) {
                    quitLabel("Quit All")
                }
            } else {
                Link(destination: WidgetReview.quitAll.url) {
                    quitLabel("Quit All…")
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(accent)
        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
    }

    private func quitLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 27)
    }

    private var forceReview: some View {
        Link(destination: WidgetReview.forceQuitAll.url) {
            Text("Force Quit…")
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 25)
        }
        .foregroundStyle(.primary)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
    }
}

@main
struct ProcessDeskWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetReview.widgetKind, provider: ProcessWidgetProvider()) { _ in
            ProcessWidgetView()
        }
        .configurationDisplayName("Proc")
        .description("Quit processes from your desktop.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
