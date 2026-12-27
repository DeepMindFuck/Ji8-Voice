import Cocoa
import SwiftUI

@main
@MainActor
final class Ji8VoiceMain {
    private static var appDelegate: AppDelegate?

    static func main() {
        // Configure host identity BEFORE any VoiceCore singleton initializes.
        VoiceHostConfig.configure(.standaloneDefault())

        let app = NSApplication.shared
        let delegate = AppDelegate()
        appDelegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private let coordinator = DictationCoordinator()
    private let settings = TriggerSettings.shared
    private let permissions = PermissionManager.shared
    private let appState = VoiceAppState.shared
    private let memoryStore = VoiceMemoryStore.shared
    private let statsStore = VoiceStatsStore.shared

    private var orbTimer: Timer?
    private var orbPhase: CGFloat = 0.0
    private var smoothedLevel: CGFloat = 0.0
    private var orbTickCount: Int = 0
    private var isOrbActive: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        terminateDuplicateInstances()
        Ji8VoiceLog.write("app.launch name=Ji8Voice version=\(Ji8VoiceLog.appVersionLabel) build=\(Ji8VoiceLog.appBuildNumber)")
        setupMainMenu()
        setupStatusBar()

        coordinator.onRequestOpenSettings = { [weak self] tab in
            self?.openSettings(tab: tab)
        }
        coordinator.onStateChanged = { [weak self] in
            self?.rebuildMenu()
        }
        coordinator.onDictationActivityChanged = { [weak self] active in
            self?.setMenuBarOrbActive(active)
        }
        memoryStore.onMemoryChanged = { [weak self] in
            self?.rebuildMenu()
        }
        permissions.onPermissionsChanged = { [weak self] in
            self?.rebuildMenu()
        }
        coordinator.start()
        statsStore.refresh()
        rebuildMenu()

        if !permissions.allRequiredPermissionsGranted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.openSettings(tab: .permissionsAndMemory)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        orbTimer?.invalidate()
        orbTimer = nil
        coordinator.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(tab: .triggers)
        return true
    }

    private func terminateDuplicateInstances() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where running.processIdentifier != currentPID {
            running.terminate()
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 Ji8语音", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.statusItem = item
        updateStatusBarIcon()
    }

    func updateStatusBarIcon() {
        guard let button = statusItem?.button else { return }
        button.image = SiriOrbRenderer.renderMenuBarIcon(
            style: settings.menuBarIconStyle,
            phase: isOrbActive ? orbPhase : 0.0,
            level: isOrbActive ? smoothedLevel : 0.0,
            isActive: isOrbActive
        )
        button.imagePosition = .imageOnly
        button.toolTip = "Ji8语音"
    }

    private func setMenuBarOrbActive(_ active: Bool) {
        isOrbActive = active
        if active {
            if orbTimer == nil {
                orbPhase = 0.0
                smoothedLevel = 0.16
                orbTickCount = 0
                OrbAnimationState.shared.phase = 0.0
                OrbAnimationState.shared.smoothLevel = 0.16
                let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                    Task { @MainActor in
                        self?.tickOrbAnimation()
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                orbTimer = timer
            }
            updateStatusBarIcon()
        } else {
            orbTimer?.invalidate()
            orbTimer = nil
            smoothedLevel = 0.0
            orbPhase = 0.0
            orbTickCount = 0
            OrbAnimationState.shared.phase = 0.0
            OrbAnimationState.shared.smoothLevel = 0.0
            updateStatusBarIcon()
        }
    }

    private func tickOrbAnimation() {
        guard isOrbActive else { return }
        let target: CGFloat = (appState.phase == .listening)
            ? CGFloat(appState.audioLevel)
            : 0.22
        let alpha: CGFloat = target > smoothedLevel ? 0.32 : 0.16
        smoothedLevel += (target - smoothedLevel) * alpha

        let omega = 0.052 + smoothedLevel * 0.125
        orbPhase += omega
        if orbPhase > 10000.0 {
            orbPhase = orbPhase.truncatingRemainder(dividingBy: .pi * 2.0)
        }

        OrbAnimationState.shared.phase = orbPhase
        OrbAnimationState.shared.smoothLevel = smoothedLevel

        orbTickCount += 1
        if orbTickCount % 2 == 0 {
            updateStatusBarIcon()
        }
    }

    func rebuildMenu() {
        let menu = NSMenu()

        let header = NSMenuItem(title: "Ji8语音 v\(Ji8VoiceLog.appVersionLabel) · 纯本地离线", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let stats = statsStore.summary
        let statsItem = NSMenuItem(
            title: "语音统计：今日 \(stats.todayChars) 字 · 累计 \(stats.totalChars) 字",
            action: nil,
            keyEquivalent: ""
        )
        statsItem.isEnabled = false
        statsItem.tag = 9002
        menu.addItem(statsItem)

        if permissions.accessibilityState == .staleSignatureNeedsReadd {
            let staleItem = NSMenuItem(title: "⚠️ 辅助功能需移除重加（覆盖升级后）", action: #selector(openPermissionsTab), keyEquivalent: "")
            staleItem.target = self
            staleItem.tag = 9001
            menu.addItem(staleItem)
        } else if !permissions.allRequiredPermissionsGranted {
            let permItem = NSMenuItem(title: "⚠️ 缺少系统权限（点此修复）", action: #selector(openPermissionsTab), keyEquivalent: "")
            permItem.target = self
            permItem.tag = 9001
            menu.addItem(permItem)
        }

        if permissions.peerAppRunning {
            let peerItem = NSMenuItem(
                title: "ℹ️ 检测到「\(VoiceHostConfig.current.peerDisplayName)」正在运行（注意避免热键重复）",
                action: #selector(openPermissionsTab),
                keyEquivalent: ""
            )
            peerItem.target = self
            peerItem.tag = 9003
            menu.addItem(peerItem)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置...", action: #selector(openTriggersTab), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let launchItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = settings.launchAtLogin ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 Ji8语音", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.delegate = self
        statusItem?.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        permissions.refresh()
        memoryStore.loadMemoryFromDisk()
        statsStore.refresh()
        if let statsItem = menu.item(withTag: 9002) {
            let s = statsStore.summary
            statsItem.title = "语音统计：今日 \(s.todayChars) 字 · 累计 \(s.totalChars) 字"
        }
        if permissions.allRequiredPermissionsGranted, let stale = menu.item(withTag: 9001) {
            menu.removeItem(stale)
        }
        if !permissions.peerAppRunning, let peer = menu.item(withTag: 9003) {
            menu.removeItem(peer)
        }
    }

    @objc private func openTriggersTab() {
        openSettings(tab: .triggers)
    }

    @objc private func openPermissionsTab() {
        openSettings(tab: .permissionsAndMemory)
    }

    @objc private func toggleLaunchAtLogin() {
        settings.launchAtLogin.toggle()
        rebuildMenu()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    func openSettings(tab: VoiceSettingsTab) {
        settings.selectedTab = tab
        statsStore.refresh()

        if settingsWindow == nil {
            let view = SettingsView(
                onIconStyleChanged: { [weak self] in
                    self?.updateStatusBarIcon()
                },
                onRetryEventTap: { [weak self] in
                    self?.coordinator.retryEventTap()
                }
            )
            let hosting = NSHostingView(rootView: view)
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: SettingsView.windowWidth, height: SettingsView.windowHeight),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "Ji8语音 设置"
            win.contentView = hosting
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.center()
            settingsWindow = win
        }

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win === settingsWindow {
            settings.isRecordingKeyboard = false
            settings.isRecordingMouse = false
            win.delegate = nil
            win.contentView = nil
            settingsWindow = nil
            rebuildMenu()
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
