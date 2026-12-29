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
        checkGarden(delegate, controls, press: { press($0, $1, held: $2) }, expect: expect)
    }

    private static func checkGarden(_ delegate: AppDelegate, _ controls: FakeControls,
                                    press: (String, UInt16, Bool) -> Void, expect: (VisualScene, String) -> Void) {
        let renderer = delegate.renderer!, view = delegate.window.contentView as! VisualizerView
        func saved() -> [Bool] { ["director", "ripples"].map { UserDefaults.standard.bool(forKey: $0) } }
        func titles(_ menu: NSMenu) -> [String] { menu.update(); return menu.items.map(\.title) }
        let scenes = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "Scene" }!, help = NSApp.helpMenu!

        press("6", 22, false)
        if !renderer.directing { press("a", 0, false) }
        if !renderer.ripples { press("r", 15, false) }
        let before = saved()
        require(before == [true, true], "Director and ripples should both be on")

        press("g", 5, false)
        require(delegate.inGarden && renderer.garden.isOpen, "G should open the garden")
        press("g", 5, false)
        require(!delegate.inGarden && !renderer.garden.isOpen, "G should leave the garden")
        press("g", 5, true)
        require(delegate.inGarden, "Holding G should act once")

        press("a", 0, false)
        require(renderer.directing, "A should do nothing in the garden")
        press("r", 15, true)
        require(renderer.ripples && saved() == before, "R should do nothing in the garden, and the garden should not touch the saved settings")
        press("i", 34, false)
        controls.log = []
        press(" ", 49, true)
        press(String(UnicodeScalar(NSRightArrowFunctionKey)!), 124, true)
        press(String(UnicodeScalar(NSLeftArrowFunctionKey)!), 123, true)
        require(controls.log == ["play", "next", "previous"], "Playback keys should work once each in the garden, got \(controls.log)")

        require(titles(scenes).contains("Leave the Garden") && scenes.item(withTitle: "Garden Setting") == nil)
        require(titles(help).contains("G    Leave the Garden"))
        for (key, action) in [("A", "Director Mode"), ("R", "Pointer Ripples")] {
            let paused = action + " (paused in the garden)"
            require(scenes.item(withTitle: paused)?.isEnabled == false)
            require(help.item(withTitle: key + "    " + paused)?.isEnabled == false)
        }

        // A real drag and scroll carry their distances in the underlying event.
        let yaw = renderer.garden.camera.yaw
        let drag = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: .zero, mouseButton: .left)!
        drag.setIntegerValueField(.mouseEventDeltaX, value: 40)
        let window = delegate.window!
        func mouseDown(_ y: CGFloat) {
            view.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 300, y: y), modifierFlags: [], timestamp: 0,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        mouseDown(window.frame.height - 5)
        view.mouseDragged(with: NSEvent(cgEvent: drag)!)
        require(renderer.garden.camera.yaw == yaw, "Dragging the title bar should not turn the garden")
        mouseDown(200)
        let origin = window.frame.origin
        window.setFrameOrigin(CGPoint(x: origin.x + 20, y: origin.y - 20))
        view.mouseDragged(with: NSEvent(cgEvent: drag)!)
        view.mouseDragged(with: NSEvent(cgEvent: drag)!)
        require(renderer.garden.camera.yaw == yaw, "Moving the window should not turn the garden")
        window.setFrameOrigin(origin)
        mouseDown(200)
        view.mouseDragged(with: NSEvent(cgEvent: drag)!)
        require(renderer.garden.camera.yaw != yaw, "Dragging should turn the garden")
        view.scrollWheel(with: NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 60, wheel2: 0, wheel3: 0)!)!)
        renderer.advance(by: 0.1)
        require(renderer.garden.camera.zoom > 1, "Scrolling should zoom")

        press("g", 5, false)
        require(!delegate.inGarden && renderer.directing && renderer.ripples && saved() == before, "Leaving should restore Director and ripples")
        expect(.orbit, "Leaving the garden")
        require(titles(help).contains("R    Pointer Ripples") && titles(help).contains("G    Garden Mode"), "Help should describe the scenes again")

        press("g", 5, false)
        press("3", 20, false)
        require(!delegate.inGarden && !renderer.directing, "A number should leave the garden and pick a scene")
        expect(.melt, "Pressing 3 in the garden")
        press("g", 5, false)
        press("\t", 48, true)
        require(!delegate.inGarden, "Tab should leave the garden")
        expect(.aurora, "Pressing Tab in the garden")

        // Late or repeated details of the same song must not start it again.
        let song = Track(title: "One", artist: "A", album: "B", id: "1")
        delegate.receive(song, artwork: nil)
        renderer.garden.observe(PlaybackTiming(position: 50, duration: 100, observedAt: CACurrentMediaTime()), of: song)
        var corrected = song
        corrected.albumArtist = "Someone"
        delegate.receive(corrected, artwork: nil)
        require(delegate.growthText == "Garden 50% grown", "A correction should keep the growth, got \(delegate.growthText)")
        delegate.receive(Track(title: "Two", artist: "A", album: "B", id: "2"), artwork: nil)
        require(delegate.growthText == "Garden growing", "Unknown timing should not show a percentage")

        // Colours while a cover is being looked for.
        func named(_ title: String) -> Track { Track(title: title, id: title) }
        delegate.receive(named("Three"), artwork: GardenChecks.cover(0.2))
        let old = renderer.coverMean
        delegate.receive(named("Four"), artwork: nil, searching: true)
        require(old != nil && renderer.coverMean == old, "The colours should hold while the next cover is on its way")
        delegate.receive(named("Four"), artwork: GardenChecks.cover(0.8))
        require(renderer.coverMean != nil && renderer.coverMean != old, "The new cover should replace the old one")
        delegate.receive(named("Five"), artwork: nil, searching: true)
        delegate.receive(named("Five"), artwork: nil)
        require(renderer.coverMean == nil, "A song without a cover should not keep the last one")

        // Genres are looked up only in the garden, and only while the setting is on.
        let suite = "GenreMenu-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var searches = 0
        delegate.genres = GenreLookup(defaults: defaults) { _, reply in
            searches += 1
            reply(GardenChecks.genreReply([("Singer", "Any", "Country")]))
        }
        func spotify(_ n: Int) -> Track { Track(player: .spotify, title: "S\(n)", artist: "Singer", id: "spotify:track:\(n)") }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        delegate.receive(spotify(1), artwork: GardenChecks.cover(0.5))
        settle()
        require(!delegate.inGarden && searches == 0, "Songs outside the garden should not be looked up")
        delegate.receive(Track(player: .music), artwork: nil)   // Music took over and has not named a song
        press("g", 5, false)
        settle()
        require(searches == 0 && renderer.coverMean == nil, "The song left behind in Spotify should not be looked up")
        press("g", 5, false)
        delegate.receive(spotify(1), artwork: GardenChecks.cover(0.5))
        press("g", 5, false)
        settle()
        require(searches == 1 && renderer.garden.identity.genre == .country, "Entering the garden should find the genre")
        delegate.receive(spotify(2), artwork: GardenChecks.cover(0.5))
        settle()
        require(searches == 2 && renderer.garden.identity.genre == .country)

        // Leaving a song and coming straight back starts a second search while the first is still out.
        // Any genre found must reach the garden and be remembered, in either order.
        let usual = delegate.genres, between = Track(player: .music, title: "Between", artist: "Other", genre: "Jazz")
        var replies: [(Data?) -> Void] = []
        func found(_ genre: String) -> Data { GardenChecks.genreReply([("Singer", "Any", genre)]) }
        func remembered(_ n: Int) -> String? { GenreLookup(defaults: defaults) { _, _ in }.known(spotify(n)) }
        func garden() -> GardenIdentity { renderer.garden.identity }
        func hear(_ track: Track) { delegate.receive(track, artwork: GardenChecks.cover(0.5)) }
        func answer(_ i: Int, _ data: Data?) { replies[i](data); settle() }
        let country = found("Country"), nothing = GardenChecks.genreReply([])
        let cases: [(older: Data?, newer: Data?, kept: String?)] = [
            (nil, country, "Country"), (country, nil, "Country"), (nothing, country, "Country"), (country, nothing, "Country"),
            (nothing, nil, ""), (nil, nothing, ""), (nothing, nothing, ""), (nil, nil, nil)]
        var n = 10
        for (i, test) in cases.enumerated() {
            for order in [[0, 1], [1, 0]] {
                n += 1
                replies = []
                delegate.genres = GenreLookup(defaults: defaults) { replies.append($1) }
                hear(spotify(n)); hear(between); hear(spotify(n))
                require(replies.count == 2)
                for k in order { answer(k, k == 0 ? test.older : test.newer) }
                let label = "case \(i), order \(order)"
                require((garden().genre == .country) == (test.kept == "Country"), "Wrong genre in the garden, \(label)")
                require(remembered(n) == test.kept && delegate.genres!.known(spotify(n)) == test.kept, "Wrong genre remembered, \(label)")
                require(delegate.genres!.wants(spotify(n)) == (test.kept == nil), "Only failures should be tried again, \(label)")
            }
        }

        // Coming back after one search found nothing must not stop the other from helping.
        replies = []
        delegate.genres = GenreLookup(defaults: defaults) { replies.append($1) }
        hear(spotify(51)); hear(between); hear(spotify(51))
        answer(0, nothing)
        hear(between); hear(spotify(51))
        answer(1, country)
        require(garden().genre == .country && remembered(51) == "Country")

        // Answers for a song left behind are remembered, but never touch the garden.
        for (next, own) in [(between, 0), (spotify(61), 1)] {
            replies = []
            delegate.genres = GenreLookup(defaults: defaults) { replies.append($1) }
            let old = 60 + own * 10
            hear(spotify(old)); hear(between); hear(spotify(old)); hear(next)
            require(replies.count == 2 + own)
            let before = garden()
            answer(0, nil); answer(1, country)
            require(garden() == before && remembered(old) == "Country", "A song left behind should not change the garden")
            if own == 1 {
                answer(2, found("Jazz"))
                require(garden().genre == .jazz && remembered(61) == "Jazz")
            }
        }

        // A late genre keeps the growth, with the usual mist while the place changes.
        replies = []
        delegate.genres = GenreLookup(defaults: defaults) { replies.append($1) }
        hear(spotify(80)); hear(between); hear(spotify(80))
        renderer.garden.observe(PlaybackTiming(position: 100, duration: 200, observedAt: CACurrentMediaTime()), of: spotify(80))
        var mist = 0.0
        func run(_ frames: Int) {
            for _ in 0..<frames { renderer.garden.finishWork(); renderer.advance(by: 1.0 / 60); mist = max(mist, renderer.garden.mistiness) }
        }
        run(480)
        let grown = renderer.garden.shown!.progress
        require(abs(grown - 0.5) < 0.05 && renderer.garden.mistiness == 0, "The garden should be half grown, got \(grown)")
        mist = 0
        answer(1, nil); answer(0, country)
        run(300)
        let late = renderer.garden.shown!
        require(late.identity.genre == .country && abs(late.progress - grown) < 0.05, "A late genre should keep the growth")
        require(mist > 0.9 && renderer.garden.mistiness == 0, "Mist should cover the change, then clear")
        delegate.genres = usual
        let menu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "Scene" }!
        menu.update()
        let at = menu.indexOfItem(withTitle: "Look Up Spotify Genres")
        require(at > 1 && menu.items[at].state == .on && menu.items[at - 1].title.contains("Apple") && menu.items[at - 2].title.contains("genre") && !menu.items[at - 1].isEnabled,
                "The setting should be on, with its explanation above it")
        menu.performActionForItem(at: at)
        delegate.receive(spotify(3), artwork: GardenChecks.cover(0.5))
        settle()
        menu.update()
        require(searches == 2 && menu.items[at].state == .off, "Switching it off should stop the lookups")
        press("g", 5, false)
        delegate.genres = nil
        press("r", 15, false)
        require(!renderer.ripples, "R should toggle ripples again outside the garden")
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
