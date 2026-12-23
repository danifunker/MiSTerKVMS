import AppKit
#if canImport(KVMSCore)
import KVMSCore
#endif
import SwiftUI

struct SessionView: View {
    @EnvironmentObject private var controller: SessionController
    let profile: HostProfile
    let onEdit: () -> Void
    @State private var showCaptureHint = false

    /// How to get out of capture, shown once before the first one.
    static func captureIntro(chord: String) -> String {
        """
        The pointer disappears and everything you type goes to the MiSTer. To get them back to your Mac, \
        press \(chord) together and let go. (Settings has other keys for keyboards without them.)

        F12 opens the MiSTer menu. Clicking the picture captures again.
        """
    }

    var body: some View {
        ZStack {
            CaptureSurface(controller: controller)

            if controller.videoStats?.state != "connected" {
                VideoPlaceholder(profile: profile)
                    .allowsHitTesting(false)
            }

            VStack {
                if showCaptureHint {
                    CaptureHint(mode: controller.captureMode).allowsHitTesting(false)
                }
                if let notice = controller.screenshotNotice {
                    ScreenshotNotice(text: notice).allowsHitTesting(false)
                }
                if profile.isDemo {
                    HStack { DemoInputList(); Spacer() }
                }
                Spacer()
                HStack {
                    // Clickable (pin button); the empty space around it still
                    // passes clicks through to the video to start capture.
                    if controller.statsVisible || controller.statsPinned {
                        StatsOverlay().transition(.opacity)
                    }
                    Spacer()
                }
            }
            .padding(12)
            .animation(.easeInOut(duration: 0.3), value: controller.statsVisible)
            .animation(.easeInOut(duration: 0.2), value: controller.screenshotNotice)
        }
        .background(.black)
        .safeAreaInset(edge: .top, spacing: 0) {
            if controller.someoneElseInControl, let holder = controller.stream?.holder {
                ControlBanner(holder: holder)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar() }
        .sheet(isPresented: $controller.typingText) { TypeTextView() }
        .alert("Your keyboard and mouse are about to go to the MiSTer", isPresented: $controller.askCaptureIntro) {
            Button("Capture") { controller.captureIntroAnswered(capture: true) }
                .keyboardShortcut(.defaultAction)
            Button("Not Now", role: .cancel) { controller.captureIntroAnswered(capture: false) }
        } message: {
            Text(Self.captureIntro(chord: controller.releaseChordName))
        }
        .navigationTitle(profile.name)
        .navigationSubtitle(controller.coreRunning.isEmpty ? profile.subtitle : controller.coreRunning)
        .toolbar {
            ToolbarItemGroup {
                Button {
                    controller.openMisterMenu()
                } label: {
                    Label("MiSTer Menu (F12)", systemImage: "menucard")
                }
                .help("Sends F12, which opens the MiSTer menu (OSD). You can also press F12 while capturing.")
                .disabled(!controller.isConnected)

                if controller.capturing {
                    Button { controller.stopCapture() } label: {
                        Label("Release", systemImage: "cursorarrow.slash")
                    }
                    .help("Release keyboard and mouse (\(controller.releaseChordName))")
                } else {
                    Button { controller.startCapture() } label: {
                        Label("Capture", systemImage: "cursorarrow.rays")
                    }
                    .help(controller.someoneElseInControl
                          ? "Someone else has control: use Take Control in the banner"
                          : "Send keyboard and mouse to MiSTer (⇧⌘K, or click the screen)")
                    .disabled(!controller.isConnected || controller.someoneElseInControl)
                }

                Button { controller.typingText = true } label: { Label("Type Text", systemImage: "keyboard") }
                    .help("Type pasted text on the MiSTer, key by key (⇧⌘V)")
                    .disabled(!controller.isConnected)

                Button { controller.showingConnectionInfo.toggle() } label: {
                    Label("Connection Info", systemImage: "info.circle")
                }
                .help("Where the picture and input go and how the connection is doing (⌥⌘I)")
                .popover(isPresented: $controller.showingConnectionInfo, arrowEdge: .bottom) {
                    ConnectionInfoView()
                }

                Button(action: onEdit) { Label("Edit Host", systemImage: "slider.horizontal.3") }
                    .disabled(profile.isDemo)

                Button { controller.close() } label: { Label("Disconnect", systemImage: "eject") }
                    .help("Disconnect from this MiSTer; the app stays open (⇧⌘D)")
            }
            ToolbarItemGroup {
                Picker("Scale", selection: Binding(
                    get: { controller.display.scaleMode },
                    set: { mode in setDisplay { $0.scaleMode = mode } }
                )) {
                    Text("Fit").tag(ScaleMode.fit)
                    Text("Integer").tag(ScaleMode.integer)
                    Text("1:1").tag(ScaleMode.native)
                }
                .pickerStyle(.segmented)
                .help("Fit: fill the window · Integer: sharpest whole-number scale · 1:1: one MiSTer pixel per point")

                Toggle(isOn: Binding(
                    get: { controller.display.smooth },
                    set: { smooth in setDisplay { $0.smooth = smooth } }
                )) { Label("Smooth", systemImage: "wand.and.rays") }
                .help("Smooth scaling (off = sharp pixels)")

                Toggle(isOn: Binding(
                    get: { controller.display.predictiveCursor },
                    set: { on in setDisplay { $0.predictiveCursor = on } }
                )) { Label("Predictive Cursor", systemImage: "cursorarrow.motionlines") }
                .help("Draw the pointer immediately while the MiSTer's own cursor catches up (experimental)")

                Toggle(isOn: Binding(
                    get: { controller.display.autoCrop },
                    set: { crop in setDisplay { $0.autoCrop = crop } }
                )) { Label("Auto-crop", systemImage: "crop") }
                .help("Hide MiSTer's black borders")

                ControlGroup {
                    Button { controller.zoom(by: 1 / 1.25) } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                    Button { controller.resetZoom() } label: {
                        Text("\(Int((controller.display.zoom * 100).rounded()))%").monospacedDigit()
                    }
                    .help("Reset zoom (⌘0)")
                    Button { controller.zoom(by: 1.25) } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
                }

                Button { controller.copyScreenshot() } label: {
                    Label { Text("Copy Screenshot") } icon: { Image(nsImage: .copyScreenshot) }
                }
                .help("Copy the picture to the clipboard (⇧⌘C)")
                .disabled(!controller.canScreenshot)

                Button { controller.saveScreenshot() } label: {
                    Label("Save Screenshot", systemImage: "photo.badge.arrow.down")
                }
                .help(Self.saveScreenshotHelp)
                .disabled(!controller.canScreenshot)

                Button { controller.toggleRecording() } label: {
                    Label(controller.isRecording ? "Stop Recording" : "Record",
                          systemImage: controller.isRecording ? "stop.circle.fill" : "record.circle")
                }
                .foregroundStyle(controller.isRecording ? .red : .primary)
                .help(controller.isRecording ? "Stop recording (⌘⇧R)" : Self.recordHelp)
                .disabled(!controller.isRecording && controller.videoStats?.state != "connected")

                Toggle(isOn: $controller.muted) {
                    Label("Mute", systemImage: controller.muted ? "speaker.slash" : "speaker.wave.2")
                }
            }
        }
        .onChange(of: controller.capturing) { _, capturing in
            guard capturing else { showCaptureHint = false; return }
            withAnimation { showCaptureHint = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                withAnimation { showCaptureHint = false }
            }
        }
    }
}

extension SessionView {
    /// Apply a display change (the core remembers scale, smoothing,
    /// auto-crop and the predictive cursor for this host).
    private func setDisplay(_ change: (inout DisplaySettings) -> Void) {
        controller.updateDisplay(change)
    }

    #if APP_STORE
    static let saveScreenshotHelp = "Save the picture (⇧⌘S); where is set in Settings"
    static let recordHelp = "Record video and audio (⌘⇧R); where is set in Settings"
    #else
    static let saveScreenshotHelp = "Save the picture to Pictures/MiSTerKVMS (⇧⌘S)"
    static let recordHelp = "Record video and audio to Movies/MiSTerKVMS (⌘⇧R)"
    #endif
}

private struct VideoPlaceholder: View {
    @EnvironmentObject private var controller: SessionController
    let profile: HostProfile

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "display").font(.system(size: 48)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).frame(maxWidth: 420)
            }
            if controller.isConnected && !controller.capturing && !controller.someoneElseInControl {
                Text("Click here to capture keyboard and mouse")
                    .font(.callout).padding(.top, 12)
            }
        }
        .foregroundStyle(.white)
    }

    private var title: String {
        switch profile.sourceKind {
        case "local": profile.kvmName ?? "Capture card on this Mac"
        case "demo": "Demo"
        default:
            if !profile.streamName.isEmpty { profile.streamName }
            else if !profile.misterHost.isEmpty { profile.misterHost }
            else { "No stream chosen" }
        }
    }

    private var detail: String? {
        let state = controller.videoStats?.state
        switch profile.sourceKind {
        case "demo":
            return controller.videoError ?? "Starting the test pattern…"
        case "local":
            if let error = controller.videoError { return error }
            switch state {
            case nil, "opening", "connecting":
                return profile.kvmName.map { "Connecting to the \($0)…" } ?? "Opening the capture card…"
            case "no video":
                if profile.pikvmAddress != nil { return "The PiKVM has no picture. Is the MiSTer on?" }
                return profile.jetkvmAddress == nil
                    ? "The capture card has no picture. Is the MiSTer on?"
                    : "The JetKVM has no picture. Is the MiSTer on, at 1080p 30 Hz for a JetKVM Mini?"
            case let other?: return other
            }
        default:
            if profile.stream.trimmingCharacters(in: .whitespaces).isEmpty {
                // The core looks for the stream showing this MiSTer and says so.
                if profile.misterHost.isEmpty { return "Edit the host and choose a MiSTerKVMS Capture stream." }
                if case .disconnected(let reason) = controller.connection { return reason }
                return "Looking for \(profile.misterHost)'s capture stream…"
            }
            if let stream = controller.stream, !stream.connected, !stream.error.isEmpty { return stream.error }
            switch state {
            case nil, "connecting": return "Connecting to the capture server…"
            case "no signal": return "The capture card has no picture. Is the MiSTer on?"
            case let other?: return other
            }
        }
    }
}

/// Someone else controls this capture server stream.
private struct ControlBanner: View {
    @EnvironmentObject private var controller: SessionController
    let holder: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.2.fill").font(.title3)
            Text("**\(holder)** has control. Taking it releases their keyboard and mouse.")
            Spacer()
            Button("Take Control") { controller.takeControl() }
                .disabled(!controller.isConnected)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.blue.opacity(0.2))
        .background(.bar)
    }
}

private struct CaptureHint: View {
    @EnvironmentObject private var controller: SessionController
    let mode: InputCapture.Mode?

    var body: some View {
        VStack(spacing: 4) {
            Text("Keyboard and mouse go to MiSTer")
                .fontWeight(.semibold)
            Text("Press ") + Text(controller.releaseChordName).bold() + Text(" together to release · ")
                + Text("F12").bold() + Text(" opens the MiSTer menu")
            if controller.profile?.rawMouse == true && !controller.rawMouseActive {
                Text("Raw mouse input needs Input Monitoring permission: using macOS acceleration.")
                    .foregroundStyle(.yellow)
            }
            #if !APP_STORE
            if mode == .appOnly {
                Text("Accessibility not allowed: macOS keeps ⌘Tab, ⌘Space and similar shortcuts.")
                    .foregroundStyle(.yellow)
            }
            #endif
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
        .foregroundStyle(.white)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

/// "Screenshot copied" and the like, for a moment.
private struct ScreenshotNotice: View {
    let text: String

    var body: some View {
        Label { Text(text) } icon: { Image(nsImage: .copyScreenshot) }
            .font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.black.opacity(0.75), in: Capsule())
            .foregroundStyle(.white)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

extension NSImage {
    /// A camera on a clipboard (there's no such SF Symbol).
    static let copyScreenshot: NSImage = {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        guard let board = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)?.withSymbolConfiguration(config),
              let camera = NSImage(systemSymbolName: "camera.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 15 * 0.42, weight: .semibold))
        else { return NSImage() }
        let image = NSImage(size: board.size, flipped: false) { rect in
            board.draw(in: rect)
            let size = camera.size
            camera.draw(in: NSRect(x: (rect.width - size.width) / 2, y: (rect.height - size.height) / 2 - rect.height * 0.06,
                                   width: size.width, height: size.height))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Copy Screenshot"
        return image
    }()
}

/// The open host's connection in plain words, refreshed every second while
/// it's open. The stats overlay (⌘I) is the technical view.
private struct ConnectionInfoView: View {
    @EnvironmentObject private var controller: SessionController

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let lines = controller.connectionInfo()
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    GridRow {
                        Text(line.label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        Text(line.value).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .frame(width: 380, alignment: .leading)
        }
    }
}

private struct StatsOverlay: View {
    @EnvironmentObject private var controller: SessionController

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("INPUT").fontWeight(.bold)
                Spacer()
                Button {
                    controller.statsPinned.toggle()
                } label: {
                    Image(systemName: controller.statsPinned ? "pin.fill" : "pin")
                }
                .buttonStyle(.plain)
                .help(controller.statsPinned ? "Unpin: hide automatically (⌘⇧I)" : "Pin: always show (⌘⇧I)")
            }
            if let s = controller.stats {
                Text("link   \(s.connected ? "up" : "down")")
                Text("msg/s  \(s.messagesPerSec, format: .number.precision(.fractionLength(0)))")
                Text("sent   \(s.messagesSent)")
                Text("queue  \(s.queued)")
            }
            if let st = controller.stream {
                Text("STREAM").fontWeight(.bold).padding(.top, 4)
                Text("server \(st.connected ? "connected" : st.error)")
                Text("rtt    \(st.roundTripMs, format: .number.precision(.fractionLength(1))) ms")
                Text("mister \(st.misterConnected ? st.mister : "not connected")")
                Text("ctrl   \(st.haveControl ? "you" : st.holder.isEmpty ? "nobody" : st.holder)")
            }
            Text("VIDEO").fontWeight(.bold).padding(.top, 4)
            if let v = controller.videoStats {
                Text("state  \(v.state)")
                Text("src    \(v.sourceWidth)×\(v.sourceHeight)")
                Text("crop   \(v.cropWidth)×\(v.cropHeight)")
                Text("fps    \(v.receivedFps, format: .number.precision(.fractionLength(1))) in / \(v.renderedFps, format: .number.precision(.fractionLength(1))) drawn")
                Text("drop   \(v.skippedFrames) skipped")
                Text("age    \(ageText(v.frameAgeMs))")
                Text("audio  \(v.audioBufferMs, format: .number.precision(.fractionLength(0))) ms buf · \(v.audioUnderruns) underruns")
                if controller.display.predictiveCursor {
                    Text("cursor \(v.cursorLocked ? "tracked" : "searching") · err \(v.cursorErrorPx, format: .number.precision(.fractionLength(0))) px")
                    Text("model  lag \(v.cursorLagMs, format: .number.precision(.fractionLength(0))) ms · ×\(v.cursorGain, format: .number.precision(.fractionLength(2))) · \(v.cursorFitSamples) fits/min")
                }
            } else {
                Text("off")
            }
        }
        .font(.system(size: 11, design: .monospaced))
        .padding(8)
        .frame(minWidth: 230, alignment: .leading)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(.green)
    }
}

/// Frame age is capture→screen. Capture streams correct for the clock
/// difference between the capture PC and this Mac; a value over a second
/// almost always means the clocks still disagree.
private func ageText(_ ms: Double) -> String {
    if ms < 0 { return "n/a" }
    if ms > 1000 { return String(format: "clocks differ (~%.1f s)", ms / 1000) }
    return String(format: "≈%.0f ms capture→screen", ms)
}

private struct StatusBar: View {
    @EnvironmentObject private var controller: SessionController

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).lineLimit(1)
            if let since = controller.recordingSince {
                HStack(spacing: 4) {
                    Circle().fill(.red).frame(width: 8, height: 8)
                    Text(timerInterval: since...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                }
                .foregroundStyle(.red)
            } else if let error = controller.recordingError {
                Text("Recording failed: \(error)").foregroundStyle(.red).lineLimit(1)
            } else if let last = controller.lastRecording {
                Button("Saved \(last.lastPathComponent) · Show in Finder") { controller.showLastRecording() }
                    .buttonStyle(.link)
                    .lineLimit(1)
            }
            Spacer()
            if !controller.gameRunning.isEmpty {
                Text(controller.gameRunning).lineLimit(1).foregroundStyle(.secondary)
            }
            if let control {
                Text(control).lineLimit(1).foregroundStyle(.secondary)
            }
            Text("F12 = MiSTer menu").foregroundStyle(.secondary)
            Text(controller.capturing ? "Capturing — \(controller.releaseChordName) to release" : "Not capturing")
                .foregroundStyle(controller.capturing ? .primary : .secondary)
        }
        .font(.caption)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.bar)
    }

    /// Capture server streams: who controls the MiSTer.
    private var control: String? {
        guard let st = controller.stream, st.connected else { return nil }
        if st.haveControl { return "You have control" }
        if !st.holder.isEmpty { return "Watching · \(st.holder) has control" }
        return "Watching · click the picture to take control"
    }

    private var color: Color {
        switch controller.connection {
        case .connected: .green
        case .connecting: .yellow
        case .disconnected: .red
        }
    }

    private var text: String {
        switch controller.connection {
        case .connected:
            controller.coreRunning.isEmpty ? "Connected · MiSTer menu" : "Connected · \(controller.coreRunning)"
        case .connecting: "Connecting…"
        case .disconnected(let reason): "Disconnected: \(reason)"
        }
    }
}

/// Hosts the video (a Metal layer added by the core) and anchors input capture.
struct CaptureSurface: NSViewRepresentable {
    let controller: SessionController

    func makeNSView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.controller = controller
        return view
    }

    func updateNSView(_ view: SurfaceView, context: Context) {
        view.controller = controller
    }

    final class SurfaceView: NSView {
        weak var controller: SessionController?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                controller?.attach(view: self)
            } else {
                // Leaving the window (no host selected): stop drawing into it
                // before it can go away.
                controller?.detach(view: self)
            }
        }

        override func layout() {
            super.layout()
            controller?.viewResized(self)
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            controller?.viewResized(self)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            controller?.startCapture()
        }

        // Only reached when not capturing (capture swallows these).
        override func magnify(with event: NSEvent) {
            controller?.zoom(by: 1 + event.magnification)
        }

        // Scrolls a picture bigger than the window (1:1, or zoomed in);
        // while capturing, the picture follows the MiSTer's cursor instead.
        override func scrollWheel(with event: NSEvent) {
            guard let controller else { return }
            // A mouse wheel moves in lines; a trackpad in points.
            let step: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
            let pixels = (window?.backingScaleFactor ?? 2) * step
            controller.scroll(dx: event.scrollingDeltaX * pixels, dy: event.scrollingDeltaY * pixels)
        }
    }
}
