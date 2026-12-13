import SwiftUI

@main
struct ProcApp: App {
    @StateObject private var model = ProcessModel.shared
    @FocusedValue(\.processSearchAction) private var focusSearch

    var body: some Scene {
        Window("Проц", id: "processes") {
            ProcessWindow(model: model)
                .onOpenURL { url in
                    guard url.absoluteString == "processdesk://review-force-all" else { return }
                    Task { await model.prepareAllFromWidget() }
                }
        }
        .defaultSize(width: 1000, height: 660)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .textEditing) {
                Button("Найти процесс") { focusSearch?() }
                    .keyboardShortcut("f", modifiers: .command)
                    .disabled(focusSearch == nil)
            }
        }
    }
}

private struct ProcessSearchActionKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    fileprivate var processSearchAction: (() -> Void)? {
        get { self[ProcessSearchActionKey.self] }
        set { self[ProcessSearchActionKey.self] = newValue }
    }
}

private enum ProcessScope: String, CaseIterable {
    case all, apps, standalone, exceptions

    var title: String {
        switch self {
        case .all: "Все процессы"
        case .apps: "Приложения"
        case .standalone: "Без приложения"
        case .exceptions: "Исключения"
        }
    }

    var symbol: String {
        switch self {
        case .all: "list.bullet"
        case .apps: "square.grid.2x2"
        case .standalone: "terminal"
        case .exceptions: "shield"
        }
    }

    var heading: String {
        switch self {
        case .all: "Процессы"
        case .standalone: "Отдельные процессы"
        default: title
        }
    }

    @MainActor
    func includes(_ row: ProcessRow, model: ProcessModel) -> Bool {
        switch self {
        case .all: true
        case .apps: row.process.app != nil
        case .standalone: row.process.app == nil
        case .exceptions: model.isExcluded(row.process)
        }
    }
}

struct ProcessWindow: View {
    @ObservedObject var model: ProcessModel
    @Environment(\.controlActiveState) private var windowState
    @Environment(\.colorScheme) private var scheme
    @FocusState private var searchFocused: Bool
    @State private var scope: ProcessScope = .all
    @State private var search = ""
    @State private var showsExclusions = false
    @State private var selection: Set<ProcessIdentity> = []
    @State private var sort = [
        KeyPathComparator(\DisplayRow.name, comparator: .localizedStandard),
        KeyPathComparator(\DisplayRow.pid)
    ]

    private var accent: Color { scheme == .dark ? Color(red: 0.74, green: 0.68, blue: 1) : Color(red: 0.36, green: 0.25, blue: 0.70) }

    private var scoped: [ProcessRow] {
        model.rows.filter { scope.includes($0, model: model) }
    }

    private var visible: [DisplayRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return scoped.filter { row in
            guard !query.isEmpty else { return true }
            let process = row.process
            return process.name.localizedStandardContains(query)
                || process.app?.name.localizedStandardContains(query) == true
                || String(process.id.pid).contains(query)
        }
        .map { DisplayRow(row: $0) }
        .sorted(using: sort)
    }

    private var selected: [RunningProcess] {
        visible.map(\.row.process).filter { $0.canStop && selection.contains($0.id) }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(.primary.opacity(0.09))
                .frame(width: 1)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                header
                Divider()
                processTable
                Divider()
                if let report = model.report {
                    reportBar(report)
                    Divider()
                }
                footer
            }
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .frame(minWidth: 810, minHeight: 515)
        .tint(accent)
        .focusedSceneValue(\.processSearchAction, { searchFocused = true })
        .onChange(of: search) { selection = [] }
        .onChange(of: scope) { selection = [] }
        .onChange(of: model.rows.map(\.id)) { _, identities in
            selection.formIntersection(identities)
        }
        .sheet(isPresented: $showsExclusions) {
            ExclusionsView(model: model)
        }
        .sheet(item: $model.plan) { plan in
            StopReview(plan: plan) { model.plan = nil } proceed: {
                model.plan = nil
                Task { await model.execute(plan.targets, mode: plan.mode) }
            }
        }
        .task(id: windowState) {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(windowState == .inactive ? 5 : 2))
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "cpu")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .foregroundStyle(accent)
                    .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("Проц").font(.system(size: 26, weight: .bold)).tracking(-1.3)
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 23)

            VStack(spacing: 3) {
                ForEach(ProcessScope.allCases, id: \.self) { item in
                    Button {
                        scope = item
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 18)
                                .accessibilityHidden(true)
                            Text(item.title).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 13, weight: scope == item ? .semibold : .regular))
                        .padding(.horizontal, 9)
                        .frame(height: 35)
                        .background(accent.opacity(scope == item ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(scope == item ? accent : .secondary)
                    .accessibilityAddTraits(scope == item ? .isSelected : [])
                }
            }
            Spacer(minLength: 24)
            CPUPanel(samples: model.cpuHistory, current: model.currentCPU, accent: accent)
        }
        .padding(16)
        .frame(width: 205)
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(scope.heading)
                    .font(.system(size: 28, weight: .semibold))
                    .tracking(-0.9)
                    .accessibilityAddTraits(.isHeader)
                Text(model.hasSnapshot ? "В списке: \(visible.count)" : "Читаем список процессов…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 12)
            if scope == .exceptions && !model.exclusions.isEmpty {
                Button("Управлять…") { showsExclusions = true }
            }
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Имя или PID", text: $search)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .accessibilityLabel("Поиск процессов")
                    .onExitCommand { search = "" }
                if !search.isEmpty {
                    Button("Очистить поиск", systemImage: "xmark.circle.fill") { search = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(width: 185, height: 32)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(searchFocused ? accent : .primary.opacity(0.1)) }
            actions
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 19)
    }

    private var processTable: some View {
        Table(visible, selection: $selection, sortOrder: $sort) {
            TableColumn("Процесс", value: \.name) { item in
                HStack(spacing: 8) {
                    if let icon = item.row.appIcon {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: "terminal")
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)
                    }
                    Text(item.name)
                        .lineLimit(1)
                        .fontWeight(.medium)
                    if model.isExcluded(item.row.process) {
                        Image(systemName: "shield")
                            .imageScale(.small)
                            .foregroundStyle(.secondary)
                            .help("Исключён из массового завершения")
                            .accessibilityLabel("Исключён из массового завершения")
                    }
                    if !item.row.process.canStop {
                        Image(systemName: "lock")
                            .imageScale(.small)
                            .foregroundStyle(.secondary)
                            .help("Только просмотр")
                            .accessibilityLabel("Только просмотр")
                    }
                }
                .help(item.row.process.path ?? "Путь недоступен")
            }
            .width(min: 170, ideal: 270)

            TableColumn("Приложение", value: \.appName) { item in
                Text(item.appName.isEmpty ? "—" : item.appName)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 96, ideal: 140)

            TableColumn("PID", value: \.pid) { item in
                Text(String(item.pid)).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 46, ideal: 58)

            TableColumn("CPU", value: \.cpu) { item in
                Text(item.row.cpuPercent.map(formatCPU) ?? "—")
                    .monospacedDigit()
            }
            .width(min: 56, ideal: 68)
        }
        .environment(\.defaultMinListRowHeight, 33)
        .contextMenu(forSelectionType: ProcessIdentity.self) { ids in
            let targets = visible.map(\.row.process).filter { $0.canStop && ids.contains($0.id) }
            if !targets.isEmpty {
                Button("Завершить") { Task { await model.execute(targets, mode: .normal) } }
                    .disabled(model.running)
                Button("Завершить принудительно…") { model.prepare(targets, mode: .force) }
                    .disabled(model.running)
                exclusionActions(for: targets)
            }
        }
        .overlay {
            if visible.isEmpty {
                if model.hasSnapshot {
                    ContentUnavailableView(
                        emptyTitle,
                        systemImage: !search.isEmpty ? "magnifyingglass" : scope.symbol,
                        description: scope == .exceptions && search.isEmpty && model.exclusions.isEmpty
                            ? Text("Добавьте процесс через меню «Действия».") : nil
                    )
                    .allowsHitTesting(false)
                } else {
                    ProgressView().controlSize(.small).accessibilityLabel("Читаем список процессов")
                }
            }
        }
    }

    private var emptyTitle: String {
        if !search.isEmpty { return "Ничего не найдено" }
        return scope == .exceptions ? "Нет активных исключений" : "Нет процессов"
    }

    private var actions: some View {
        Menu {
            Button("Принудительно завершить выбранные…") {
                model.prepare(selected, mode: .force)
            }
            .disabled(selected.isEmpty || model.running)
            Button("Принудительно завершить все…") {
                model.prepare(model.bulkTargets, mode: .force)
            }
            .disabled(model.bulkTargets.isEmpty || model.running)
            Divider()
            exclusionActions(for: selected)
            Divider()
            Button("Обновить список") { Task { await model.refresh() } }
                .keyboardShortcut("r", modifiers: .command)
        } label: {
            Label("Действия", systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
                .frame(width: 30, height: 32)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Действия с процессами")
    }

    @ViewBuilder
    private func exclusionActions(for targets: [RunningProcess]) -> some View {
        Button("Исключить из массового завершения") { model.setExclusion(true, for: targets) }
            .disabled(model.running || !targets.contains { !model.isExcluded($0) })
        Button("Снять исключение") { model.setExclusion(false, for: targets) }
            .disabled(model.running || !targets.contains(where: model.isExcluded))
    }

    private var footer: some View {
        HStack(spacing: 9) {
            if model.running {
                ProgressView().controlSize(.small)
                Text("Завершаем процессы…")
                    .foregroundStyle(.secondary)
            } else if !selected.isEmpty {
                Text("Выбрано: \(selected.count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Button("Завершить все…") {
                model.prepare(model.bulkTargets, mode: .normal)
            }
            .help("Проверить цели во всём списке с учётом исключений")
            .disabled(model.bulkTargets.isEmpty || model.running)
            Button("Завершить выбранные") {
                let targets = selected
                Task { await model.execute(targets, mode: .normal) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(selected.isEmpty || model.running)
        }
        .font(.callout)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func reportBar(_ report: StopReport) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: report.remaining.isEmpty ? "checkmark.circle.fill" : "info.circle")
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Завершилось: \(report.exited) · Осталось: \(report.remaining.count)")
                    .font(.callout.weight(.semibold))
                if !report.relaunched.isEmpty {
                    Text("Новые экземпляры: \(report.relaunched.joined(separator: ", "))")
                        .lineLimit(2)
                }
                if !report.details.isEmpty {
                    Text(report.details.joined(separator: " · "))
                        .lineLimit(2)
                        .help(report.details.joined(separator: "\n"))
                }
            }
            Spacer()
            if report.mode == .normal && !report.remaining.isEmpty {
                Button("Завершить оставшиеся…") {
                    model.prepare(report.remaining, mode: .force)
                }
                .disabled(model.running)
            }
            Button("Закрыть отчёт", systemImage: "xmark") { model.dismissReport() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .font(.caption)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(accent.opacity(0.08))
    }
}

private func formatCPU(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1))) + " %"
}

private struct CPUPanel: View {
    let samples: [Double]
    let current: Double?
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("CPU процессов", systemImage: "waveform")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .help("Суммарная загрузка процессов в списке. 100 % соответствует одному ядру.")
            Text(current.map(formatCPU) ?? "—")
                .font(.system(size: 27, weight: .semibold))
                .tracking(-0.7)
                .monospacedDigit()
            Canvas { context, size in
                guard samples.count > 1 else {
                    let baseline = Path { path in
                        path.move(to: CGPoint(x: 0, y: size.height - 1))
                        path.addLine(to: CGPoint(x: size.width, y: size.height - 1))
                    }
                    context.stroke(baseline, with: .color(accent.opacity(0.22)), lineWidth: 1)
                    return
                }
                let scale = max(samples.max() ?? 0, 10)
                let step = size.width / 29
                let points = samples.enumerated().map { index, value in
                    CGPoint(x: size.width - step * Double(samples.count - 1 - index),
                            y: size.height - 2 - (size.height - 6) * value / scale)
                }
                var line = Path()
                line.addLines(points)
                if let first = points.first, let last = points.last {
                    var area = line
                    area.addLine(to: CGPoint(x: last.x, y: size.height))
                    area.addLine(to: CGPoint(x: first.x, y: size.height))
                    area.closeSubpath()
                    context.fill(area, with: .linearGradient(
                        Gradient(colors: [accent.opacity(0.28), accent.opacity(0.01)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
                    ))
                }
                context.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 33)
            .accessibilityHidden(true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(accent.opacity(0.12)) }
    }
}

private struct DisplayRow: Identifiable {
    let row: ProcessRow
    var id: ProcessIdentity { row.id }
    var name: String { row.process.name }
    var appName: String { row.process.app?.name ?? "" }
    var pid: Int32 { id.pid }
    var cpu: Double { row.cpuPercent ?? -1 }
}

private struct ExclusionsView: View {
    @ObservedObject var model: ProcessModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Сохранённые исключения").font(.title2.weight(.semibold))
            if model.exclusions.isEmpty {
                ContentUnavailableView("Нет исключений", systemImage: "shield")
                    .frame(height: 180)
            } else {
                List(model.exclusions.sorted(), id: \.self) { key in
                    let matched = model.rows.first { $0.process.exclusionKey == key }?.process
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(matched?.app?.name ?? matched?.name ?? key)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if matched != nil {
                                Text(key)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        .help(key)
                        Spacer()
                        Button("Снять исключение") { model.removeExclusion(key) }
                            .disabled(model.running)
                    }
                    .padding(.vertical, 3)
                }
                .frame(height: 210)
            }
            HStack {
                Spacer()
                Button("Готово") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 465)
    }
}

private struct StopReview: View {
    let plan: StopPlan
    let cancel: () -> Void
    let proceed: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(plan.mode == .force ? "Завершить принудительно?" : "Подтвердите завершение",
                  systemImage: plan.mode == .force ? "exclamationmark.triangle" : "stop.circle")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(plan.mode == .force
                 ? "Несохранённые изменения в этих процессах могут быть потеряны."
                 : "Приложения могут попросить сохранить изменения перед выходом.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(plan.targets.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { target in
                HStack {
                    Text(target.name)
                    Spacer()
                    Text(String(target.id.pid)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.1)) }
            .frame(height: 235)
            HStack {
                Text("Процессов: \(plan.targets.count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Отмена", action: cancel).keyboardShortcut(.cancelAction)
                Button("Завершить", role: plan.mode == .force ? .destructive : nil, action: proceed)
                    .buttonStyle(.borderedProminent)
                    .tint(plan.mode == .force ? .red : nil)
            }
        }
        .padding(22)
        .frame(width: 485)
    }
}
