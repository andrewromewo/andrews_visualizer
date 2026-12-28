import AppKit
import MetalKit
import SwiftUI

final class VisualizerView: MTKView {
    var onMouseMove: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { onMouseMove?() }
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
    private let model = OverlayModel()
    private var renderer: Renderer!
    private var window: NSWindow!
    private var hideTitleAt = Date.distantPast
    private var playingSince: Date?
    private var awake: NSObjectProtocol?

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
        view.onMouseMove = { [weak self] in self?.showTitle(for: 3) }
        let host = PassthroughHost(rootView: Overlay(model: model))
        host.frame = frame
        host.autoresizingMask = [.width, .height]
        view.addSubview(host)

        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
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
            self?.model.track = track
            self?.renderer.setArtwork(CommandLine.arguments.contains("--no-artwork") ? nil : art)
            self?.showTitle(for: 6)
        }
        music.start()
        tap.start()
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
        case .notRunning: notice = "Open Music and play something."
        case .noAccess: notice = "To show song titles and artwork, allow this app to control Music in System Settings > Privacy & Security > Automation."
        case .playing where now.timeIntervalSince(playingSince ?? now) > 8 && now.timeIntervalSince(tap.buffer.lastSound) > 8:
            notice = "Music is playing but no sound is arriving. Allow this app in System Settings > Privacy & Security > Screen & System Audio Recording, and check that Music's volume is up."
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
        menu("Scene", VisualScene.allCases.map {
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
        NSApp.mainMenu = bar
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(pickScene(_:)) { item.state = item.tag == renderer.scene.rawValue ? .on : .off }
        return true
    }

    @objc private func pickScene(_ sender: NSMenuItem) { renderer.show(VisualScene(rawValue: sender.tag)!) }
    @objc private func nextScene() {
        renderer.show(VisualScene(rawValue: (renderer.scene.rawValue + 1) % VisualScene.allCases.count)!)
    }
    @objc private func playPause() { music.playPause() }
    @objc private func nextSong() { music.next() }
    @objc private func previousSong() { music.previous() }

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

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
