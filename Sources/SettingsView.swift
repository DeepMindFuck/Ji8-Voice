import SwiftUI
import AppKit
import Combine

@MainActor
final class SettingsUIState: ObservableObject {
    static let shared = SettingsUIState()
    @Published var showMemoryPopover: Bool = false
}

/// Pure Apple-native macOS Settings UI following macOS HIG.
struct SettingsView: View {
    @ObservedObject var settings = TriggerSettings.shared
    @ObservedObject var permissions = PermissionManager.shared
    @ObservedObject var memoryStore = VoiceMemoryStore.shared
    @ObservedObject var statsStore = VoiceStatsStore.shared
    @ObservedObject private var uiState = SettingsUIState.shared

    var onIconStyleChanged: () -> Void
    var onRetryEventTap: () -> Void

    static let windowWidth: CGFloat = 508
    static let windowHeight: CGFloat = 592

    private let quickKeyboardPresets: [KeyboardPreset] = [
        .dictationF5, .rightOption, .fnKey, .rightCommand
    ]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if permissions.peerAppRunning {
                peerRunningBanner
                Divider()
            }

            Form {
                switch settings.selectedTab {
                case .triggers:
                    triggersTabContent
                case .permissionsAndMemory:
                    permissionsAndMemoryTabContent
                }
            }
            .formStyle(.grouped)

            Divider()
            footerBar
        }
        .frame(width: Self.windowWidth, height: Self.windowHeight)
        .onAppear {
            permissions.startLiveMonitoring()
            memoryStore.refreshSyncBackendStatus()
            statsStore.refresh()
        }
        .onDisappear {
            permissions.stopLiveMonitoring()
            settings.isRecordingKeyboard = false
            settings.isRecordingMouse = false
        }
    }

    private var peerRunningBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(.orange)
            Text("检测到「\(VoiceHostConfig.current.peerDisplayName)」正在运行。若同时开启其内置语音，同一热键可能会重复触发，请按需只保留一处启用。")
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.10))
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            if let appIcon = NSApp.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Spacer()

            Picker("", selection: $settings.selectedTab) {
                ForEach(VoiceSettingsTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()

            Spacer()

            Color.clear
                .frame(width: 26, height: 26)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var footerBar: some View {
        HStack {
            Text("Ji8语音 v\(Ji8VoiceLog.appVersionLabel) · Apple Silicon 纯本地离线")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Text("MITNC-1.1")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var triggersTabContent: some View {
        Section("键盘语音触发") {
            Toggle("启用键盘语音", isOn: $settings.keyboardEnabled)
                .toggleStyle(.switch)

            HStack(spacing: 6) {
                ForEach(quickKeyboardPresets) { preset in
                    keyboardPresetPill(preset)
                }

                Spacer(minLength: 4)

                Button(settings.isRecordingKeyboard ? "请按键..." : (settings.keyboardPreset == .custom ? settings.customKeyLabel : "录制")) {
                    settings.isRecordingMouse = false
                    settings.isRecordingKeyboard.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(settings.isRecordingKeyboard ? .red : (settings.keyboardPreset == .custom ? .accentColor : nil))
            }
            .disabled(!settings.keyboardEnabled)

            if settings.hasShiftConflictWarning {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Text("单按 Shift 可能与中文输入法的中英切换键冲突，建议优先使用右 ⌥ 或 F5。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Text("触发方式")
                Spacer()
                Picker("", selection: $settings.keyboardActionMode) {
                    ForEach(KeyboardActionMode.allCases) { mode in
                        Text(mode.shortTitle).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            .disabled(!settings.keyboardEnabled)
        }

        Section("鼠标侧键触发") {
            Toggle("启用鼠标侧键", isOn: $settings.mouseEnabled)
                .toggleStyle(.switch)

            HStack(spacing: 6) {
                presetPill(
                    title: "罗技中键",
                    selected: settings.mouseButtonNumber == 2 && !settings.isRecordingMouse
                ) {
                    settings.isRecordingMouse = false
                    settings.mouseButtonNumber = 2
                    settings.mouseEnabled = true
                }

                presetPill(
                    title: "后退键 4",
                    selected: settings.mouseButtonNumber == 3 && !settings.isRecordingMouse
                ) {
                    settings.isRecordingMouse = false
                    settings.mouseButtonNumber = 3
                    settings.mouseEnabled = true
                }

                Spacer(minLength: 4)

                Button(mouseRecordButtonTitle) {
                    settings.isRecordingKeyboard = false
                    settings.isRecordingMouse.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(settings.isRecordingMouse ? .red : ((settings.mouseButtonNumber != 2 && settings.mouseButtonNumber != 3) ? .accentColor : nil))
            }
            .disabled(!settings.mouseEnabled)

            HStack {
                Text("短按行为")
                Spacer()
                Picker("", selection: $settings.mouseShortPressAction) {
                    ForEach(MouseShortPressAction.allCases) { action in
                        Text(action.shortTitle).tag(action)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            .disabled(!settings.mouseEnabled)
        }

        Section("灵敏度与上屏行为") {
            HStack(spacing: 12) {
                Text("长按阈值")
                Slider(value: $settings.holdThreshold, in: 0.15...0.50, step: 0.05)
                Text(String(format: "%.2f 秒", settings.holdThreshold))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 50, alignment: .trailing)
            }

            Toggle("粘贴上屏后自动还原原剪贴板内容", isOn: $settings.restoreClipboardAfterPaste)
                .toggleStyle(.switch)
        }
    }

    @ViewBuilder
    private var permissionsAndMemoryTabContent: some View {
        Section {
            compactVoiceStatsBar
        } header: {
            HStack {
                Text("语音输入统计")
                Spacer()
                Text(memoryStore.iCloudSyncActive ? "与\(VoiceHostConfig.current.peerDisplayName) iCloud 互通" : "本机共享统计")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }

        Section("系统权限（一次性配齐 · 纯本地离线）") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("辅助功能", systemImage: "hand.raised")
                    Spacer()
                    switch permissions.accessibilityState {
                    case .granted:
                        statusBadge("已就绪", color: .green)
                    case .staleSignatureNeedsReadd:
                        Button("前往重置") {
                            permissions.openAccessibilitySettingsForReadd()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .tint(.orange)

                        Button("重新检测") {
                            onRetryEventTap()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    case .notGranted:
                        Button("在访达中显示") {
                            permissions.revealAppInFinder()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("前往授权") {
                            permissions.requestAccessibility()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                if permissions.accessibilityState == .staleSignatureNeedsReadd {
                    Text("检测到覆盖升级后系统签名变更（虽已勾选但监听被拦）：请在「系统设置 → 辅助功能」中先选中本应用点「−」移除，再点「＋」重新添加后点“重新检测”。")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Label("麦克风", systemImage: "mic")
                Spacer()
                if permissions.microphoneGranted {
                    statusBadge("已就绪", color: .green)
                } else {
                    Button("请求授权") {
                        permissions.requestMicrophone()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            HStack {
                Label("离线语音识别与听写", systemImage: "waveform")
                Spacer()
                if !permissions.speechGranted {
                    Button("请求授权") {
                        permissions.requestSpeechRecognition()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else if !permissions.dictationAvailable {
                    Button("开启本地听写") {
                        permissions.openKeyboardSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(.orange)
                } else {
                    statusBadge("已就绪（离线）", color: .green)
                }
            }
        }

        Section("自动记忆与跨设备同步") {
            HStack {
                Label(
                    memoryStore.iCloudSyncActive ? "自动记忆（iCloud 已同步）" : "自动记忆（本机）",
                    systemImage: memoryStore.iCloudSyncActive ? "icloud" : "brain"
                )
                Spacer()
                Button("已记住 \(memoryStore.corrections.count) 词") {
                    memoryStore.loadMemoryFromDisk()
                    uiState.showMemoryPopover.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .popover(isPresented: $uiState.showMemoryPopover, arrowEdge: .trailing) {
                    memoryPopoverContent
                }
            }
        }

        Section("通用") {
            HStack {
                Text("菜单栏图标")
                Spacer()
                Picker("", selection: $settings.menuBarIconStyle) {
                    ForEach(MenuBarIconStyle.allCases) { style in
                        Text(style.shortTitle).tag(style)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .onChange(of: settings.menuBarIconStyle) { _, _ in
                    onIconStyleChanged()
                }
            }

            HStack {
                Toggle("开机自动启动", isOn: $settings.launchAtLogin)
                    .toggleStyle(.switch)
                if permissions.loginItemStatus == .requiresApproval {
                    Button("去批准") {
                        permissions.openLoginItemsSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var compactVoiceStatsBar: some View {
        let s = statsStore.summary
        return HStack(spacing: 0) {
            statCell(title: "今日语音", value: formatCount(s.todayChars), unit: "字")
            Divider().frame(height: 28)
            statCell(title: "累计语音", value: formatCount(s.totalChars), unit: "字")
            Divider().frame(height: 28)
            statCell(title: "连续打卡", value: "\(s.currentStreakDays)", unit: "天")
        }
        .padding(.vertical, 2)
    }

    private func statCell(title: String, value: String, unit: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(unit)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func formatCount(_ count: Int) -> String {
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000.0)
        }
        return "\(count)"
    }

    private var memoryPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("自动记住的纠错词")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if !memoryStore.corrections.isEmpty {
                    Button("全部清空") {
                        memoryStore.clearAllCorrections()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                }
            }

            Divider()

            if memoryStore.corrections.isEmpty {
                Text("上屏后手动改掉错词时会自动记住，\n并通过 iCloud 同步到您的所有 Mac。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(memoryStore.corrections) { item in
                            HStack(spacing: 8) {
                                Text("\(item.wrong) → \(item.right)")
                                    .font(.system(size: 12.5))
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    memoryStore.forgetCorrection(item)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("忘掉此条记忆")
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .frame(maxHeight: 210)
            }
        }
        .padding(14)
        .frame(width: 268)
    }

    private func keyboardPresetPill(_ preset: KeyboardPreset) -> some View {
        let selected = (settings.keyboardPreset == preset && !settings.isRecordingKeyboard)
        return Button {
            settings.isRecordingKeyboard = false
            settings.keyboardPreset = preset
            settings.keyboardEnabled = true
        } label: {
            HStack(spacing: 4) {
                if preset == .dictationF5 {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 10.5))
                    Text("F5")
                } else if preset == .fnKey {
                    Image(systemName: "globe")
                        .font(.system(size: 10.5))
                    Text("Fn")
                } else {
                    Text(preset.shortTitle)
                }
            }
            .font(.system(size: 12, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(
                Capsule(style: .continuous)
                    .fill(selected ? Color.accentColor : Color.primary.opacity(0.07))
            )
            .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private var mouseRecordButtonTitle: String {
        if settings.isRecordingMouse {
            return "请按侧键..."
        }
        if settings.mouseButtonNumber != 2 && settings.mouseButtonNumber != 3 {
            return KeyCodeFormatter.mouseButtonName(settings.mouseButtonNumber)
        }
        return "录制"
    }

    private func presetPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.07))
                )
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func statusBadge(_ text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
            Text(text)
                .font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(color)
    }
}
