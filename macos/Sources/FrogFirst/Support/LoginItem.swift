import ServiceManagement

/// "Open at login" via SMAppService (works for the app bundle in ~/Applications).
enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { NSLog("FrogFirst login item: \(error)") }
    }
}
