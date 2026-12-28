import AppKit
import MetalKit
import SwiftUI

final class VisualizerView: MTKView {
    var onMouseMove: ((CGPoint) -> Void)?

    override var acceptsFirstResponder: Bool { true }
    /// An active window keeps Tab for moving between controls, so the menu never sees it.
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\t", NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return }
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
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseDown(with event: NSEvent) {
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
    private var awake: NSObjectProtocol?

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
        let snapshots = CommandLine.arguments.contains("--snapshots")
        renderer.directing = !snapshots && UserDefaults.standard.bool(forKey: "director")
        renderer.ripples = !snapshots && UserDefaults.standard.bool(forKey: "ripples")
        view.onMouseMove = { [weak self] point in
            guard let self else { return }
            if self.renderer.ripples { self.renderer.ripple(at: point) }
            else { self.showTitle(for: 3) }
        }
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
        music.onTrack = { [weak self] track, art in
            if self?.model.track != track {
                self?.renderer.trackChanged()
                self?.model.track = track
                self?.showTitle(for: 6)
            }
            self?.renderer.setArtwork(CommandLine.arguments.contains("--no-artwork") ? nil : art)
        }
        if !isTest {
            music.start()
            tap.start()
        }
        runSnapshotsIfAsked()
    }

    func applicationWillTerminate(_ notification: Notification) { tap.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func showTitle(for seconds: Double) {
        hideTitleAt = max(hideTitleAt, Date().addingTimeInterval(seconds))
        if !model.visible { model.visible = true }
    }

    private func frameTick() {
        let now = Date()
        if !model.status.isEmpty && now > hideStatusAt { model.status = "" }
        let playing = music.state == .playing
        renderer.isPlaying = playing
        playingSince = playing ? (playingSince ?? now) : nil

        let fullScreen = window.styleMask.contains(.fullScreen)
        if model.visible, now > hideTitleAt {
            model.visible = false
            if fullScreen { NSCursor.setHiddenUntilMouseMoves(true) }
        }

        var notice = ""
        switch music.state {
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
            .separator()
        ] + VisualScene.allCases.map {
            item($0.title, #selector(pickScene(_:)), "\($0.rawValue + 1)", tag: $0.rawValue)
        } + [.separator(), item("Next Scene", #selector(nextScene), "\t")])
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
            for action in group.items where !action.isSeparatorItem {
                let key = names[action.keyEquivalent] ?? action.keyEquivalent.uppercased()
                let prefix = action.keyEquivalentModifierMask.contains(.command) ? "⌘" : ""
                let entry = action.copy() as! NSMenuItem
                entry.title = "\(prefix)\(key)    \(action.title)"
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
        let holder = NSMenuItem()
        holder.submenu = help
        bar.addItem(holder)
        NSApp.mainMenu = bar
        NSApp.helpMenu = help
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleDirector) { item.state = renderer.directing ? .on : .off }
        if item.action == #selector(toggleRipples) { item.state = renderer.ripples ? .on : .off }
        if item.action == #selector(pickScene(_:)) { item.state = item.tag == renderer.scene.rawValue ? .on : .off }
        return true
    }

    private func status(_ text: String) {
        model.status = text
        hideStatusAt = Date().addingTimeInterval(2)
    }

    @objc private func toggleDirector() {
        renderer.directing.toggle()
        status(renderer.directing ? "Director on" : "Director off")
        UserDefaults.standard.set(renderer.directing, forKey: "director")
    }
    @objc private func toggleRipples() {
        renderer.ripples.toggle()
        status(renderer.ripples ? "Ripples on · Move to make waves" : "Ripples off")
        UserDefaults.standard.set(renderer.ripples, forKey: "ripples")
    }
    @objc private func songInfo() { showTitle(for: 4) }
    @objc private func pickScene(_ sender: NSMenuItem) {
        if renderer.directing { toggleDirector() }
        renderer.show(VisualScene(rawValue: sender.tag)!)
    }
    @objc private func nextScene() {
        guard !isKeyRepeat else { return }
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
