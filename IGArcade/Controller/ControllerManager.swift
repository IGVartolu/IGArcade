import Foundation
import Combine
import GameController

enum ControllerInput: Equatable {
    case left, right, up, down
    case a, b, x, y
    case leftShoulder, rightShoulder
    case menu
}

/// Listens to PlayStation / Xbox / MFi controllers and publishes simple navigation events.
/// GameController calls its handlers on the main queue by default.
final class ControllerManager: ObservableObject {
    @Published private(set) var isConnected = false
    @Published private(set) var controllerName: String?

    let events = PassthroughSubject<ControllerInput, Never>()

    private var stickDirection: ControllerInput?
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [.GCControllerDidConnect, .GCControllerDidDisconnect, .GCControllerDidBecomeCurrent]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            })
        }
        refresh()
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func refresh() {
        let controllers = GCController.controllers()
        isConnected = !controllers.isEmpty
        controllerName = (GCController.current ?? controllers.first)?.vendorName
        controllers.forEach(configure)
    }

    private func configure(_ controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }

        bind(pad.dpad.left, to: .left)
        bind(pad.dpad.right, to: .right)
        bind(pad.dpad.up, to: .up)
        bind(pad.dpad.down, to: .down)
        bind(pad.buttonA, to: .a)
        bind(pad.buttonB, to: .b)
        bind(pad.buttonX, to: .x)
        bind(pad.buttonY, to: .y)
        bind(pad.leftShoulder, to: .leftShoulder)
        bind(pad.rightShoulder, to: .rightShoulder)
        bind(pad.buttonMenu, to: .menu)

        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            self?.handleStick(x: x, y: y)
        }
    }

    private func bind(_ button: GCControllerButtonInput, to input: ControllerInput) {
        button.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            self?.events.send(input)
        }
    }

    /// Sends one event each time the stick is pushed past the threshold in a new direction.
    private func handleStick(x: Float, y: Float) {
        let threshold: Float = 0.6
        var direction: ControllerInput?
        if abs(x) > abs(y) {
            if x > threshold { direction = .right } else if x < -threshold { direction = .left }
        } else {
            if y > threshold { direction = .up } else if y < -threshold { direction = .down }
        }
        guard direction != stickDirection else { return }
        stickDirection = direction
        if let direction { events.send(direction) }
    }
}
