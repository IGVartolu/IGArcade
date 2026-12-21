import UIKit
import UniformTypeIdentifiers

/// Picks files from the Files app and hands over copies inside IG Arcade's own storage.
///
/// SwiftUI's fileImporter opens files in place, which needs access rights tied to the app's ID.
/// Sideloading apps change that ID when signing, and then picking a file can silently do nothing.
/// With `asCopy` iOS copies the file into the app first, so no such rights are needed.
@MainActor
enum FilePicker {
    enum PickError: LocalizedError {
        case cannotOpen

        var errorDescription: String? { "The Files window couldn't be opened. Try again." }
    }

    /// Keeps the delegate alive while the picker is open (the picker only holds it weakly).
    private static var current: Delegate?

    /// Not called when you cancel. Pass the files to `discard` when you're done with them.
    static func open(_ types: [UTType], multiple: Bool = false,
                     completion: @escaping @MainActor (Result<[URL], Error>) -> Void) {
        Task {
            // A menu that was just tapped has to close before something else can open.
            try? await Task.sleep(for: .milliseconds(100))
            var presenter = topController()
            for _ in 0..<30 where presenter == nil || presenter?.isBeingDismissed == true || presenter?.isBeingPresented == true {
                try? await Task.sleep(for: .milliseconds(50))
                presenter = topController()
            }
            guard let presenter, !(presenter is UIDocumentPickerViewController) else {
                if presenter == nil { completion(.failure(PickError.cannotOpen)) }
                return
            }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.allowsMultipleSelection = multiple
            let delegate = Delegate(completion: completion)
            current = delegate
            picker.delegate = delegate
            presenter.present(picker, animated: true)
        }
    }

    /// Deletes the picked copies. Files outside the app's own storage are never touched.
    static func discard(_ urls: [URL]) {
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path + "/"
        for url in urls where url.resolvingSymlinksInPath().path.hasPrefix(home) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    private final class Delegate: NSObject, UIDocumentPickerDelegate {
        let completion: @MainActor (Result<[URL], Error>) -> Void

        init(completion: @escaping @MainActor (Result<[URL], Error>) -> Void) {
            self.completion = completion
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let completion = completion
            FilePicker.current = nil
            guard !urls.isEmpty else { return }
            Task { @MainActor in
                // Let the picker close first, so a message can be shown.
                for _ in 0..<40 where controller.presentingViewController != nil {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                completion(.success(urls))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            FilePicker.current = nil
        }
    }
}
