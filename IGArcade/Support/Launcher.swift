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
        let selector = NSSelectorFromString("allInstalledApplications")
        guard workspace.responds(to: selector),
              let list = workspace.perform(selector)?.takeUnretainedValue() as? [NSObject] else { return [] }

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

    private static func string(_ object: NSObject, _ key: String) -> String? {
        let selector = NSSelectorFromString(key)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue() as? String
    }
}
