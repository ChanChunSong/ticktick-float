import SwiftUI
import AppKit

enum WidgetTheme: String, CaseIterable, Identifiable {
    case system = "System"
    case dark = "Dark"
    case light = "Light"
    case warm = "Warm"
    case midnight = "Midnight"
    case custom = "Custom"

    var id: String { rawValue }
}

@MainActor
final class TodayViewModel: ObservableObject {
    @Published var tasks: [TickTickTask] = []
    @Published var projectNames: [String: String] = [:]
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var lastUpdated: Date?
    @Published var isPinnedOnTop = true
    @Published var showSettings = false
    @AppStorage("ticktick_api_token") var apiToken: String = ""
    @AppStorage("ticktick_theme") var themeRaw: String = WidgetTheme.system.rawValue
    @AppStorage("ticktick_custom_r") var customRed: Double = 0.15
    @AppStorage("ticktick_custom_g") var customGreen: Double = 0.18
    @AppStorage("ticktick_custom_b") var customBlue: Double = 0.25
    @AppStorage("ticktick_custom_opacity") var customOpacity: Double = 0.90

    var theme: WidgetTheme {
        get { WidgetTheme(rawValue: themeRaw) ?? .system }
        set { themeRaw = newValue.rawValue }
    }

    var customColor: Color {
        get { Color(red: customRed, green: customGreen, blue: customBlue) }
        set {
            if let nsColor = NSColor(newValue).usingColorSpace(.sRGB) {
                customRed = Double(nsColor.redComponent)
                customGreen = Double(nsColor.greenComponent)
                customBlue = Double(nsColor.blueComponent)
            }
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch theme {
        case .system: return nil
        case .dark, .midnight: return .dark
        case .light, .warm: return .light
        case .custom:
            let luminance = 0.299 * customRed + 0.587 * customGreen + 0.114 * customBlue
            return luminance > 0.55 ? .light : .dark
        }
    }

    @ViewBuilder
    var backgroundView: some View {
        switch theme {
        case .system:
            Rectangle().fill(.ultraThinMaterial)
        case .dark:
            Color.black.opacity(0.78)
        case .light:
            Color.white.opacity(0.9)
        case .warm:
            Color(red: 0.98, green: 0.96, blue: 0.91).opacity(0.95)
        case .midnight:
            Color(red: 0.08, green: 0.11, blue: 0.18).opacity(0.92)
        case .custom:
            customColor.opacity(customOpacity)
        }
    }

    private let client = TickTickClient()
    private var timer: Timer?

    init() {
        startAutoRefresh()
    }

    func startAutoRefresh() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        guard !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = nil
            tasks = []
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let result = try await client.fetchTodayTasks(token: apiToken)
            tasks = result.tasks
            projectNames = result.projectNames
            errorMessage = nil
            lastUpdated = Date()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func complete(_ task: TickTickTask) async {
        let original = tasks
        tasks.removeAll { $0.id == task.id }

        do {
            try await client.completeTask(projectId: task.projectId, taskId: task.id, token: apiToken)
        } catch {
            tasks = original
            errorMessage = error.localizedDescription
        }
    }

    func openTickTickApp() {
        let bundleID = "com.TickTick.task.mac"
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config)
        } else if let fallbackURL = URL(string: "ticktick://") {
            NSWorkspace.shared.open(fallbackURL)
        }
    }
}

struct FloatingWindowAccessor: NSViewRepresentable {
    let isPinned: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            configure(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(nsView.window)
        }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.level = isPinned ? .floating : .normal
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
    }
}

struct ContentView: View {
    @StateObject private var vm = TodayViewModel()
    @State private var tokenDraft = ""

    var body: some View {
        VStack(spacing: 0) {
            headerView
            Divider().opacity(0.4)

            if vm.showSettings || vm.apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                settingsView
            } else {
                taskListView
            }
        }
        .frame(minWidth: 300, minHeight: 220)
        .ignoresSafeArea(.container, edges: .top)
        .background(vm.backgroundView.ignoresSafeArea())
        .preferredColorScheme(vm.preferredColorScheme)
        .background(FloatingWindowAccessor(isPinned: vm.isPinnedOnTop))
        .task {
            tokenDraft = vm.apiToken
            await vm.refresh()
        }
    }

    private var headerView: some View {
        ZStack {
            VStack(alignment: .center, spacing: 1) {
                Text("Today")
                    .font(.headline)
                if let lastUpdated = vm.lastUpdated {
                    Text("Updated \(lastUpdated, style: .time)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                Spacer()

                Button {
                    vm.openTickTickApp()
                } label: {
                    Label("Open", systemImage: "arrow.up.forward.app")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help("Bring TickTick to Front")

                Button {
                    Task { await vm.refresh() }
                } label: {
                    if vm.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.borderless)
                .help("Refresh Tasks")

                Button {
                    vm.isPinnedOnTop.toggle()
                } label: {
                    Image(systemName: vm.isPinnedOnTop ? "pin.fill" : "pin.slash")
                        .foregroundStyle(vm.isPinnedOnTop ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(vm.isPinnedOnTop ? "Pinned on Top" : "Unpinned")

                Button {
                    tokenDraft = vm.apiToken
                    vm.showSettings.toggle()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("API Token Settings")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Theme")
                .font(.subheadline.bold())

            Picker("Theme", selection: $vm.themeRaw) {
                ForEach(WidgetTheme.allCases) { theme in
                    Text(theme.rawValue).tag(theme.rawValue)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()

            if vm.theme == .custom {
                HStack {
                    ColorPicker("Color", selection: Binding(
                        get: { vm.customColor },
                        set: { vm.customColor = $0 }
                    ), supportsOpacity: false)
                    .font(.caption)
                }

                HStack {
                    Text("Opacity")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $vm.customOpacity, in: 0.35...1.0)
                }
            }

            Divider().opacity(0.4)

            Text("TickTick API Token")
                .font(.subheadline.bold())
            Text("Get your token from TickTick Web → Settings → Account → API Token.")
                .font(.caption)
                .foregroundStyle(.secondary)

            SecureField("Paste API Token here...", text: $tokenDraft)
                .textFieldStyle(.roundedBorder)

            HStack {
                if !vm.apiToken.isEmpty {
                    Button("Cancel") {
                        vm.showSettings = false
                    }
                }
                Spacer()
                Button("Save & Sync") {
                    vm.apiToken = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    vm.showSettings = false
                    Task { await vm.refresh() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Spacer()

            Text(appVersionText)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(14)
    }

    private var appVersionText: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "TickTick Float v\(short) (\(build))"
    }

    private var taskListView: some View {
        Group {
            if let error = vm.errorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button("Retry") {
                        Task { await vm.refresh() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else if vm.tasks.isEmpty && !vm.isLoading {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.title)
                        .foregroundStyle(.green)
                    Text("All done for today!")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Open TickTick") {
                        vm.openTickTickApp()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(vm.tasks) { task in
                            TaskRow(
                                task: task,
                                projectName: vm.projectNames[task.projectId],
                                onComplete: {
                                    Task { await vm.complete(task) }
                                },
                                onOpenTickTick: {
                                    vm.openTickTickApp()
                                }
                            )
                        }
                    }
                    .padding(10)
                }
            }
        }
    }
}

struct TaskRow: View {
    let task: TickTickTask
    let projectName: String?
    let onComplete: () -> Void
    let onOpenTickTick: () -> Void

    private var priorityColor: Color {
        switch task.priority ?? 0 {
        case 5: return .red
        case 3: return .orange
        case 1: return .blue
        default: return .secondary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onComplete) {
                Image(systemName: "circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(priorityColor)
                    .padding(.top, 2)
            }
            .buttonStyle(.plain)
            .help("Mark Complete")

            Button(action: onOpenTickTick) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 6) {
                        if let time = task.formattedTime {
                            Text(time)
                                .foregroundStyle(task.isOverdue ? Color.red : Color.secondary)
                        }
                        if let projectName {
                            Text(projectName)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Click to open TickTick")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

@main
struct TickTickFloatApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 320, height: 420)
    }
}
