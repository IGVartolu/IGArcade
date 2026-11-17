import SwiftUI
import ObjectiveC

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

    /// Opens an installed app by bundle ID through the private LSApplicationWorkspace API.
    /// Not allowed on the App Store; works only in sideloaded builds, and only if iOS still permits it.
    static func openApp(bundleID: String) -> Bool {
        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace") else { return false }

        let defaultSelector = NSSelectorFromString("defaultWorkspace")
        guard let defaultMethod = class_getClassMethod(workspaceClass, defaultSelector) else { return false }
        typealias DefaultWorkspaceFn = @convention(c) (AnyClass, Selector) -> AnyObject?
        let defaultWorkspace = unsafeBitCast(method_getImplementation(defaultMethod), to: DefaultWorkspaceFn.self)
        guard let workspace = defaultWorkspace(workspaceClass, defaultSelector) else { return false }

        let openSelector = NSSelectorFromString("openApplicationWithBundleID:")
        guard let workspaceType = object_getClass(workspace),
              let openMethod = class_getInstanceMethod(workspaceType, openSelector) else { return false }
        typealias OpenFn = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let open = unsafeBitCast(method_getImplementation(openMethod), to: OpenFn.self)
        return open(workspace, openSelector, bundleID as NSString)
    }
}
