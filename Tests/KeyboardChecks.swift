import AppKit

/// Presses keys in the app's real window and menu. Calling the menu directly is not
/// enough: an active window can take a key, as it did with Tab, before the menu sees it.
/// The app and window report themselves as active, so the checks do not need focus and
/// typing elsewhere cannot disturb them.
private final class ActiveApplication: NSApplication {
    weak var activeWindow: NSWindow?
    override var isActive: Bool { true }
    override var keyWindow: NSWindow? { activeWindow }
}
private final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}

@MainActor
enum KeyboardChecks {
    private final class FakeControls: PlaybackControls {
        var log: [String] = []
        func playPause(then report: @escaping (String) -> Void) { log.append("play"); report("Playing") }
        func next() { log.append("next") }
        func previous() { log.append("previous") }
    }

    static func run() {
        for key in ["director", "ripples"] { UserDefaults.standard.removeObject(forKey: key) }
        let controls = FakeControls()
        let delegate = AppDelegate(testControls: controls)
        let app = ActiveApplication.shared as! ActiveApplication
        app.setActivationPolicy(.accessory)
        app.delegate = delegate   // the menu sends its actions here
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        object_setClass(delegate.window!, ActiveWindow.self)
        app.activeWindow = delegate.window
        check(delegate, controls)
        delegate.window.orderOut(nil)
        print("Keyboard shortcuts passed")
    }

    private static func check(_ delegate: AppDelegate, _ controls: FakeControls) {
        let renderer = delegate.renderer!, window = delegate.window!
        let right = String(UnicodeScalar(NSRightArrowFunctionKey)!), left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        func press(_ key: String, _ code: UInt16, held: Bool = false) {
            send(key, code, .keyDown, to: window)
            if held { for _ in 0..<5 { send(key, code, .keyDown, repeating: true, to: window) } }
            send(key, code, .keyUp, to: window)
        }
        func expect(_ scene: VisualScene, _ action: String) {
            require(renderer.scene == scene, "\(action) should show \(scene.title), not \(renderer.scene.title)")
        }

        let scenes = VisualScene.allCases
        let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        require(digits.count == scenes.count, "Add the new scene's number key to this check")
        for scene in scenes.reversed() {
            press("\(scene.rawValue + 1)", digits[scene.rawValue])
            expect(scene, "Pressing \(scene.rawValue + 1)")
        }
        for i in 1...scenes.count {   // all the way round, back to the first
            press("\t", 48)
            expect(scenes[i % scenes.count], "Tab")
        }
        press("\t", 48, held: true)
        expect(scenes[1], "Holding Tab")

        if renderer.directing { press("a", 0) }
        press("a", 0)
        require(renderer.directing, "A should turn Director on")
        press("\t", 48)
        require(!renderer.directing, "Tab should turn Director off")
        let ripples = renderer.ripples
        press("r", 15)
        require(renderer.ripples != ripples, "R should toggle ripples")

        for (key, code, action) in [(" ", UInt16(49), "play"), (right, 124, "next"), (left, 123, "previous")] {
            controls.log = []
            press(key, code)
            require(controls.log == [action], "Expected one \(action), got \(controls.log)")
            press(key, code, held: true)
            require(controls.log == [action, action], "Holding the \(action) key should act once, got \(controls.log)")
        }
    }

    private static func send(_ key: String, _ code: UInt16, _ type: NSEvent.EventType, repeating: Bool = false, to window: NSWindow) {
        let arrows: NSEvent.ModifierFlags = code == 123 || code == 124 ? [.function, .numericPad] : []
        let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: arrows,
                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                     context: nil, characters: key, charactersIgnoringModifiers: key,
                                     isARepeat: repeating, keyCode: code)!
        // Taking it from the queue makes it the app's current event, as in real use.
        NSApp.postEvent(event, atStart: true)
        guard let next = NSApp.nextEvent(matching: [.keyDown, .keyUp], until: Date().addingTimeInterval(1), inMode: .default, dequeue: true),
              next.keyCode == code, next.type == type else { fail("The key press was not delivered") }
        NSApp.sendEvent(next)
    }
}
