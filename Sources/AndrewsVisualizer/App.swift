import AppKit
import MetalKit
import SwiftUI

final class VisualizerView: MTKView {
    var onMouseMove: ((CGPoint) -> Void)?
    /// These return true if they used the event.
    var onDrag: ((CGFloat, CGFloat) -> Bool)?
    var onScroll: ((CGFloat) -> Bool)?
    /// Keys to swallow quietly instead of beeping.
    var ignoresKey: ((String) -> Bool)?
    /// Where the window was when a drag began in the picture. Nil if it began in the title bar.
    private var dragOrigin: CGPoint?

    override var acceptsFirstResponder: Bool { true }
    /// An active window keeps Tab for moving between controls, so the menu never sees it.
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\t", NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return }
        if let key = event.charactersIgnoringModifiers, event.modifierFlags.isDisjoint(with: [.command, .control, .option]), ignoresKey?(key) == true { return }
        super.keyDown(with: event)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard bounds.contains(p) else { return }
        let y = (p.y - bounds.minY) / bounds.height
        onMouseMove?(CGPoint(x: (p.x - bounds.minX) / bounds.width, y: isFlipped ? 1 - y : y))
    }
    override func mouseDragged(with event: NSEvent) {
        // The picture reaches under the title bar, so it also hears about drags that move the window.
        if window?.frame.origin != dragOrigin { dragOrigin = nil }
        if dragOrigin == nil || onDrag?(event.deltaX, event.deltaY) != true { mouseMoved(with: event) }
    }
    override func mouseUp(with event: NSEvent) { dragOrigin = nil }
    override func scrollWheel(with event: NSEvent) {
        // Mouse wheels report lines, trackpads report points.
        let amount = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.004 : 0.05)
        if onScroll?(amount) != true { super.scrollWheel(with: event) }
    }
    override func mouseDown(with event: NSEvent) {
        dragOrigin = window.flatMap { $0.contentLayoutRect.contains(event.locationInWindow) ? $0.frame.origin : nil }
        if event.clickCount == 2 { window?.toggleFullScreen(nil) }
    }
}

/// Lets clicks and mouse movement reach the visuals underneath.
final class PassthroughHost: NSHostingView<Overlay> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let tap = AudioTap()
    private let music = NowPlaying()
    private let controls: PlaybackControls
    private let isTest: Bool
    private let model = OverlayModel()
    private(set) var renderer: Renderer!
    private(set) var window: NSWindow!
    private var hideStatusAt = Date.distantPast
    private var hideTitleAt = Date.distantPast
    private var playingSince: Date?
    /// Set while the cover on show belongs to the song before.
    private var oldCoverUntil: Date?
    private var awake: NSObjectProtocol?
    private(set) var inGarden = false
    private var showsGrowth = false
    var demoPlaying = false   // see GardenFixture
    /// Nil in the checks, unless they bring their own, so they never go online.
    var genres: GenreLookup?
    private var genreAsked: Track?   // the song whose genre is being looked up
    private var genreRequest = 0

    /// Tests pass stand-in controls, which also keeps the app from listening to or asking about Music and Spotify.
    init(testControls: PlaybackControls? = nil) {
        controls = testControls ?? music
        isTest = testControls != nil
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { renderer = try Renderer(samples: tap.buffer) } catch {
            let alert = NSAlert()
            alert.messageText = "The visualizer could not start"
            alert.informativeText = String(describing: error)
            alert.runModal()
            return NSApp.terminate(nil)
        }

        let frame = NSRect(x: 0, y: 0, width: 1120, height: 700)
        let view = VisualizerView(frame: frame, device: renderer.device)
        view.colorPixelFormat = Renderer.pixelFormat
        view.preferredFramesPerSecond = 60
        view.autoResizeDrawable = false   // the renderer picks the size
        view.delegate = renderer
        let snapshots = CommandLine.arguments.contains { $0 == "--snapshots" || $0 == "--garden-snapshots" }
        renderer.directing = !snapshots && UserDefaults.standard.bool(forKey: "director")
        renderer.ripples = !snapshots && UserDefaults.standard.bool(forKey: "ripples")
        view.onMouseMove = { [weak self] point in
            guard let self else { return }
            if self.renderer.ripples && !self.inGarden { self.renderer.ripple(at: point) }
            else { self.showTitle(for: 3) }
        }
        view.onDrag = { [weak self] dx, dy in
            guard let self, self.inGarden else { return false }
            self.renderer.garden.drag(dx: dx, dy: dy)
            return true
        }
        view.onScroll = { [weak self] amount in
            guard let self, self.inGarden else { return false }
            self.renderer.garden.scroll(amount)
            return true
        }
        view.ignoresKey = { [weak self] key in self?.inGarden == true && ["a", "r"].contains(key.lowercased()) }
        let host = PassthroughHost(rootView: Overlay(model: model))
        host.frame = frame
        host.autoresizingMask = [.width, .height]
        view.addSubview(host)

        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.acceptsMouseMovedEvents = true
        window.title = "Andrew's Visualizer"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.minSize = NSSize(width: 480, height: 320)
        window.collectionBehavior = .fullScreenPrimary
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.center()
        window.setFrameAutosaveName("Visualizer")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        buildMenu()
        NSApp.activate(ignoringOtherApps: true)

        renderer.onFrame = { [weak self] in self?.frameTick() }
        music.onTrack = { [weak self] in self?.receive($0, artwork: nil, searching: $1) }
        music.onArtwork = { [weak self] in self?.receive($0, artwork: $1) }
        music.onSource = { [weak self] in self?.tap.follow($0) }
        music.onTiming = { [weak self] in self?.renderer.garden.observe($1, of: $0) }
        renderer.garden.onFailure = { [weak self] error in
            NSLog("Garden Mode failed: %@", String(describing: error))
            self?.leaveGarden()
            self?.status("Garden is unavailable right now")
        }
        if GardenFixture.startIfAsked(self) { return }
        if !isTest {
            if !CommandLine.arguments.contains("--no-artwork") { renderer.garden.memory = GardenMemory() }
            genres = GenreLookup()
            music.start()
            tap.start()
        }
        runSnapshotsIfAsked()
    }

    func applicationWillTerminate(_ notification: Notification) { tap.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// A new song, a correction to the current one, or the result of looking for its cover.
    /// While `searching`, the last cover's colours stay for a moment rather than flashing to the standard ones.
    func receive(_ track: Track, artwork: CGImage?, searching: Bool = false) {
        var track = track
        if track.genre.isEmpty, let genre = genres?.known(track) { track.genre = genre }
        let sameSong = track.isSameSong(as: model.track)
        let ignoresCovers = CommandLine.arguments.contains("--no-artwork")
        if artwork != nil && !ignoresCovers {
            renderer.setArtwork(artwork)
            oldCoverUntil = nil
        } else if !sameSong && searching && !ignoresCovers {
            oldCoverUntil = Date().addingTimeInterval(Garden.coverPatience)
        } else if !sameSong || (oldCoverUntil != nil && !searching) {
            dropCover()
        }
        if track != model.track || artwork != nil {
            model.track = track
            lookUpGenre()
            updateGarden()
        }
        if !sameSong {
            renderer.trackChanged()
            if !track.isBlank { showTitle(for: 6) }
        }
    }

    private func updateGarden() {
        let cover = oldCoverUntil == nil ? renderer.coverMean : nil
        renderer.garden.setSong(model.track, cover: cover, coverPending: !CommandLine.arguments.contains("--no-artwork") && cover == nil,
                                genrePending: genreAsked != nil)
    }

    /// Only the garden needs a genre, so songs heard elsewhere are never looked up.
    private func lookUpGenre() {
        let track = model.track
        if let asked = genreAsked, !asked.isSameSong(as: track) { genreAsked = nil }
        guard inGarden, music.state != .notRunning, genreAsked == nil, let genres, genres.wants(track) else { return }
        genreAsked = track
        genreRequest += 1
        let request = genreRequest
        genres.find(track) { [weak self] genre in
            guard let self, let asked = self.genreAsked, asked.isSameSong(as: track) else { return }
            // After leaving a song and coming back, an older search may still find the genre, but its failure
            // must not end the wait for the newer one.
            guard genre != nil || request == self.genreRequest else { return }
            self.genreAsked = nil
            if let genre { self.model.track.genre = genre }
            self.updateGarden()
        }
    }

    private func dropCover() {
        renderer.setArtwork(nil)
        oldCoverUntil = nil
    }

    private func showTitle(for seconds: Double) {
        hideTitleAt = max(hideTitleAt, Date().addingTimeInterval(seconds))
        if !model.visible { model.visible = true }
    }

    private func frameTick() {
        let now = Date()
        if let until = oldCoverUntil, now > until { dropCover() }
        if !model.status.isEmpty && now > hideStatusAt { model.status = "" }
        let playing = demoPlaying || music.state == .playing
        renderer.isPlaying = playing
        playingSince = playing ? (playingSince ?? now) : nil

        let fullScreen = window.styleMask.contains(.fullScreen)
        if model.visible, now > hideTitleAt {
            model.visible = false
            showsGrowth = false
            if fullScreen { NSCursor.setHiddenUntilMouseMoves(true) }
        }

        // Keep the last text while the title fades out.
        if model.visible {
            let growth = inGarden && showsGrowth ? growthText : ""
            if model.garden != growth { model.garden = growth }
        }

        var notice = ""
        switch music.state {
        case _ where demoPlaying: break
        case .notRunning: notice = "Open Music or Spotify and play something."
        case .noAccess: notice = "To show song titles and artwork, allow this app to control \(music.player.name) in System Settings > Privacy & Security > Automation."
        case .playing where now.timeIntervalSince(playingSince ?? now) > 8 && now.timeIntervalSince(tap.buffer.lastSound) > 8:
            notice = "\(music.player.name) is playing but no sound is arriving. Allow this app in System Settings > Privacy & Security > Screen & System Audio Recording, and check that its volume is up."
        default: break
        }
        if model.notice != notice { model.notice = notice }

        // Keep the display on while watching full screen.
        if playing && fullScreen, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: .idleDisplaySleepDisabled, reason: "Showing visuals")
        } else if !(playing && fullScreen), let activity = awake {
            ProcessInfo.processInfo.endActivity(activity)
            awake = nil
        }
    }

    // MARK: Garden

    @objc private func toggleGarden() {
        guard !isKeyRepeat else { return }
        if inGarden { leaveGarden() } else { enterGarden() }
    }

    /// Director and ripples are only suspended, never switched off, so leaving needs no restoring.
    func enterGarden() {
        inGarden = true
        lookUpGenre()
        if genreAsked != nil { updateGarden() }
        renderer.garden.open()
        music.interval = 2
        status("Garden · Drag to look around")
    }
    private func leaveGarden() {
        guard inGarden else { return }
        inGarden = false
        showsGrowth = false
        renderer.garden.close()
        music.interval = 5
    }

    var growthText: String {
        guard let progress = renderer.garden.clock.songProgress(at: CACurrentMediaTime()) else { return "Garden growing" }
        return "Garden \(Int((progress * 100).rounded()))% grown"
    }

    // MARK: Menu

    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(), menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            holder.submenu = menu
            bar.addItem(holder)
        }
        func item(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = [], tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = modifiers
            i.tag = tag
            return i
        }
        menu("App", [
            item("Hide Andrew's Visualizer", #selector(NSApplication.hide(_:)), "h", .command),
            item("Quit Andrew's Visualizer", #selector(NSApplication.terminate(_:)), "q", .command),
        ])
        menu("Scene", [
            item("Director Mode", #selector(toggleDirector), "a"),
            item("Pointer Ripples", #selector(toggleRipples), "r"),
            item("Show Song Info", #selector(songInfo), "i"),
            item("Garden Mode", #selector(toggleGarden), "g"),
            .separator()
        ] + VisualScene.allCases.map {
            item($0.title, #selector(pickScene(_:)), "\($0.rawValue + 1)", tag: $0.rawValue)
        } + [
            item("Next Scene", #selector(nextScene), "\t"),
            .separator(),
            NSMenuItem(title: "Finds each Spotify song's genre, so its garden suits the music.", action: nil, keyEquivalent: ""),
            NSMenuItem(title: "Sends the artist and title to Apple, only while in the garden.", action: nil, keyEquivalent: ""),
            item("Look Up Spotify Genres", #selector(toggleGenres), ""),
        ])
        menu("Playback", [
            item("Play or Pause", #selector(playPause), " "),
            item("Next Song", #selector(nextSong), String(UnicodeScalar(NSRightArrowFunctionKey)!)),
            item("Previous Song", #selector(previousSong), String(UnicodeScalar(NSLeftArrowFunctionKey)!)),
        ])
        menu("Window", [
            item("Toggle Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f"),
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", .command),
            item("Close", #selector(NSWindow.performClose(_:)), "w", .command),
        ])
        // Derive the guide from the real actions so the keys stay in sync.
        let help = NSMenu(title: "Help")
        let names = [" ": "Space", "\t": "Tab", String(UnicodeScalar(NSRightArrowFunctionKey)!): "→",
                     String(UnicodeScalar(NSLeftArrowFunctionKey)!): "←"]
        for group in bar.items.compactMap(\.submenu).dropFirst() {
            help.addItem(.sectionHeader(title: group.title))
            for action in group.items where !action.keyEquivalent.isEmpty {
                let key = names[action.keyEquivalent] ?? action.keyEquivalent.uppercased()
                let prefix = action.keyEquivalentModifierMask.contains(.command) ? "⌘" : ""
                let entry = action.copy() as! NSMenuItem
                entry.title = "\(prefix)\(key)    \(action.title)"
                entry.representedObject = "\(prefix)\(key)    "   // for titles that change, see validateMenuItem
                entry.keyEquivalent = ""
                help.addItem(entry)
            }
        }
        help.addItem(.sectionHeader(title: "Tips"))
        for tip in ["Director follows the music and changes scenes.",
                    "Picking a scene turns Director off.", "Move to make waves. Press I for song info.",
                    "Double-click to toggle full screen."] {
            help.addItem(NSMenuItem(title: tip, action: nil, keyEquivalent: ""))
        }
        help.addItem(.sectionHeader(title: "In the Garden"))
        for tip in ["G opens the garden, and returns to your scene.", "Drag to look around. Scroll to zoom.",
                    "I shows how much has grown.", "Director and ripples wait until you leave."] {
            help.addItem(NSMenuItem(title: tip, action: nil, keyEquivalent: ""))
        }
        let holder = NSMenuItem()
        holder.submenu = help
        bar.addItem(holder)
        NSApp.mainMenu = bar
        NSApp.helpMenu = help
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // Help has its own copies of these items, with the key in front of the title.
        func title(_ text: String) { item.title = (item.representedObject as? String ?? "") + text }
        switch item.action {
        case #selector(toggleDirector):
            item.state = renderer.directing ? .on : .off
            title(inGarden ? "Director Mode (paused in the garden)" : "Director Mode")
            return !inGarden
        case #selector(toggleRipples):
            item.state = renderer.ripples ? .on : .off
            title(inGarden ? "Pointer Ripples (paused in the garden)" : "Pointer Ripples")
            return !inGarden
        case #selector(songInfo): title(inGarden ? "Show Song and Garden Info" : "Show Song Info")
        case #selector(toggleGarden):
            item.state = inGarden ? .on : .off
            title(inGarden ? "Leave the Garden" : "Garden Mode")
        case #selector(toggleGenres): item.state = genres?.isOn == true ? .on : .off
        case #selector(pickScene(_:)): item.state = item.tag == renderer.scene.rawValue && !inGarden ? .on : .off
        default: break
        }
        return true
    }

    private func status(_ text: String) {
        model.status = text
        hideStatusAt = Date().addingTimeInterval(2)
    }

    @objc private func toggleDirector() {
        guard !inGarden else { return }
        renderer.directing.toggle()
        status(renderer.directing ? "Director on" : "Director off")
        UserDefaults.standard.set(renderer.directing, forKey: "director")
    }
    @objc private func toggleRipples() {
        guard !inGarden else { return }
        renderer.ripples.toggle()
        status(renderer.ripples ? "Ripples on · Move to make waves" : "Ripples off")
        UserDefaults.standard.set(renderer.ripples, forKey: "ripples")
    }
    @objc private func toggleGenres() {
        guard let genres else { return }
        genres.isOn.toggle()
        status(genres.isOn ? "Genre lookup on" : "Genre lookup off")
        lookUpGenre()
    }
    @objc private func songInfo() {
        showsGrowth = inGarden
        showTitle(for: 4)
    }
    @objc private func pickScene(_ sender: NSMenuItem) {
        leaveGarden()
        if renderer.directing { toggleDirector() }
        renderer.show(VisualScene(rawValue: sender.tag)!)
    }
    @objc private func nextScene() {
        guard !isKeyRepeat else { return }
        leaveGarden()
        if renderer.directing { toggleDirector() }
        renderer.show(VisualScene(rawValue: (renderer.scene.rawValue + 1) % VisualScene.allCases.count)!)
    }
    /// Holding a key sends repeats. Acting on them would undo a resume or skip several songs or scenes.
    private var isKeyRepeat: Bool {
        guard let event = NSApp.currentEvent, event.type == .keyDown else { return false }
        return event.isARepeat
    }
    @objc private func playPause() {
        guard !isKeyRepeat else { return }
        controls.playPause { [weak self] in self?.status($0) }
    }
    @objc private func nextSong() { if !isKeyRepeat { controls.next() } }
    @objc private func previousSong() { if !isKeyRepeat { controls.previous() } }

    // MARK: Development

    private func press(_ key: String) {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: key,
                                           charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0) else { return }
        NSApp.mainMenu?.performKeyEquivalent(with: event)
    }

    /// `--snapshots <folder>` saves a picture of each scene, reports GPU time, and quits.
    /// Add `--no-artwork` to use the built-in colours instead of the album cover.
    private func runSnapshotsIfAsked() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshots"), i + 1 < args.count else { return }
        let folder = URL(fileURLWithPath: args[i + 1])
        var log = ""
        for scene in VisualScene.allCases {
            let at = 9.0 + Double(scene.rawValue) * 1.2
            DispatchQueue.main.asyncAfter(deadline: .now() + at - 1) { self.press("\(scene.rawValue + 1)") }
            DispatchQueue.main.asyncAfter(deadline: .now() + at) {
                guard let (image, seconds) = self.renderer.snapshot(size: scene.drawableSize(for: CGSize(width: 2880, height: 1800))) else { return }
                let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                try? png?.write(to: folder.appendingPathComponent("\(scene.title).png"))
                let a = self.renderer.analyzer
                log += String(format: "%@ gpu %.2f ms bass %.2f mid %.2f treble %.2f sound %.1fs ago state %@\n",
                              scene.title, seconds * 1000, a.bass, a.mid, a.treble,
                              min(Date().timeIntervalSince(self.tap.buffer.lastSound), 999), "\(self.music.state)")
                try? log.write(to: folder.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
                if scene == .grooves {
                    self.showTitle(for: 3)
                    let content = Overlay(model: self.model).frame(width: 1120, height: 700).background(.gray)
                    let title = MainActor.assumeIsolated { ImageRenderer(content: content).cgImage }
                    let png = title.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
                    try? png?.write(to: folder.appendingPathComponent("Title.png"))
                }
                if scene == VisualScene.allCases.last { NSApp.terminate(nil) }
            }
        }
    }
}
