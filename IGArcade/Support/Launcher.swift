import SwiftUI
import ObjectiveC

struct InstalledApp: Identifiable, Hashable {
    let bundleID: String
    let name: String
    var id: String { bundleID }
}

/// Opens games. Order: app ID (direct, no Shortcuts flash) → URL scheme → Shortcut.
enum Launcher {
    static func launch(_ game: Game, direct: Bool, openURL: OpenURLAction) {
        if direct, !game.bundleID.trimmed.isEmpty, openApp(bundleID: game.bundleID.trimmed) {
            return
        }
        let shortcut = game.launchURL
        if let url = Game.schemeURL(for: game.urlScheme) {
            openURL(url) { accepted in
                if !accepted, let shortcut { openURL(shortcut) }
            }
            return
        }
        if let shortcut { openURL(shortcut) }
    }

    // MARK: - Private LSApplicationWorkspace API (sideloaded builds only)

    private static func defaultWorkspace() -> NSObject? {
        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace") else { return nil }
        let selector = NSSelectorFromString("defaultWorkspace")
        guard let method = class_getClassMethod(workspaceClass, selector) else { return nil }
        typealias DefaultWorkspaceFn = @convention(c) (AnyClass, Selector) -> AnyObject?
        let call = unsafeBitCast(method_getImplementation(method), to: DefaultWorkspaceFn.self)
        return call(workspaceClass, selector) as? NSObject
    }

    /// Opens an installed app (App Store or sideloaded) by its bundle ID.
    /// Not allowed on the App Store; works only if iOS still permits it.
    static func openApp(bundleID: String) -> Bool {
        guard let workspace = defaultWorkspace() else { return false }
        let selector = NSSelectorFromString("openApplicationWithBundleID:")
        guard let type = object_getClass(workspace),
              let method = class_getInstanceMethod(type, selector) else { return false }
        typealias OpenFn = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let open = unsafeBitCast(method_getImplementation(method), to: OpenFn.self)
        return open(workspace, selector, bundleID as NSString)
    }

    /// User-installed apps (including sideloaded ones) with their bundle IDs.
    /// Returns an empty list when iOS doesn't share it with IG Arcade.
    static func installedApps() -> [InstalledApp] {
        guard let workspace = defaultWorkspace() else { return [] }

        // iOS versions differ in which of these still return anything to a normal app.
        var list: [NSObject] = []
        for name in ["allInstalledApplications", "allApplications"] where list.isEmpty {
            let selector = NSSelectorFromString(name)
            if workspace.responds(to: selector),
               let result = workspace.perform(selector)?.takeUnretainedValue() as? [NSObject] {
                list = result
            }
        }
        if list.isEmpty {
            let selector = NSSelectorFromString("applicationsOfType:")
            if let type = object_getClass(workspace), let method = class_getInstanceMethod(type, selector) {
                typealias OfTypeFn = @convention(c) (AnyObject, Selector, UInt32) -> AnyObject?
                let call = unsafeBitCast(method_getImplementation(method), to: OfTypeFn.self)
                list = (call(workspace, selector, 0) as? [NSObject]) ?? []
            }
        }

        let ownID = Bundle.main.bundleIdentifier
        var apps: [InstalledApp] = []
        for proxy in list {
            guard let bundleID = string(proxy, "bundleIdentifier") ?? string(proxy, "applicationIdentifier"),
                  bundleID != ownID else { continue }
            if let type = string(proxy, "applicationType"), type != "User" { continue }
            let name = string(proxy, "localizedName") ?? string(proxy, "itemName") ?? bundleID
            apps.append(InstalledApp(bundleID: bundleID, name: name))
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Asks iOS about one app ID. true = installed, false = not installed,
    /// nil = iOS doesn't answer this question for IG Arcade.
    static func isInstalled(bundleID: String) -> Bool? {
        let id = bundleID.trimmed
        guard !id.isEmpty, let proxyClass = NSClassFromString("LSApplicationProxy") else { return nil }
        let selector = NSSelectorFromString("applicationProxyForIdentifier:")
        guard let method = class_getClassMethod(proxyClass, selector) else { return nil }
        typealias ProxyFn = @convention(c) (AnyClass, Selector, NSString) -> AnyObject?
        let makeProxy = unsafeBitCast(method_getImplementation(method), to: ProxyFn.self)
        guard let proxy = makeProxy(proxyClass, selector, id as NSString) as? NSObject else { return false }

        if let installed = bool(proxy, "isInstalled") { return installed }
        let stateSelector = NSSelectorFromString("appState")
        if proxy.responds(to: stateSelector),
           let state = proxy.perform(stateSelector)?.takeUnretainedValue() as? NSObject,
           let installed = bool(state, "isInstalled") {
            return installed
        }
        return nil
    }

    /// Whether iOS shares the installed-apps list with IG Arcade (checked once).
    static let installedAppsAvailable: Bool = !installedApps().isEmpty

    /// Whether isInstalled(bundleID:) gives real answers on this device (Safari is always installed).
    static let canCheckInstalled: Bool = isInstalled(bundleID: "com.apple.mobilesafari") == true

    private static func bool(_ object: NSObject, _ key: String) -> Bool? {
        let selector = NSSelectorFromString(key)
        guard let type = object_getClass(object), let method = class_getInstanceMethod(type, selector) else { return nil }
        typealias BoolFn = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method_getImplementation(method), to: BoolFn.self)(object, selector)
    }

    private static func string(_ object: NSObject, _ key: String) -> String? {
        let selector = NSSelectorFromString(key)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue() as? String
    }
}
