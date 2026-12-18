import AppKit
import Foundation
import Observation
import ServiceManagement

struct RevisionsModel: Codable, Equatable {
    var telemetry: UInt64 = 0
    var proxies: UInt64 = 0
    var connections: UInt64 = 0
    var rules: UInt64 = 0
    var settings: UInt64 = 0
    var logs: UInt64 = 0
    var status: UInt64 = 0
}

struct TelemetryModel: Codable, Equatable {
    var upload: UInt64 = 0
    var download: UInt64 = 0
    var up_rate: UInt64 = 0
    var down_rate: UInt64 = 0
    var connection_count: Int = 0
    var sampled_epoch_ms: UInt64 = 0
}

struct StatusModel: Codable, Equatable {
    var running_version: String? = nil
    var active_port: UInt16? = nil
    var exit_proxy_configured: Bool = false
    var exit_proxy_enabled: Bool = false
    var system_proxy: Bool = false
    var services: [String] = []
    var data_dir: String = ""
    var notice: String = ""
    var error: Bool = false
    var drift_alert: String? = nil
    var switching: Bool = false
    var quitting: Bool = false

    var isRunning: Bool { running_version != nil }
}

struct TunnelModel: Codable, Equatable {
    var host: String
    var user: String
    var port: UInt16
}

struct ProfileModel: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var yaml: String
    var subscription: String?
    var tunnel: TunnelModel?
}

struct SettingsModel: Codable, Equatable {
    var profiles: [ProfileModel] = []
    var active: String? = nil
    var port: UInt16 = 17890
    var mode: String = "rule"
    var service: String = "Wi-Fi"
    var log_level: String = "warning"
    var delay_url: String = "https://www.gstatic.com/generate_204"
    var delay_timeout_ms: UInt32 = 5000
    var auto_start: Bool = false
    var appearance: String = "system"
    var accent: String = "blue"
    var show_menubar_speed: Bool = false
    var dock_policy: String = "regular"
    var background_mode: String = "none"
    var background_preset: String = "mist_blue"
    var background_image: String? = nil
    var background_blur: Double = 4.0
    var background_scrim: Double = 0.18
    var card_opacity: Double = 0.36

    var activeProfile: ProfileModel? {
        guard let active else { return nil }
        return profiles.first { $0.id == active }
    }
}

struct DelayModel: Codable, Equatable {
    var delay: UInt64
}

struct ProxyModel: Codable, Equatable {
    var type: String = ""
    var all: [String]? = nil
    var now: String = ""
    var history: [DelayModel] = []

    var lastDelay: UInt64? { history.last?.delay }
}

struct ConnectionMetaModel: Codable, Equatable {
    var host: String = ""
    var destinationIP: String = ""
    var network: String = ""
}

struct ConnectionModel: Codable, Equatable, Identifiable {
    var id: String
    var metadata: ConnectionMetaModel
    var upload: UInt64
    var download: UInt64
    var chains: [String]
    var rule: String
}

struct RuleModel: Codable, Equatable, Identifiable {
    var type: String
    var payload: String
    var proxy: String

    var id: String { "\(type)|\(payload)|\(proxy)" }
}

struct StateSnapshotModel: Codable {
    var revisions: RevisionsModel
    var status: StatusModel?
    var telemetry: TelemetryModel?
    var settings: SettingsModel?
    var proxies: [String: ProxyModel]?
    var connections: [ConnectionModel]?
    var rules: [RuleModel]?
    var logs: String?
}

struct TrafficSample: Identifiable, Equatable {
    let id: UInt64
    let timestamp: Date
    let upRate: UInt64
    let downRate: UInt64
}

private final class CallbackBox {
    weak var store: AppStore?
    init(store: AppStore) { self.store = store }
}

private let cStateCallback: GlazeStateCallback = { ctx, jsonPtr in
    guard let ctx, let jsonPtr else { return }
    let json = String(cString: jsonPtr)
    let box = Unmanaged<CallbackBox>.fromOpaque(ctx).takeUnretainedValue()
    Task { @MainActor in
        box.store?.applyRawSnapshot(json)
    }
}

@MainActor
@Observable
final class AppStore {
    var status = StatusModel()
    var telemetry = TelemetryModel()
    var settings = SettingsModel()
    var proxies: [String: ProxyModel] = [:]
    var connections: [ConnectionModel] = []
    var rules: [RuleModel] = []
    var logs: String = ""
    var trafficHistory: [TrafficSample] = []

    var startupError: String? = nil
    var toastMessage: String? = nil
    var toastIsError: Bool = false
    var isSwitching: Bool = false
    var selectedTab: AppTab = .overview
    var isMainWindowVisible: Bool = true
    var launchAtLogin: Bool = false
    var pendingExitProxySheet: Bool = false

    private var revisions = RevisionsModel()
    private var engine: OpaquePointer? = nil
    private var callbackBox: Unmanaged<CallbackBox>? = nil
    private var toastTask: Task<Void, Never>? = nil

    init() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        bootEngine()
    }

    func bootEngine() {
        let box = CallbackBox(store: self)
        let unmanaged = Unmanaged.passRetained(box)
        self.callbackBox = unmanaged

        var errPtr: UnsafeMutablePointer<CChar>? = nil
        let ptr = glaze_engine_create(nil, nil, cStateCallback, unmanaged.toOpaque(), &errPtr)
        if let errPtr {
            let msg = String(cString: errPtr)
            glaze_string_free(errPtr)
            self.startupError = msg
            unmanaged.release()
            self.callbackBox = nil
            return
        }
        self.engine = ptr
        pullSnapshot()
    }

    func pullSnapshot() {
        guard let engine else { return }
        var errPtr: UnsafeMutablePointer<CChar>? = nil
        if let raw = glaze_engine_snapshot(engine, &errPtr) {
            let json = String(cString: raw)
            glaze_string_free(raw)
            applyRawSnapshot(json)
        } else if let errPtr {
            let msg = String(cString: errPtr)
            glaze_string_free(errPtr)
            showToast(msg, isError: true)
        }
    }

    func applyRawSnapshot(_ json: String) {
        guard let data = json.data(using: .utf8),
              let snap = try? JSONDecoder().decode(StateSnapshotModel.self, from: data)
        else { return }

        if let nextStatus = snap.status, snap.revisions.status != revisions.status {
            let prevNotice = status.notice
            let wasRunning = status.isRunning
            status = nextStatus
            revisions.status = snap.revisions.status
            isSwitching = false
            if !status.notice.isEmpty && status.notice != prevNotice {
                showToast(status.notice, isError: status.error)
            }
            if !status.isRunning && wasRunning {
                trafficHistory.removeAll(keepingCapacity: false)
            }
        }

        if let nextTelemetry = snap.telemetry, snap.revisions.telemetry != revisions.telemetry {
            telemetry = nextTelemetry
            revisions.telemetry = snap.revisions.telemetry
            if status.isRunning && telemetry.sampled_epoch_ms > 0 {
                if trafficHistory.last?.id != telemetry.sampled_epoch_ms {
                    trafficHistory.append(
                        TrafficSample(
                            id: telemetry.sampled_epoch_ms,
                            timestamp: Date(timeIntervalSince1970: Double(telemetry.sampled_epoch_ms) / 1000.0),
                            upRate: telemetry.up_rate,
                            downRate: telemetry.down_rate
                        )
                    )
                    if trafficHistory.count > 130 {
                        trafficHistory.removeFirst(trafficHistory.count - 130)
                    }
                }
            }
        }

        if let nextSettings = snap.settings, snap.revisions.settings != revisions.settings {
            settings = nextSettings
            revisions.settings = snap.revisions.settings
            if settings.background_mode != "image" {
                WallpaperCache.shared.evict()
            }
            applyDockPolicy(settings.dock_policy)
        }

        if let nextProxies = snap.proxies, snap.revisions.proxies != revisions.proxies {
            proxies = nextProxies
            revisions.proxies = snap.revisions.proxies
        }

        if let nextConnections = snap.connections, snap.revisions.connections != revisions.connections {
            connections = nextConnections
            revisions.connections = snap.revisions.connections
        }

        if let nextRules = snap.rules, snap.revisions.rules != revisions.rules {
            rules = nextRules
            revisions.rules = snap.revisions.rules
        }

        if let nextLogs = snap.logs, snap.revisions.logs != revisions.logs {
            logs = nextLogs
            revisions.logs = snap.revisions.logs
        }
    }

    func dispatch(_ payload: [String: Any]) {
        guard let engine else {
            if let startupError { showToast(startupError, isError: true) }
            return
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let str = String(data: data, encoding: .utf8)
        else { return }
        var errPtr: UnsafeMutablePointer<CChar>? = nil
        let ok = str.withCString { cstr in
            glaze_engine_dispatch(engine, cstr, &errPtr)
        }
        if !ok, let errPtr {
            let msg = String(cString: errPtr)
            glaze_string_free(errPtr)
            showToast(msg, isError: true)
            isSwitching = false
        }
    }

    func toggleProxy() {
        isSwitching = true
        dispatch(["type": status.isRunning ? "stop" : "start"])
    }

    func setMode(_ mode: String) {
        dispatch(["type": "mode", "mode": mode])
    }

    func setSystemProxy(_ enabled: Bool) {
        dispatch(["type": "system_proxy", "enabled": enabled])
    }

    func toggleExitProxy(_ enabled: Bool) {
        isSwitching = true
        dispatch(["type": "toggle_exit_proxy", "enabled": enabled])
    }

    func saveExitProxy(
        name: String,
        protocol kind: String,
        host: String,
        port: UInt16,
        username: String,
        password: String
    ) {
        dispatch([
            "type": "save_exit_proxy",
            "name": name,
            "protocol": kind,
            "host": host,
            "port": Int(port),
            "username": username,
            "password": password,
        ])
    }

    func clearExitProxy() {
        dispatch(["type": "clear_exit_proxy"])
    }

    func jumpToExitProxySettings() {
        selectedTab = .settings
        pendingExitProxySheet = true
    }

    func setPort(_ port: UInt16) {
        dispatch(["type": "port", "port": Int(port)])
    }

    func setService(_ service: String) {
        dispatch(["type": "service", "service": service])
    }

    func selectProxy(group: String, name: String) {
        dispatch(["type": "select", "group": group, "name": name])
    }

    func delayNode(_ name: String) {
        dispatch(["type": "delay", "name": name])
    }

    func delayGroup(_ group: String) {
        dispatch(["type": "delay_group", "group": group])
        showToast("正在测速策略组 \(group)…", isError: false)
    }

    func delayAndSelectFastest(_ group: String) {
        dispatch(["type": "delay_and_select_fastest", "group": group])
        showToast("正在测速并自动优选 \(group)…", isError: false)
    }

    func setWindowVisible(_ visible: Bool) {
        guard isMainWindowVisible != visible else { return }
        isMainWindowVisible = visible
        if !visible {
            WallpaperCache.shared.evict()
        }
        dispatch(["type": "set_window_visible", "visible": visible])
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            showToast(launchAtLogin ? "已开启登录时自动启动" : "已关闭登录时自动启动", isError: false)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            showToast("无法更改登录启动项（请将应用放入 /Applications 后重试）", isError: true)
        }
    }

    func closeConnection(_ id: String?) {
        if let id {
            dispatch(["type": "close_connection", "id": id])
        } else {
            dispatch(["type": "close_connection"])
        }
    }

    func addFile(_ path: String) {
        dispatch(["type": "add_file", "path": path])
    }

    func addSubscription(name: String, url: String) {
        dispatch(["type": "add_subscription", "name": name, "url": url])
    }

    func refreshSubscription(id: String) {
        dispatch(["type": "refresh", "id": id])
    }

    func addShadowsocks(name: String, host: String, port: UInt16, password: String) {
        dispatch([
            "type": "add_node",
            "name": name,
            "host": host,
            "port": Int(port),
            "password": password,
        ])
    }

    func activateProfile(id: String) {
        dispatch(["type": "activate", "id": id])
    }

    func removeProfile(id: String) {
        dispatch(["type": "remove", "id": id])
    }

    func renameProfile(id: String, name: String) {
        dispatch(["type": "rename_profile", "id": id, "name": name])
    }

    func updateProfileYaml(id: String, yaml: String) {
        dispatch(["type": "update_profile_yaml", "id": id, "yaml": yaml])
    }

    func updatePreferences(
        logLevel: String? = nil,
        delayUrl: String? = nil,
        delayTimeoutMs: UInt32? = nil,
        autoStart: Bool? = nil,
        appearance: String? = nil,
        accent: String? = nil,
        showMenubarSpeed: Bool? = nil,
        dockPolicy: String? = nil,
        backgroundMode: String? = nil,
        backgroundPreset: String? = nil,
        backgroundBlur: Double? = nil,
        backgroundScrim: Double? = nil,
        cardOpacity: Double? = nil
    ) {
        var payload: [String: Any] = ["type": "update_preferences"]
        if let logLevel { payload["log_level"] = logLevel }
        if let delayUrl { payload["delay_url"] = delayUrl }
        if let delayTimeoutMs { payload["delay_timeout_ms"] = Int(delayTimeoutMs) }
        if let autoStart { payload["auto_start"] = autoStart }
        if let appearance { payload["appearance"] = appearance }
        if let accent { payload["accent"] = accent }
        if let showMenubarSpeed { payload["show_menubar_speed"] = showMenubarSpeed }
        if let dockPolicy { payload["dock_policy"] = dockPolicy }
        if let backgroundMode { payload["background_mode"] = backgroundMode }
        if let backgroundPreset { payload["background_preset"] = backgroundPreset }
        if let backgroundBlur { payload["background_blur"] = backgroundBlur }
        if let backgroundScrim { payload["background_scrim"] = backgroundScrim }
        if let cardOpacity { payload["card_opacity"] = cardOpacity }
        dispatch(payload)
    }

    func setBackgroundImage(_ path: String?) {
        if let path {
            dispatch(["type": "set_background_image", "path": path])
        } else {
            dispatch(["type": "set_background_image"])
        }
    }

    var primarySelectorGroup: (name: String, proxy: ProxyModel)? {
        let candidates = proxies
            .filter { key, value in
                guard value.all != nil else { return false }
                if key == "GLOBAL" { return settings.mode == "global" }
                return true
            }
            .sorted { $0.key < $1.key }
        if let match = candidates.first(where: { $0.value.type.lowercased() == "selector" }) {
            return (match.key, match.value)
        }
        return candidates.first.map { ($0.key, $0.value) }
    }

    func applyDockPolicy(_ policy: String) {
        let desired: NSApplication.ActivationPolicy = (policy == "accessory") ? .accessory : .regular
        if NSApplication.shared.activationPolicy() != desired {
            NSApplication.shared.setActivationPolicy(desired)
        }
    }

    func showToast(_ message: String, isError: Bool) {
        toastMessage = message
        toastIsError = isError
        toastTask?.cancel()
        if !isError {
            toastTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(3.5))
                if !Task.isCancelled {
                    self.toastMessage = nil
                }
            }
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toastMessage = nil
    }

    func shutdown() {
        guard let engine else { return }
        self.engine = nil
        glaze_engine_destroy(engine)
        callbackBox?.release()
        callbackBox = nil
    }

    static func runSelfTestCLI() -> Int32 {
        var outPtr: UnsafeMutablePointer<CChar>? = nil
        var errPtr: UnsafeMutablePointer<CChar>? = nil
        let code = glaze_run_self_test(nil, &outPtr, &errPtr)
        if let outPtr {
            print(String(cString: outPtr), terminator: "")
            glaze_string_free(outPtr)
        }
        if let errPtr {
            fputs("Glaze self-test failed: \(String(cString: errPtr))\n", stderr)
            glaze_string_free(errPtr)
        }
        return code
    }
}
