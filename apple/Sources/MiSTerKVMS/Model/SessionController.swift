import AppKit
import Foundation
import QuartzCore
#if canImport(KVMSCore)
import KVMSCore
#endif

/// UI-facing state for the one live MiSTer session. The session logic (input
/// and video sessions, stats overlay rule, saving learned values, display
/// settings per host) lives in the core's Controller; this mirrors its state
/// for SwiftUI and adds what's macOS-specific: input capture, the video view
/// and the AVFoundation recorder.
@MainActor
final class SessionController: ObservableObject {
    let core: Controller
    @Published private(set) var state: ControllerState
    @Published private(set) var captureMode: InputCapture.Mode?
    @Published private(set) var rawMouseActive = false
    /// Before the very first capture: show how to get the keyboard and mouse
    /// back (SessionView's alert), so nobody thinks the Mac is stuck.
    @Published var askCaptureIntro = false
    private var introForce = false
    /// When the current recording started (nil = not recording).
    @Published private(set) var recordingSince: Date?
    /// Told when the saved hosts change.
    weak var profiles: ProfileStore?

    let capture = InputCapture()
    private var recorder: Recorder?
    private(set) weak var captureView: NSView?
    /// Every video view that's in a window, so the video can move to another
    /// if the one it's drawn into goes away.
    private let surfaces = NSHashTable<NSView>.weakObjects()

    init() {
        let observer = Observer()
        let core = Controller(observer: observer)
        self.core = core
        state = core.state()
        observer.controller = self
        capture.onEnd = { [weak self] in
            self?.captureMode = nil
            self?.core.setCapturing(capturing: false)
        }
        // `open -a MiSTerKVMS --args --auto-capture`: capture by itself this
        // run, whatever the setting.
        if CommandLine.arguments.contains("--auto-capture") {
            core.forceAutoCapture()
        }
        core.setHostPreviews(on: !core.hostListHidden())
        refreshPreviews()
    }

    /// Whether the sidebar was hidden when the app last ran.
    var hostListHidden: Bool { core.hostListHidden() }

    /// Remember it; hidden, the hosts' pictures aren't fetched.
    func setHostListHidden(_ hidden: Bool) {
        core.setHostListHidden(hidden: hidden)
        core.setHostPreviews(on: !hidden)
    }

    // MARK: - State

    var profile: HostProfile? {
        guard let id = state.profileId else { return nil }
        return profiles?.profiles.first { $0.id == id }
    }
    var connection: ConnectionState { state.connection }
    var coreRunning: String { state.coreRunning }
    var gameRunning: String { state.gameRunning }
    var capturing: Bool { state.capturing }
    var stats: InputStats? { state.inputStats }
    var videoStats: VideoStats? { state.videoStats }
    var videoError: String? { state.videoError }
    var display: DisplaySettings { state.display }
    var statsVisible: Bool { state.statsVisible }
    var lastRecording: URL? { state.lastRecording.map { URL(fileURLWithPath: $0) } }
    var recordingError: String? { state.recordingError }
    /// Capture server hosts: the stream connection and who has control.
    var stream: StreamState? { state.stream }
    var someoneElseInControl: Bool { state.someoneElseInControl }

    var muted: Bool {
        get { state.muted }
        set { core.setMuted(muted: newValue) }
    }

    var statsPinned: Bool {
        get { state.statsPinned }
        set { core.setStatsPinned(pinned: newValue) }
    }

    /// Show the stats for a few seconds when the connection changes.
    var statsOnChange: Bool {
        get { core.statsOnChange() }
        set {
            core.setStatsOnChange(on: newValue)
            objectWillChange.send()
        }
    }

    /// Capture keyboard and mouse as soon as a host connects (the setting;
    /// off unless turned on). Clicking the picture always captures.
    var autoCapture: Bool {
        get { core.autoCapture() }
        set {
            core.setAutoCapture(on: newValue)
            objectWillChange.send()
        }
    }

    /// The keys that give the keyboard and mouse back, pressed together and
    /// let go (Settings).
    var releaseChord: ReleaseChord {
        get { core.releaseChord() }
        set {
            core.setReleaseChord(chord: newValue)
            objectWillChange.send()
        }
    }

    /// The release chord as the keyboard labels it: "Right ⌘ + Right ⌥".
    var releaseChordName: String { core.releaseChordName() }

    func releaseChordOptions() -> [ReleaseChordOption] { core.releaseChordOptions() }

    // MARK: - Host previews (sidebar)

    struct Preview {
        var image: NSImage?
        var aspect: Double
        var caption: String
        var version: UInt64
    }

    /// Each host's picture and what it's running, by host id; the core
    /// refreshes them (the open host every few seconds, the others every 30).
    @Published private(set) var previews: [String: Preview] = [:]

    private func refreshPreviews() {
        var next: [String: Preview] = [:]
        for p in core.hostPreviews() {
            if let old = previews[p.id], old.version == p.version {
                next[p.id] = Preview(image: old.image, aspect: old.aspect, caption: p.caption, version: p.version)
                continue
            }
            let image = p.jpeg.flatMap { NSImage(data: $0) }
            let aspect = p.height > 0 ? Double(p.width) / Double(p.height) : 4.0 / 3.0
            next[p.id] = Preview(image: image, aspect: aspect, caption: p.caption, version: p.version)
        }
        previews = next
    }

    /// A demo host's input, as lines for the picture (core/src/demo.rs).
    func demoInput() -> [String] { core.demoInput() }

    // MARK: - Type Text (Session ▸ Type Text…)

    /// The Type Text box is open.
    @Published var typingText = false

    /// The Connection Info popover is open (toolbar, Session menu ⌥⌘I).
    @Published var showingConnectionInfo = false

    /// The open host's connection in plain words (core: connection_info).
    func connectionInfo() -> [InfoLine] { core.connectionInfo() }

    /// Typing reaches the MiSTer: connected, nobody else in control.
    var canType: Bool { isConnected && !someoneElseInControl }

    /// Type `text` key by key at `keysPerSec` (remembered for the host).
    func typeText(_ text: String, keysPerSec: Double) {
        core.typeTextAt(text: text, keysPerSec: keysPerSec)
    }

    var isConnected: Bool {
        if case .connected = state.connection { return true }
        return false
    }

    fileprivate func handle(_ event: ControllerEvent) {
        switch event {
        case .changed:
            refresh()
        case .profilesChanged:
            profiles?.reload()
            refresh()
            refreshPreviews()
        case .captureRequested:
            // D6: capture once the connection is up (only with Capture
            // when a host connects, or --auto-capture).
            startCapture()
        case .releaseRequested:
            capture.stop()
        case .previewsChanged:
            refreshPreviews()
        }
    }

    private func refresh() {
        let new = core.state()
        if new.recordingSeconds == nil {
            recordingSince = nil
        } else if recordingSince == nil, let seconds = new.recordingSeconds {
            recordingSince = Date().addingTimeInterval(-seconds)
        }
        state = new
    }

    // MARK: - Hosts

    func open(_ profile: HostProfile) {
        guard profile.id != state.profileId else { return }
        capture.stop()
        stopRecording()
        removeVideoLayers()
        core.open(id: profile.id)
        capture.session = core.inputSession()
        capture.rawMouse = profile.rawMouse
        refresh()
    }

    /// Save a new or edited host. An edited open host reconnects with the
    /// new settings.
    func save(_ profile: HostProfile) {
        let isOpen = profile.id == state.profileId
        if isOpen { close() }
        profiles?.upsert(profile)
        if isOpen { open(profile) }
    }

    func close() {
        capture.stop()
        stopRecording()
        core.close()
        capture.session = nil
        removeVideoLayers()
        refresh()
    }

    // MARK: - Video view

    /// Called by the video view once it's in a window (and again if it's recreated).
    func attach(view: NSView) {
        surfaces.add(view)
        guard view !== captureView else { return }
        if captureView != nil { core.detachSurface() }
        removeVideoLayers()
        captureView = view
        let size = Self.pixelSize(of: view)
        core.attachSurface(
            surface: .appKit(nsView: UInt64(UInt(bitPattern: Unmanaged.passUnretained(view).toOpaque()))),
            widthPx: size.width, heightPx: size.height, pointsScale: size.scale)
    }

    /// The video view is leaving its window: the core must let go of it.
    func detach(view: NSView) {
        surfaces.remove(view)
        guard view === captureView else { return }
        capture.stop()
        core.detachSurface()
        removeVideoLayers()
        captureView = nil
        // Another view still on screen takes over the video.
        if let other = surfaces.allObjects.first(where: { $0.window != nil }) {
            attach(view: other)
        }
    }

    func viewResized(_ view: NSView) {
        guard view === captureView else { return }
        let size = Self.pixelSize(of: view)
        core.resizeSurface(widthPx: size.width, heightPx: size.height, pointsScale: size.scale)
    }

    private static func pixelSize(of view: NSView) -> (width: UInt32, height: UInt32, scale: Float) {
        let scale = view.window?.backingScaleFactor ?? 2
        return (UInt32(max(1, view.bounds.width * scale)), UInt32(max(1, view.bounds.height * scale)), Float(scale))
    }

    /// The renderer adds a Metal sublayer to the view for each session and
    /// leaves it behind when the session ends. Remove it, or the previous
    /// MiSTer's last frame stays visible after switching hosts. (A layer that
    /// is still being drawn into just stops being shown.)
    private func removeVideoLayers() {
        captureView?.layer?.sublayers?
            .filter { $0 is CAMetalLayer }
            .forEach { $0.removeFromSuperlayer() }
    }

    // MARK: - Display

    func updateDisplay(_ change: (inout DisplaySettings) -> Void) {
        var display = state.display
        change(&display)
        core.setDisplay(settings: display)
    }

    func zoom(by factor: Double) { core.zoomBy(factor: factor) }
    func resetZoom() { core.resetZoom() }
    /// Scroll a picture bigger than the window, by view pixels.
    func scroll(dx: Double, dy: Double) { core.scrollBy(dx: dx, dy: dy) }

    /// Show the overlay for a few seconds (unless pinned, when it's always on).
    func flashStats() { core.flashStats() }

    // MARK: - Recording

    var isRecording: Bool { state.recordingSeconds != nil }

    func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    func startRecording() {
        guard !isRecording, let profile else { return }
        #if APP_STORE
        // Sandboxed: the app may only write where the user points it. The
        // folder from Settings (or "use from now on"), else ask with the
        // standard panel. A folder, not a file: if the picture size changes
        // mid-recording the next part goes beside the first.
        let folder: URL
        if let saved = SaveFolders.shared.folder(.recordings) {
            folder = saved
        } else {
            if capturing { stopCapture() }
            guard let picked = SaveFolders.shared.ask(.recordings, title: "Record Video and Audio",
                                                      prompt: "Record") else { return }
            folder = picked
        }
        let recorder = Recorder(baseURL: Recorder.defaultURL(hostName: profile.name, in: folder))
        #else
        let recorder = Recorder(baseURL: Recorder.defaultURL(hostName: profile.name))
        #endif
        recorder.onFinished = { [weak self] result in
            switch result {
            case .success(let url):
                self?.core.recordingFinished(path: url.path, error: nil)
            case .failure(let error):
                self?.core.recordingFinished(path: nil, error: error.localizedDescription)
            }
        }
        do {
            try core.startRecordingWithSink(sink: recorder)
            self.recorder = recorder
        } catch {
            core.recordingFinished(path: nil, error: "\(error)")
        }
    }

    func stopRecording() {
        guard let recorder else { return }
        core.stopRecording()
        recorder.stop()
        self.recorder = nil
    }

    func showLastRecording() {
        guard let lastRecording else { return }
        NSWorkspace.shared.activateFileViewerSelecting([lastRecording])
    }

    // MARK: - Screenshots

    /// A short message over the picture ("Screenshot copied"); it goes away
    /// by itself.
    @Published private(set) var screenshotNotice: String?
    private var noticeGeneration = 0

    /// Where Save Screenshot puts them.
    static let screenshotFolder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MiSTerKVMS", isDirectory: true)

    /// There's a picture to take.
    var canScreenshot: Bool { videoStats?.state == "connected" }

    /// Screenshots get a bar with the core and the time.
    var screenshotStamp: Bool {
        get { core.screenshotStamp() }
        set {
            core.setScreenshotStamp(on: newValue)
            objectWillChange.send()
        }
    }

    /// The picture as it is now, onto the clipboard (PNG, and TIFF for apps
    /// that only take that).
    func copyScreenshot() {
        do {
            let shot = try core.screenshot(takenAt: Self.screenshotTime())
            let board = NSPasteboard.general
            board.declareTypes([.png, .tiff], owner: nil)
            board.setData(shot.png, forType: .png)
            if let tiff = NSImage(data: shot.png)?.tiffRepresentation {
                board.setData(tiff, forType: .tiff)
            }
            showNotice("Screenshot copied")
        } catch {
            showNotice("No screenshot: \(Self.message(error))")
        }
    }

    /// The last screenshot saved (App Store build, which asks where).
    @Published private(set) var lastScreenshot: URL?

    /// The picture as it is now: into Pictures/MiSTerKVMS, or (App Store
    /// build, sandboxed) wherever the standard Save panel says.
    func saveScreenshot() {
        #if APP_STORE
        let shot: Screenshot
        do {
            // Taken before the panel opens: the picture from the moment asked.
            shot = try core.screenshot(takenAt: Self.screenshotTime())
        } catch {
            showNotice("No screenshot: \(Self.message(error))")
            return
        }
        // The folder from Settings (or "use from now on"), else ask with the
        // standard panel.
        let folder: URL
        if let saved = SaveFolders.shared.folder(.screenshots) {
            folder = saved
        } else {
            if capturing { stopCapture() }
            guard let picked = SaveFolders.shared.ask(.screenshots, title: "Save Screenshot",
                                                      prompt: "Save") else { return }
            folder = picked
        }
        let url = Self.freeName(shot.fileName, in: folder)
        do {
            try shot.png.write(to: url, options: .withoutOverwriting)
            lastScreenshot = url
            showNotice("Saved \(url.lastPathComponent)")
        } catch {
            showNotice("Not saved: \(error.localizedDescription)")
        }
        #else
        do {
            let path = try core.saveScreenshot(takenAt: Self.screenshotTime(), folder: Self.screenshotFolder.path)
            showNotice("Saved \(URL(fileURLWithPath: path).lastPathComponent)")
        } catch {
            showNotice("Not saved: \(Self.message(error))")
        }
        #endif
    }

    func showScreenshots() {
        #if APP_STORE
        if let lastScreenshot, FileManager.default.fileExists(atPath: lastScreenshot.path) {
            NSWorkspace.shared.activateFileViewerSelecting([lastScreenshot])
        } else if let folder = SaveFolders.shared.folder(.screenshots) {
            NSWorkspace.shared.open(folder)
        }
        #else
        try? FileManager.default.createDirectory(at: Self.screenshotFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.screenshotFolder)
        #endif
    }

    #if APP_STORE
    /// Can Show Screenshots in Finder show anything?
    var canShowScreenshots: Bool {
        lastScreenshot != nil || SaveFolders.shared.folders[.screenshots] != nil
    }

    /// `name` in `folder`, or "name (2).png" etc. if taken (as the core does
    /// for the DMG app).
    private static func freeName(_ name: String, in folder: URL) -> URL {
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        return (1...).lazy
            .map { n in folder.appendingPathComponent(n == 1 ? name : "\(stem) (\(n)).\(ext)") }
            .first { !FileManager.default.fileExists(atPath: $0.path) }!
    }
    #endif

    private func showNotice(_ text: String) {
        noticeGeneration += 1
        let generation = noticeGeneration
        screenshotNotice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.noticeGeneration == generation else { return }
            self.screenshotNotice = nil
        }
    }

    /// Local time, as it goes in the picture and the file name.
    private static func screenshotTime() -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return format.string(from: Date())
    }

    private static func message(_ error: Error) -> String {
        if case let ControllerError.Failed(message) = error { return message }
        return error.localizedDescription
    }

    // MARK: - Input

    /// Capture keyboard and mouse. On a stream someone else controls, only
    /// Take Control (`force`) does.
    func startCapture(force: Bool = false) {
        guard isConnected, !capturing, let view = captureView else { return }
        guard force || !someoneElseInControl else { return }
        if !core.captureIntroSeen() {
            introForce = force
            askCaptureIntro = true
            return
        }
        capture.session = core.inputSession()
        capture.start(over: view)
        rawMouseActive = capture.rawActive
        captureMode = capture.mode
        core.setCapturing(capturing: capture.isActive)
    }

    func stopCapture() {
        capture.stop()
    }

    /// The first-capture alert's answer: capture now, or not yet (it asks
    /// again next time).
    func captureIntroAnswered(capture: Bool) {
        askCaptureIntro = false
        guard capture else { return }
        core.setCaptureIntroSeen()
        startCapture(force: introForce)
    }

    func openMisterMenu() {
        core.openMenu()
    }

    // MARK: - Capture server streams

    /// Take control of the stream from whoever has it, and capture.
    func takeControl() {
        core.takeControl()
        startCapture(force: true)
    }

    /// "auto", "best", "balanced" or "low"; remembered for the host.
    func setQuality(_ quality: String) {
        core.setQuality(quality: quality)
    }

    /// The name other viewers of a stream see.
    var viewerName: String {
        get { core.viewerName() }
        set { core.setViewerName(name: newValue) }
    }
}

/// Bridges core events (background threads) onto the main actor.
private final class Observer: ControllerObserver, @unchecked Sendable {
    weak var controller: SessionController?

    func onEvent(event: ControllerEvent) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.controller?.handle(event) }
        }
    }
}
