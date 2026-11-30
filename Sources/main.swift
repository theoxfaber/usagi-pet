import AppKit
import AVFoundation

// MARK: - Pet State & Config
enum PetAction: String {
    case idle
    case walk
    case sleep
    case eat
    case happy
    case dangle
    case zoomies
    case spin
    case roll
    case peek
    case hydrate
    case music
    case crush
}

enum PetSize: CGFloat {
    case small = 110
    case medium = 148
    case large = 190
}

enum PetChonk: CGFloat {
    case normal = 1.0
    case fat = 1.26
    case megaFat = 1.52
}

enum PetStyle: String {
    case chonky
    case normal
}

struct Particle {
    let text: String
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var life: CGFloat
    var maxLife: CGFloat
    var scale: CGFloat
}

struct SpriteAsset {
    let image: NSImage
    let bitmap: NSBitmapImageRep?
}

// MARK: - Custom Notes Storage
final class NotesStore {
    static let defaultNotes = [
        "paani peelo!!",
        "tuhadi bhot yaad aundi aa, pls teleport",
        "main tuhanu bhot pyaar karda haan",
        "khana kha liya?"
    ]

    static var appSupportDir: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("UsagiPet", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static var notesFileURL: URL {
        appSupportDir.appendingPathComponent("notes.txt")
    }

    static func ensureNotesFile(forceReset: Bool = false) {
        let fm = FileManager.default
        if forceReset || !fm.fileExists(atPath: notesFileURL.path) {
            let content = "# One note per line (lines starting with # are ignored)\n" + defaultNotes.joined(separator: "\n") + "\n"
            try? content.write(to: notesFileURL, atomically: true, encoding: .utf8)
        }
    }

    static func timeAwareNote() -> String? {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour >= 6 && hour < 11 {
            return Int.random(in: 0..<100) < 55 ? "good morning jaanuu" : nil
        }
        if hour >= 0 && hour < 4 {
            return Int.random(in: 0..<100) < 65 ? "sojaaao, its lateee" : nil
        }
        return nil
    }

    static func randomNote() -> String {
        if let timed = timeAwareNote() {
            return timed
        }
        ensureNotesFile()
        if let raw = try? String(contentsOf: notesFileURL, encoding: .utf8) {
            let lines = raw
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            if let pick = lines.randomElement() {
                return pick
            }
        }
        return defaultNotes.randomElement() ?? "tuhadi bhot yaad aundi aa"
    }
}

// MARK: - Non-Activating Floating Panel
final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - Pet View (Pixel Hit-Testing + Drawing)
final class PetView: NSView {
    var currentAsset: SpriteAsset?
    var facingLeft = false
    var squashX: CGFloat = 1.0
    var squashY: CGFloat = 1.0
    var rotationDeg: CGFloat = 0.0
    var bobY: CGFloat = 0.0
    var bubbleText: String?
    var bubbleAlpha: CGFloat = 0.0
    var particles: [Particle] = []
    var petSize: CGFloat = PetSize.medium.rawValue
    var chonkFactor: CGFloat = PetChonk.normal.rawValue
    var showHeadphones = false
    var showWaterCup = false

    var onPetClicked: (() -> Void)?
    var onDoubleClicked: (() -> Void)?
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var contextMenuProvider: (() -> NSMenu)?

    private var isDragging = false
    private var dragStartScreen: NSPoint = .zero
    private var hasMovedDuringDrag = false

    override var isFlipped: Bool { false }

    private func spriteRect() -> NSRect {
        let drawW = petSize * chonkFactor * squashX
        let drawH = petSize * squashY
        let centerX = bounds.midX
        let baseY: CGFloat = 10 + bobY
        return NSRect(x: centerX - drawW / 2, y: baseY, width: drawW, height: drawH)
    }

    // True pixel-alpha hit testing so transparent areas pass clicks through!
    override func hitTest(_ point: NSPoint) -> NSView? {
        if isDragging { return self }
        let rect = spriteRect()
        guard rect.contains(point), let bitmap = currentAsset?.bitmap else {
            return nil
        }

        var normX = (point.x - rect.minX) / rect.width
        let normY = (point.y - rect.minY) / rect.height
        if facingLeft {
            normX = 1.0 - normX
        }

        let px = Int(normX * CGFloat(bitmap.pixelsWide))
        // NSBitmapImageRep y=0 is top, view y=0 is bottom
        let py = Int((1.0 - normY) * CGFloat(bitmap.pixelsHigh))

        guard px >= 0, px < bitmap.pixelsWide, py >= 0, py < bitmap.pixelsHigh else {
            return nil
        }
        let color = bitmap.colorAt(x: px, y: py)
        return (color?.alphaComponent ?? 0) > 0.08 ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClicked?()
            return
        }
        isDragging = true
        hasMovedDuringDrag = false
        dragStartScreen = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        let current = NSEvent.mouseLocation
        let dist = hypot(current.x - dragStartScreen.x, current.y - dragStartScreen.y)
        if !hasMovedDuringDrag && dist > 4 {
            hasMovedDuringDrag = true
            onDragStart?(current)
        }
        if hasMovedDuringDrag {
            onDragMove?(current)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            isDragging = false
            if hasMovedDuringDrag {
                onDragEnd?()
            } else {
                onPetClicked?()
            }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        return contextMenuProvider?()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()

        guard let img = currentAsset?.image else { return }

        let drawW = petSize * chonkFactor * squashX
        let drawH = petSize * squashY
        let centerX = bounds.midX
        let baseY: CGFloat = 10 + bobY

        // Soft shadow under Usagi
        let shadowW = petSize * chonkFactor * 0.54 * squashX
        let shadowH = max(6, petSize * 0.09)
        let shadowRect = NSRect(x: centerX - shadowW / 2, y: 6, width: shadowW, height: shadowH)
        NSColor(calibratedWhite: 0.1, alpha: 0.18).setFill()
        NSBezierPath(ovalIn: shadowRect).fill()

        // Draw Usagi with transform
        NSGraphicsContext.saveGraphicsState()
        let xform = NSAffineTransform()
        xform.translateX(by: centerX, yBy: baseY + drawH * 0.5)
        xform.rotate(byDegrees: rotationDeg)
        if facingLeft {
            xform.scaleX(by: -1, yBy: 1)
        }
        xform.concat()

        let imgRect = NSRect(x: -drawW / 2, y: -drawH / 2, width: drawW, height: drawH)
        img.draw(in: imgRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: false, hints: [
            .interpolation: NSImageInterpolation.high.rawValue
        ])

        // Optional cute props drawn in Usagi's local space
        if showHeadphones {
            let bandRect = NSRect(x: -drawW * 0.28, y: -drawH * 0.02, width: drawW * 0.56, height: drawH * 0.34)
            let band = NSBezierPath()
            band.appendArc(withCenter: NSPoint(x: 0, y: drawH * 0.08), radius: drawW * 0.27, startAngle: 12, endAngle: 168)
            NSColor(calibratedRed: 0.96, green: 0.68, blue: 0.76, alpha: 1.0).setStroke()
            band.lineWidth = max(3.5, drawW * 0.04)
            band.lineCapStyle = .round
            band.stroke()

            let earL = NSBezierPath(ovalIn: NSRect(x: -drawW * 0.32, y: -drawH * 0.01, width: drawW * 0.11, height: drawH * 0.15))
            let earR = NSBezierPath(ovalIn: NSRect(x: drawW * 0.21, y: -drawH * 0.01, width: drawW * 0.11, height: drawH * 0.15))
            NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.84, alpha: 1.0).setFill()
            earL.fill()
            earR.fill()
            NSColor(calibratedRed: 0.45, green: 0.32, blue: 0.26, alpha: 0.8).setStroke()
            earL.lineWidth = 1.5
            earR.lineWidth = 1.5
            earL.stroke()
            earR.stroke()
            _ = bandRect
        }

        if showWaterCup {
            let cupW = drawW * 0.18
            let cupH = drawH * 0.20
            let cupRect = NSRect(x: drawW * 0.06, y: -drawH * 0.22, width: cupW, height: cupH)
            let cup = NSBezierPath(roundedRect: cupRect, xRadius: 4, yRadius: 4)
            NSColor(calibratedRed: 0.72, green: 0.91, blue: 0.99, alpha: 0.95).setFill()
            cup.fill()
            NSColor(calibratedRed: 0.35, green: 0.52, blue: 0.66, alpha: 0.85).setStroke()
            cup.lineWidth = 1.5
            cup.stroke()

            let straw = NSBezierPath()
            straw.move(to: NSPoint(x: cupRect.midX, y: cupRect.maxY - 2))
            straw.line(to: NSPoint(x: cupRect.midX - 5, y: cupRect.maxY + cupH * 0.45))
            NSColor(calibratedRed: 0.98, green: 0.65, blue: 0.72, alpha: 1.0).setStroke()
            straw.lineWidth = 2.4
            straw.lineCapStyle = .round
            straw.stroke()
        }

        NSGraphicsContext.restoreGraphicsState()

        // Floating particles
        for p in particles {
            let alpha = max(0, min(1, p.life / p.maxLife))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 16 * p.scale),
                .foregroundColor: NSColor.black.withAlphaComponent(alpha)
            ]
            let s = NSAttributedString(string: p.text, attributes: attrs)
            s.draw(at: NSPoint(x: p.x - s.size().width / 2, y: p.y))
        }

        // Speech bubble
        if let text = bubbleText, bubbleAlpha > 0.02 {
            let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor(calibratedRed: 0.25, green: 0.18, blue: 0.14, alpha: bubbleAlpha)
            ]
            let attrStr = NSAttributedString(string: text, attributes: attrs)
            let textSize = attrStr.size()
            let padX: CGFloat = 12
            let padY: CGFloat = 6
            let bw = min(bounds.width - 8, textSize.width + padX * 2)
            let bh = textSize.height + padY * 2
            let bx = max(4, min(bounds.width - bw - 4, centerX - bw / 2))
            let by = min(bounds.height - bh - 4, baseY + drawH + 4)

            let bubbleRect = NSRect(x: bx, y: by, width: bw, height: bh)
            let path = NSBezierPath(roundedRect: bubbleRect, xRadius: bh / 2, yRadius: bh / 2)

            NSColor(calibratedRed: 0.99, green: 0.96, blue: 0.92, alpha: 0.96 * bubbleAlpha).setFill()
            path.fill()
            NSColor(calibratedRed: 0.65, green: 0.52, blue: 0.42, alpha: 0.45 * bubbleAlpha).setStroke()
            path.lineWidth = 1.2
            path.stroke()

            attrStr.draw(at: NSPoint(x: bx + (bw - textSize.width) / 2, y: by + padY))
        }
    }
}

// MARK: - AppDelegate
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: PetPanel!
    private var petView: PetView!
    private var statusItem: NSStatusItem!

    private var normalSprites: [PetAction: SpriteAsset] = [:]
    private var chonkySprites: [PetAction: SpriteAsset] = [:]
    private var chonkyBlinkAsset: SpriteAsset?
    private var chonkyWalk1: SpriteAsset?
    private var chonkyWalk2: SpriteAsset?
    private var chonkyEat2: SpriteAsset?
    private var blinkTimer: TimeInterval = 2.8
    private var isBlinking = false
    private var voicePlayer: AVAudioPlayer?

    private var sprites: [PetAction: SpriteAsset] {
        currentStyle == .chonky ? chonkySprites : normalSprites
    }

    private var action: PetAction = .idle
    private var actionTimer: TimeInterval = 3.0
    private var animTime: TimeInterval = 0
    private var walkSpeed: CGFloat = 60.0
    private var walkDir: CGFloat = 1.0

    // Physics & Perching
    private var posX: CGFloat = 300
    private var posY: CGFloat = 100
    private var currentFloorY: CGFloat = 0
    private var velX: CGFloat = 0
    private var velY: CGFloat = 0
    private var isFalling = false
    private var dragOffset: NSPoint = .zero
    private var lastDragPoint: NSPoint = .zero
    private var dragVelX: CGFloat = 0
    private var dragVelY: CGFloat = 0

    // Fullscreen & Visibility
    private var manuallyHidden = false
    private var hiddenForFullscreen = false
    private var fullscreenCheckTimer: TimeInterval = 0

    // Settings
    private let defaults = UserDefaults.standard
    private var soundEnabled: Bool {
        get { defaults.bool(forKey: "soundEnabled") }
        set { defaults.set(newValue, forKey: "soundEnabled") }
    }
    private var floatAboveWindows: Bool {
        get { defaults.object(forKey: "floatAboveWindows") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "floatAboveWindows")
            panel.level = newValue ? .floating : .normal
        }
    }
    private var autoHideFullscreen: Bool {
        get { defaults.object(forKey: "autoHideFullscreen") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoHideFullscreen") }
    }
    private var followCursor: Bool {
        get { defaults.bool(forKey: "followCursor") }
        set { defaults.set(newValue, forKey: "followCursor") }
    }
    private var quietMode: Bool {
        get { defaults.bool(forKey: "quietMode") }
        set { defaults.set(newValue, forKey: "quietMode") }
    }
    private var currentSize: PetSize = .medium
    private var currentChonk: PetChonk = .normal
    private var currentStyle: PetStyle = .chonky

    private var bubbleTimer: TimeInterval = 0
    private var bubbleLockedUntil: TimeInterval = 0
    private var noteCountdown: TimeInterval = 40
    private var lateNightCheckCountdown: TimeInterval = 18
    private var petStreakCount: Int = 0
    private var lastPetTime: TimeInterval = 0
    private var sleepWakeCount: Int = 0
    private var totalPets: Int {
        get { defaults.integer(forKey: "totalPets") }
        set { defaults.set(newValue, forKey: "totalPets") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NotesStore.ensureNotesFile()
        loadResources()
        setupPanel()
        setupStatusBar()
        setupGlobalHotkey()
        startLoop()

        if !quietMode {
            showBubble(NotesStore.timeAwareNote() ?? "una!! 💛", duration: 3.0)
        }
        promptAutoLaunchIfFirstRun()
    }

    private func promptAutoLaunchIfFirstRun() {
        guard !defaults.bool(forKey: "didPromptAutoLaunch") else { return }
        defaults.set(true, forKey: "didPromptAutoLaunch")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self = self, !self.isLaunchAtLoginEnabled() else { return }
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "una!! Usagi moved in 💛"
            alert.informativeText = "Want Usagi to wake up automatically whenever you turn on your Mac?"
            alert.addButton(withTitle: "Yes, keep Usagi 24/7")
            alert.addButton(withTitle: "Maybe later")
            if alert.runModal() == .alertFirstButtonReturn {
                self.toggleLaunchAtLogin()
            }
        }
    }

    private func setupGlobalHotkey() {
        let handler: (NSEvent) -> Void = { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == [.control, .option, .command],
               event.charactersIgnoringModifiers?.lowercased() == "u" {
                DispatchQueue.main.async {
                    self?.toggleManualHide()
                }
            }
        }
        NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handler)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handler(event)
            return event
        }
    }

    private func loadAsset(_ name: String) -> SpriteAsset? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let data = try? Data(contentsOf: url),
              let img = NSImage(data: data) else {
            return nil
        }
        return SpriteAsset(image: img, bitmap: NSBitmapImageRep(data: data))
    }

    private func loadResources() {
        let normalMap: [(PetAction, String)] = [
            (.idle, "usagi-idle"),
            (.walk, "usagi-idle"),
            (.sleep, "usagi-sleep"),
            (.eat, "usagi-eat"),
            (.happy, "usagi-happy"),
            (.dangle, "usagi-dangle"),
            (.zoomies, "usagi-happy"),
            (.spin, "usagi-happy"),
            (.roll, "usagi-idle"),
            (.peek, "usagi-idle"),
            (.hydrate, "usagi-drink"),
            (.music, "usagi-happy"),
            (.crush, "usagi-crush"),
        ]
        for (act, name) in normalMap {
            if let asset = loadAsset(name) { normalSprites[act] = asset }
        }

        let chonkyMap: [(PetAction, String)] = [
            (.idle, "usagi-chonky-idle"),
            (.walk, "usagi-chonky-idle"),
            (.sleep, "usagi-chonky-sleep"),
            (.eat, "usagi-chonky-eat"),
            (.happy, "usagi-chonky-happy"),
            (.dangle, "usagi-chonky-dangle"),
            (.zoomies, "usagi-chonky-happy"),
            (.spin, "usagi-chonky-happy"),
            (.roll, "usagi-chonky-idle"),
            (.peek, "usagi-chonky-idle"),
            (.hydrate, "usagi-chonky-drink"),
            (.music, "usagi-chonky-happy"),
            (.crush, "usagi-crush"),
        ]
        for (act, name) in chonkyMap {
            if let asset = loadAsset(name) { chonkySprites[act] = asset }
        }

        chonkyBlinkAsset = loadAsset("usagi-chonky-blink")
        chonkyWalk1 = loadAsset("usagi-chonky-walk1")
        chonkyWalk2 = loadAsset("usagi-chonky-walk2")
        chonkyEat2 = loadAsset("usagi-chonky-eat2")

        if let voiceURL = Bundle.main.url(forResource: "usagi-voice", withExtension: "mp3") {
            voicePlayer = try? AVAudioPlayer(contentsOf: voiceURL)
            voicePlayer?.volume = 0.45
            voicePlayer?.prepareToPlay()
        }
    }

    private func windowDimensions(for size: PetSize, chonk: PetChonk) -> NSSize {
        let s = size.rawValue
        return NSSize(width: max(250, s * chonk.rawValue * 1.9), height: s + 64)
    }

    private func setupPanel() {
        if let saved = defaults.string(forKey: "petSize") {
            if saved == "small" { currentSize = .small }
            else if saved == "large" { currentSize = .large }
            else { currentSize = .medium }
        }
        if let savedChonk = defaults.string(forKey: "petChonk") {
            if savedChonk == "fat" { currentChonk = .fat }
            else if savedChonk == "megaFat" { currentChonk = .megaFat }
            else { currentChonk = .normal }
        }
        if let savedStyle = defaults.string(forKey: "petStyle"),
           let parsed = PetStyle(rawValue: savedStyle) {
            currentStyle = parsed
        }

        let dims = windowDimensions(for: currentSize, chonk: currentChonk)
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        posX = screenFrame.midX - dims.width / 2
        posY = screenFrame.minY
        currentFloorY = screenFrame.minY

        panel = PetPanel(
            contentRect: NSRect(x: posX, y: posY, width: dims.width, height: dims.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = floatAboveWindows ? .floating : .normal
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false

        petView = PetView(frame: NSRect(origin: .zero, size: dims))
        petView.petSize = currentSize.rawValue
        petView.chonkFactor = currentChonk.rawValue
        petView.currentAsset = sprites[.idle]

        petView.onPetClicked = { [weak self] in self?.handlePetClick() }
        petView.onDoubleClicked = { [weak self] in self?.handleDoubleClick() }
        petView.onDragStart = { [weak self] pt in self?.handleDragStart(pt) }
        petView.onDragMove = { [weak self] pt in self?.handleDragMove(pt) }
        petView.onDragEnd = { [weak self] in self?.handleDragEnd() }
        petView.contextMenuProvider = { [weak self] in self?.buildMenu() ?? NSMenu() }

        panel.contentView = petView
        panel.orderFrontRegardless()
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🐰"
        statusItem.button?.toolTip = "Usagi Desktop Pet"
        statusItem.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let header = NSMenuItem(title: "Usagi Desktop Pet 💛", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        menu.addItem(makeItem(manuallyHidden ? "Show Usagi 🐰  (⌃⌥⌘U)" : "Hide Usagi  (⌃⌥⌘U)", #selector(toggleManualHide)))
        menu.addItem(.separator())

        menu.addItem(makeItem("Pet Usagi 💛", #selector(menuPet)))
        menu.addItem(makeItem("Show Note 💌", #selector(menuLoveNote)))

        let actSub = NSMenu()
        actSub.addItem(makeItem("Walk Around", #selector(menuWalk)))
        actSub.addItem(makeItem("quick walkieee", #selector(menuZoomies)))
        actSub.addItem(makeItem("watch me do a flip", #selector(menuSpin)))
        actSub.addItem(makeItem("watch become an astronaut", #selector(menuRoll)))
        actSub.addItem(makeItem("Peek from Edge", #selector(menuPeek)))
        actSub.addItem(makeItem("paani peelo", #selector(menuHydrate)))
        actSub.addItem(makeItem("gaana bajaaoo", #selector(menuMusic)))
        actSub.addItem(makeItem("Feed Strawberry 🍓", #selector(menuEat)))
        actSub.addItem(makeItem("Nap Time", #selector(menuSleep)))
        actSub.addItem(makeItem("naach naach", #selector(menuHappy)))
        actSub.addItem(makeItem("crushing hachiwara", #selector(menuCrush)))
        let actItem = NSMenuItem(title: "Actions", action: nil, keyEquivalent: "")
        actItem.submenu = actSub
        menu.addItem(actItem)

        menu.addItem(.separator())

        let styleSub = NSMenu()
        let stChonky = makeItem("Chonky Usagi", #selector(setStyleChonky))
        let stNormal = makeItem("Normal Usagi", #selector(setStyleNormal))
        stChonky.state = currentStyle == .chonky ? .on : .off
        stNormal.state = currentStyle == .normal ? .on : .off
        styleSub.addItem(stChonky)
        styleSub.addItem(stNormal)
        let styleItem = NSMenuItem(title: "Style", action: nil, keyEquivalent: "")
        styleItem.submenu = styleSub
        menu.addItem(styleItem)

        let sizeSub = NSMenu()
        let sSmall = makeItem("Small", #selector(setSizeSmall))
        let sMed = makeItem("Medium", #selector(setSizeMedium))
        let sLarge = makeItem("Large", #selector(setSizeLarge))
        sSmall.state = currentSize == .small ? .on : .off
        sMed.state = currentSize == .medium ? .on : .off
        sLarge.state = currentSize == .large ? .on : .off
        sizeSub.addItem(sSmall)
        sizeSub.addItem(sMed)
        sizeSub.addItem(sLarge)
        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizeSub
        menu.addItem(sizeItem)

        let chonkSub = NSMenu()
        let cNorm = makeItem("Normal", #selector(setChonkNormal))
        let cFat = makeItem("Fat", #selector(setChonkFat))
        let cMega = makeItem("Mega Fat", #selector(setChonkMegaFat))
        cNorm.state = currentChonk == .normal ? .on : .off
        cFat.state = currentChonk == .fat ? .on : .off
        cMega.state = currentChonk == .megaFat ? .on : .off
        chonkSub.addItem(cNorm)
        chonkSub.addItem(cFat)
        chonkSub.addItem(cMega)
        let chonkItem = NSMenuItem(title: "Chonk", action: nil, keyEquivalent: "")
        chonkItem.submenu = chonkSub
        menu.addItem(chonkItem)

        let floatItem = makeItem("Float Above Windows", #selector(toggleFloat))
        floatItem.state = floatAboveWindows ? .on : .off
        menu.addItem(floatItem)

        let fsItem = makeItem("Auto-Hide in Fullscreen", #selector(toggleAutoHideFullscreen))
        fsItem.state = autoHideFullscreen ? .on : .off
        menu.addItem(fsItem)

        let followItem = makeItem("Follow Cursor 🐾", #selector(toggleFollowCursor))
        followItem.state = followCursor ? .on : .off
        menu.addItem(followItem)

        let quietItem = makeItem("Quiet Mode (No Bubbles)", #selector(toggleQuietMode))
        quietItem.state = quietMode ? .on : .off
        menu.addItem(quietItem)

        let soundItem = makeItem("Sound Effects", #selector(toggleSound))
        soundItem.state = soundEnabled ? .on : .off
        menu.addItem(soundItem)

        let loginItem = makeItem("Launch at Login", #selector(toggleLaunchAtLogin))
        loginItem.state = isLaunchAtLoginEnabled() ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(makeItem("Edit Notes...", #selector(editNotes)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit Usagi", #selector(quitApp), key: "q"))

        return menu
    }

    private func makeItem(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        item.target = self
        return item
    }

    // MARK: - Actions
    @objc private func toggleManualHide() {
        manuallyHidden.toggle()
        updateVisibility()
        statusItem.menu = buildMenu()
    }

    @objc private func menuPet() { handlePetClick() }
    @objc private func menuWalk() {
        currentFloorY = currentScreenFrame().minY
        switchAction(.walk, duration: 7.0)
    }
    @objc private func menuEat() {
        switchAction(.eat, duration: 7.5)
        showBubble("munch munch 🍓", duration: 2.5)
    }
    @objc private func menuSleep() {
        switchAction(.sleep, duration: 12.0)
        showBubble("sojaaao 💤", duration: 2.5)
    }
    @objc private func menuHappy() {
        switchAction(.happy, duration: 4.5)
        showBubble("aap bhi naachooo", duration: 2.5)
        playVoice()
    }
    @objc private func menuZoomies() {
        currentFloorY = currentScreenFrame().minY
        switchAction(.zoomies, duration: 4.5)
        showBubble("yayayayayay", duration: 2.0)
        playVoice()
    }
    @objc private func menuSpin() {
        switchAction(.spin, duration: 1.6)
        showBubble("bwhahahha", duration: 1.8)
    }
    @objc private func menuRoll() {
        currentFloorY = currentScreenFrame().minY
        switchAction(.roll, duration: 4.5)
        showBubble("zuiiiiiii", duration: 2.5)
    }
    @objc private func menuPeek() {
        currentFloorY = currentScreenFrame().minY
        switchAction(.peek, duration: 5.5)
        showBubble("tuhadi bhot yaad aundi aa", duration: 3.0)
    }
    @objc private func menuHydrate() {
        switchAction(.hydrate, duration: 6.0)
        showBubble("paani peelo", duration: 3.5)
    }
    @objc private func menuMusic() {
        switchAction(.music, duration: 7.0)
        showBubble("yay balle balle", duration: 2.5)
    }
    @objc private func menuCrush() {
        switchAction(.crush, duration: 5.5)
        showBubble("una!!", duration: 2.0)
        playVoice()
    }
    @objc private func menuLoveNote() {
        switchAction(.happy, duration: 3.5)
        showBubble(NotesStore.randomNote(), duration: 5.0)
        spawnHearts(count: 4)
        playVoice()
    }

    @objc private func setStyleChonky() { applyStyle(.chonky) }
    @objc private func setStyleNormal() { applyStyle(.normal) }

    private func applyStyle(_ style: PetStyle) {
        currentStyle = style
        defaults.set(style.rawValue, forKey: "petStyle")
        isBlinking = false
        petView.currentAsset = sprites[action] ?? sprites[.idle]
        petView.squashX = 1.15
        petView.squashY = 0.85
        statusItem.menu = buildMenu()
    }

    @objc private func setSizeSmall() { applySize(.small, key: "small") }
    @objc private func setSizeMedium() { applySize(.medium, key: "medium") }
    @objc private func setSizeLarge() { applySize(.large, key: "large") }

    private func applySize(_ size: PetSize, key: String) {
        currentSize = size
        defaults.set(key, forKey: "petSize")
        updatePanelDimensions()
    }

    @objc private func setChonkNormal() { applyChonk(.normal, key: "normal") }
    @objc private func setChonkFat() { applyChonk(.fat, key: "fat") }
    @objc private func setChonkMegaFat() { applyChonk(.megaFat, key: "megaFat") }

    private func applyChonk(_ chonk: PetChonk, key: String) {
        currentChonk = chonk
        defaults.set(key, forKey: "petChonk")
        petView.chonkFactor = chonk.rawValue
        updatePanelDimensions()
        petView.squashX = 1.15
        petView.squashY = 0.88
    }

    private func updatePanelDimensions() {
        let dims = windowDimensions(for: currentSize, chonk: currentChonk)
        petView.petSize = currentSize.rawValue
        petView.frame = NSRect(origin: .zero, size: dims)
        panel.setContentSize(dims)
        clampToScreen()
        statusItem.menu = buildMenu()
    }

    @objc private func toggleFloat() {
        floatAboveWindows.toggle()
        statusItem.menu = buildMenu()
    }

    @objc private func toggleAutoHideFullscreen() {
        autoHideFullscreen.toggle()
        checkFullscreenState()
        statusItem.menu = buildMenu()
    }

    @objc private func toggleFollowCursor() {
        followCursor.toggle()
        if followCursor {
            currentFloorY = currentScreenFrame().minY
            switchAction(.walk, duration: 999)
        } else {
            switchAction(.idle, duration: 3.0)
        }
        statusItem.menu = buildMenu()
    }

    @objc private func toggleQuietMode() {
        quietMode.toggle()
        if quietMode {
            petView.bubbleText = nil
            petView.bubbleAlpha = 0
            bubbleTimer = 0
        }
        statusItem.menu = buildMenu()
    }

    @objc private func toggleSound() {
        soundEnabled.toggle()
        if soundEnabled { playVoice() }
        statusItem.menu = buildMenu()
    }

    @objc private func editNotes() {
        NotesStore.ensureNotesFile()
        NSWorkspace.shared.open(NotesStore.notesFileURL)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Launch at Login
    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.usagipet.app.plist")
    }

    private func isLaunchAtLoginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    @objc private func toggleLaunchAtLogin() {
        let fm = FileManager.default
        if isLaunchAtLoginEnabled() {
            try? fm.removeItem(at: launchAgentURL)
        } else {
            let execPath = Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0]
            let plist: [String: Any] = [
                "Label": "com.usagipet.app",
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            let dir = launchAgentURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            (plist as NSDictionary).write(to: launchAgentURL, atomically: true)
        }
        statusItem.menu = buildMenu()
    }

    // MARK: - Direct Mouse Interactions
    private func handlePetClick() {
        petView.squashX = 1.20
        petView.squashY = 0.80

        let wasSleeping = (action == .sleep)
        if wasSleeping {
            sleepWakeCount += 1
            switchAction(.idle, duration: 3.5)
        }

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastPetTime > 7.0 {
            petStreakCount = 0
        }
        lastPetTime = now
        petStreakCount += 1
        totalPets += 1

        if totalPets % 50 == 0 {
            spawnHearts(count: 8, customIcons: ["♥️", "💛", "🌸"])
            switchAction(.happy, duration: 3.5)
            showBubble("main tuhanu bhot pyaar karda haan ♥️", duration: 4.5, lockFor: 4.2)
        } else if wasSleeping && sleepWakeCount >= 3 {
            sleepWakeCount = 0
            spawnHearts(count: 2)
            showBubble("sojaane dooo", duration: 3.2, lockFor: 3.0)
        } else if petStreakCount == 5 {
            spawnHearts(count: 3)
            showBubble("go easy there arshleen", duration: 3.4, lockFor: 3.0)
        } else if petStreakCount >= 10 {
            petStreakCount = 0
            spawnHearts(count: 6, customIcons: ["♥️", "💛", "🌸"])
            showBubble("reciprocated♥️", duration: 4.2, lockFor: 3.8)
        } else {
            spawnHearts(count: 3)
            if now >= bubbleLockedUntil {
                let lines = ["una!!", "yaha~", "puri!!", "💛", "ura!"]
                showBubble(lines.randomElement()!, duration: 2.0)
            }
        }
        playVoice()
    }

    private func handleDoubleClick() {
        switchAction(.happy, duration: 4.0)
        spawnHearts(count: 6)
        showBubble(NotesStore.randomNote(), duration: 4.5)
        playVoice()
    }

    private func handleDragStart(_ mouseScreen: NSPoint) {
        dragOffset = NSPoint(x: mouseScreen.x - posX, y: mouseScreen.y - posY)
        lastDragPoint = mouseScreen
        dragVelX = 0
        dragVelY = 0
        isFalling = false
        velX = 0
        velY = 0
        switchAction(.dangle, duration: 999)
    }

    private func handleDragMove(_ mouseScreen: NSPoint) {
        let dx = mouseScreen.x - lastDragPoint.x
        let dy = mouseScreen.y - lastDragPoint.y
        lastDragPoint = mouseScreen
        dragVelX = dragVelX * 0.65 + dx * 0.35
        dragVelY = dragVelY * 0.65 + dy * 0.35
        posX = mouseScreen.x - dragOffset.x
        posY = mouseScreen.y - dragOffset.y
        panel.setFrameOrigin(NSPoint(x: posX, y: posY))
    }

    private func handleDragEnd() {
        currentFloorY = findLandingFloorY()
        isFalling = true
        velX = max(-900, min(900, dragVelX * 26.0))
        velY = max(-600, min(800, dragVelY * 26.0))
        petView.rotationDeg = 0
        switchAction(.idle, duration: 3.5)
    }

    // Check if Usagi was dropped above an open window's top edge to perch on it!
    private func findLandingFloorY() -> CGFloat {
        let sf = currentScreenFrame()
        let dockFloor = sf.minY
        let fullH = NSScreen.screens.first?.frame.height ?? sf.maxY
        let centerX = posX + panel.frame.width / 2
        let currentBottom = posY

        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return dockFloor
        }

        var bestY = dockFloor
        let myPID = ProcessInfo.processInfo.processIdentifier

        for win in list {
            guard let layer = win[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = win[kCGWindowOwnerPID as String] as? Int32, pid != myPID,
                  let boundsDict = win[kCGWindowBounds as String] as? [String: Any],
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }
            // Convert CGWindow coordinates (top-left origin) to AppKit screen coordinates (bottom-left origin)
            let appKitTop = fullH - cgRect.origin.y
            if centerX >= cgRect.minX + 20 && centerX <= cgRect.maxX - 20 {
                if appKitTop <= currentBottom + 24 && appKitTop > bestY && appKitTop < sf.maxY - 60 {
                    bestY = appKitTop - 8
                }
            }
        }
        return bestY
    }

    // MARK: - Fullscreen Detection
    private func checkFullscreenState() {
        guard autoHideFullscreen else {
            if hiddenForFullscreen {
                hiddenForFullscreen = false
                updateVisibility()
            }
            return
        }

        let sf = currentScreenFullFrame()
        var isFull = false
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            let myPID = ProcessInfo.processInfo.processIdentifier
            for win in list {
                guard let layer = win[kCGWindowLayer as String] as? Int, layer == 0,
                      let pid = win[kCGWindowOwnerPID as String] as? Int32, pid != myPID,
                      let owner = win[kCGWindowOwnerName as String] as? String,
                      owner != "Dock" && owner != "Window Server",
                      let boundsDict = win[kCGWindowBounds as String] as? [String: Any],
                      let cgRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                    continue
                }
                if abs(cgRect.width - sf.width) < 4 && abs(cgRect.height - sf.height) < 4 {
                    isFull = true
                    break
                }
            }
        }

        if isFull != hiddenForFullscreen {
            hiddenForFullscreen = isFull
            updateVisibility()
        }
    }

    private func updateVisibility() {
        let shouldHide = manuallyHidden || hiddenForFullscreen
        panel.ignoresMouseEvents = shouldHide
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            panel.animator().alphaValue = shouldHide ? 0.0 : 1.0
        }
    }

    private func playVoice() {
        guard soundEnabled else { return }
        voicePlayer?.currentTime = 0
        voicePlayer?.play()
    }

    private func showBubble(_ text: String, duration: TimeInterval, lockFor: TimeInterval = 0) {
        petView.bubbleText = text
        petView.bubbleAlpha = 1.0
        bubbleTimer = duration
        if lockFor > 0 {
            bubbleLockedUntil = ProcessInfo.processInfo.systemUptime + lockFor
        }
    }

    private func spawnHearts(count: Int, customIcons: [String]? = nil) {
        let icons = customIcons ?? ["💛", "✨", "🌸", "🤍"]
        for _ in 0..<count {
            let p = Particle(
                text: icons.randomElement()!,
                x: petView.bounds.midX + CGFloat.random(in: -32...32),
                y: currentSize.rawValue * 0.72 + CGFloat.random(in: -10...14),
                vx: CGFloat.random(in: -18...18),
                vy: CGFloat.random(in: 28...52),
                life: 1.1,
                maxLife: 1.1,
                scale: CGFloat.random(in: 0.85...1.2)
            )
            petView.particles.append(p)
        }
    }

    private func switchAction(_ next: PetAction, duration: TimeInterval) {
        action = next
        actionTimer = duration
        animTime = 0
        petView.currentAsset = sprites[next] ?? sprites[.idle]
        petView.showHeadphones = (next == .music)
        petView.showWaterCup = false
        if next == .walk || next == .zoomies || next == .roll {
            walkDir = Bool.random() ? 1 : -1
            petView.facingLeft = walkDir < 0
        }
        if next == .peek {
            let sf = currentScreenFrame()
            let goLeft = Bool.random()
            posX = goLeft ? sf.minX - panel.frame.width * 0.22 : sf.maxX - panel.frame.width * 0.78
            petView.facingLeft = !goLeft
            petView.rotationDeg = goLeft ? -22 : 22
        } else if next != .dangle {
            petView.rotationDeg = 0
        }
    }

    private func pickNextAutonomousAction() {
        let sf = currentScreenFrame()
        // If perched on a window, stay idle/eat/sleep/music/hydrate instead of walking off
        if abs(posY - sf.minY) > 12 {
            let roll = Int.random(in: 0..<100)
            if roll < 30 { switchAction(.idle, duration: Double.random(in: 4.0...7.0)) }
            else if roll < 50 { switchAction(.eat, duration: Double.random(in: 5.0...8.0)) }
            else if roll < 70 { switchAction(.sleep, duration: Double.random(in: 7.0...12.0)) }
            else if roll < 85 { switchAction(.music, duration: Double.random(in: 5.0...8.0)) }
            else { switchAction(.hydrate, duration: Double.random(in: 5.0...7.0)) }
            return
        }

        let roll = Int.random(in: 0..<100)
        if roll < 26 {
            switchAction(.walk, duration: Double.random(in: 4.5...8.0))
        } else if roll < 40 {
            switchAction(.idle, duration: Double.random(in: 3.0...5.0))
        } else if roll < 52 {
            switchAction(.eat, duration: Double.random(in: 5.0...7.5))
        } else if roll < 64 {
            switchAction(.sleep, duration: Double.random(in: 7.0...11.0))
        } else if roll < 74 {
            switchAction(.music, duration: Double.random(in: 5.0...8.0))
        } else if roll < 83 {
            switchAction(.hydrate, duration: Double.random(in: 5.0...7.0))
            if !quietMode { showBubble("paani peelo", duration: 3.2) }
        } else if roll < 90 {
            switchAction(.zoomies, duration: Double.random(in: 3.0...4.5))
            if !quietMode { showBubble("yayayayayay", duration: 2.0) }
        } else if roll < 93 {
            switchAction(.roll, duration: Double.random(in: 3.0...4.5))
            if !quietMode { showBubble("zuiiiiiii", duration: 2.2) }
        } else if roll < 97 {
            switchAction(.spin, duration: 1.5)
            if !quietMode { showBubble("bwhahahha", duration: 1.8) }
        } else {
            switchAction(.crush, duration: 5.0)
        }
    }

    private func currentScreen() -> NSScreen {
        let center = NSPoint(x: posX + panel.frame.width / 2, y: posY + panel.frame.height / 2)
        for s in NSScreen.screens where s.frame.contains(center) {
            return s
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    private func currentScreenFrame() -> NSRect {
        return currentScreen().visibleFrame
    }

    private func currentScreenFullFrame() -> NSRect {
        return currentScreen().frame
    }

    private func clampToScreen() {
        let sf = currentScreenFrame()
        posX = max(sf.minX, min(sf.maxX - panel.frame.width, posX))
        posY = max(sf.minY, min(sf.maxY - panel.frame.height, posY))
        currentFloorY = max(sf.minY, currentFloorY)
        panel.setFrameOrigin(NSPoint(x: posX, y: posY))
    }

    // MARK: - 60fps Loop
    private func startLoop() {
        let dt: TimeInterval = 1.0 / 60.0
        Timer.scheduledTimer(withTimeInterval: dt, repeats: true) { [weak self] _ in
            self?.tick(dt: dt)
        }
    }

    private func tick(dt: TimeInterval) {
        animTime += dt
        fullscreenCheckTimer += dt
        if fullscreenCheckTimer >= 1.0 {
            fullscreenCheckTimer = 0
            checkFullscreenState()
        }

        let sf = currentScreenFrame()

        if isFalling {
            velY -= 1450 * CGFloat(dt)
            posX += velX * CGFloat(dt)
            posY += velY * CGFloat(dt)
            velX *= exp(-CGFloat(dt) * 2.2)

            if posX <= sf.minX + 4 {
                posX = sf.minX + 4
                velX = abs(velX) * 0.65
            } else if posX >= sf.maxX - panel.frame.width - 4 {
                posX = sf.maxX - panel.frame.width - 4
                velX = -abs(velX) * 0.65
            }

            if posY <= currentFloorY {
                posY = currentFloorY
                isFalling = false
                velX = 0
                velY = 0
                petView.squashX = 1.24
                petView.squashY = 0.76
            }
        }

        if action != .dangle && !isFalling {
            if followCursor {
                let mouseX = NSEvent.mouseLocation.x
                let myCenterX = posX + panel.frame.width / 2
                let diff = mouseX - myCenterX
                if abs(diff) > 28 {
                    if action != .walk {
                        switchAction(.walk, duration: 999)
                    }
                    walkDir = diff > 0 ? 1 : -1
                    petView.facingLeft = walkDir < 0
                } else if action == .walk {
                    switchAction(.idle, duration: 999)
                }
            } else {
                actionTimer -= dt
                if actionTimer <= 0 {
                    pickNextAutonomousAction()
                }
            }
        }

        noteCountdown -= dt
        if noteCountdown <= 0 {
            noteCountdown = Double.random(in: 55...115)
            if !quietMode && action != .sleep && action != .dangle && !manuallyHidden && !hiddenForFullscreen {
                showBubble(NotesStore.randomNote(), duration: 4.5)
                spawnHearts(count: 2)
            }
        }

        // 2 AM - 5 AM check-in: Usagi curls up and tells her to sleep
        lateNightCheckCountdown -= dt
        if lateNightCheckCountdown <= 0 {
            lateNightCheckCountdown = 900 // every 15 minutes
            let hour = Calendar.current.component(.hour, from: Date())
            if hour >= 2 && hour < 5 && action != .sleep && action != .dangle && !manuallyHidden && !hiddenForFullscreen {
                switchAction(.sleep, duration: 16.0)
                if !quietMode {
                    showBubble("arshleen sojaaao", duration: 4.5)
                }
            }
        }

        // Blink animation for Chonky Usagi idle/walk/peek
        if currentStyle == .chonky && (action == .idle || action == .walk || action == .peek) {
            blinkTimer -= dt
            if blinkTimer <= 0 {
                if isBlinking {
                    isBlinking = false
                    blinkTimer = Double.random(in: 2.4...4.6)
                    petView.currentAsset = sprites[action]
                } else {
                    isBlinking = true
                    blinkTimer = 0.16
                    petView.currentAsset = chonkyBlinkAsset ?? sprites[action]
                }
            }
        } else if isBlinking {
            isBlinking = false
            petView.currentAsset = sprites[action] ?? sprites[.idle]
        }

        switch action {
        case .idle:
            let breath = sin(animTime * 2.8)
            petView.bobY = breath * 2.0
            petView.squashX += (1.0 + breath * 0.032 - petView.squashX) * min(1, CGFloat(dt) * 10)
            petView.squashY += (1.0 - breath * 0.032 - petView.squashY) * min(1, CGFloat(dt) * 10)
        case .walk:
            posX += walkDir * walkSpeed * CGFloat(dt)
            if posX <= sf.minX + 8 {
                posX = sf.minX + 8
                walkDir = 1
                petView.facingLeft = false
            } else if posX >= sf.maxX - panel.frame.width - 8 {
                posX = sf.maxX - panel.frame.width - 8
                walkDir = -1
                petView.facingLeft = true
            }
            if currentStyle == .chonky && !isBlinking {
                let stepFrame = Int(animTime * 6.5) % 2 == 0
                petView.currentAsset = (stepFrame ? chonkyWalk1 : chonkyWalk2) ?? sprites[.walk]
            }
            let step = abs(sin(animTime * 9.5))
            let jiggle = cos(animTime * 19.0)
            petView.bobY = step * 9.5
            petView.rotationDeg = sin(animTime * 9.5) * 6.5
            petView.squashX += (1.0 + jiggle * 0.055 - petView.squashX) * min(1, CGFloat(dt) * 14)
            petView.squashY += (1.0 - jiggle * 0.055 - petView.squashY) * min(1, CGFloat(dt) * 14)
        case .sleep:
            let snore = sin(animTime * 1.6)
            petView.bobY = snore * 1.2
            petView.squashX += (1.0 + snore * 0.03 - petView.squashX) * min(1, CGFloat(dt) * 8)
            petView.squashY += (1.0 - snore * 0.03 - petView.squashY) * min(1, CGFloat(dt) * 8)
            if Int.random(in: 0..<38) == 0 {
                let zText = ["z", "Z", "💤"].randomElement()!
                let p = Particle(
                    text: zText,
                    x: petView.bounds.midX + CGFloat.random(in: 14...28),
                    y: currentSize.rawValue * 0.56,
                    vx: 10,
                    vy: 28,
                    life: 1.5,
                    maxLife: 1.5,
                    scale: 0.95
                )
                petView.particles.append(p)
            }
        case .eat:
            if currentStyle == .chonky {
                let chewFrame = Int(animTime * 4.2) % 2 == 1
                petView.currentAsset = (chewFrame ? chonkyEat2 : sprites[.eat]) ?? sprites[.eat]
            }
            let chew = sin(animTime * 13.0)
            petView.bobY = abs(chew) * 3.2
            petView.squashX += (1.0 + chew * 0.06 - petView.squashX) * min(1, CGFloat(dt) * 16)
            petView.squashY += (1.0 - chew * 0.06 - petView.squashY) * min(1, CGFloat(dt) * 16)
            if Int.random(in: 0..<60) == 0 {
                petView.particles.append(Particle(
                    text: "🍓",
                    x: petView.bounds.midX + CGFloat.random(in: -20...20),
                    y: currentSize.rawValue * 0.55,
                    vx: CGFloat.random(in: -14...14),
                    vy: 22,
                    life: 0.85,
                    maxLife: 0.85,
                    scale: 0.75
                ))
            }
        case .crush:
            let slam = abs(sin(animTime * 6.0))
            petView.bobY = slam * 18.0
            let impact = max(0, 1.0 - slam * 3.0)
            petView.squashX += (1.0 + impact * 0.16 - petView.squashX) * min(1, CGFloat(dt) * 18)
            petView.squashY += (1.0 - impact * 0.16 - petView.squashY) * min(1, CGFloat(dt) * 18)
            if Int.random(in: 0..<35) == 0 {
                petView.particles.append(Particle(
                    text: Bool.random() ? "💥" : "💢",
                    x: petView.bounds.midX + CGFloat.random(in: 12...36),
                    y: currentSize.rawValue * 0.45,
                    vx: CGFloat.random(in: 8...24),
                    vy: 24,
                    life: 0.7,
                    maxLife: 0.7,
                    scale: 0.85
                ))
            }
        case .happy:
            petView.bobY = abs(sin(animTime * 8.0)) * 14.0
            petView.rotationDeg = sin(animTime * 8.0) * 6.0
        case .zoomies:
            posX += walkDir * (walkSpeed * 3.1) * CGFloat(dt)
            if posX <= sf.minX + 8 {
                posX = sf.minX + 8
                walkDir = 1
                petView.facingLeft = false
            } else if posX >= sf.maxX - panel.frame.width - 8 {
                posX = sf.maxX - panel.frame.width - 8
                walkDir = -1
                petView.facingLeft = true
            }
            petView.bobY = abs(sin(animTime * 15.0)) * 16.0
            petView.rotationDeg = walkDir * -10.0
            if Int.random(in: 0..<10) == 0 {
                petView.particles.append(Particle(
                    text: "💨",
                    x: petView.bounds.midX - walkDir * 24,
                    y: 16,
                    vx: -walkDir * 28,
                    vy: 10,
                    life: 0.55,
                    maxLife: 0.55,
                    scale: 0.85
                ))
            }
        case .spin:
            let p = min(1.0, animTime / 1.2)
            petView.bobY = sin(p * .pi) * 58.0
            petView.rotationDeg = CGFloat(p * 360.0)
        case .roll:
            posX += walkDir * (walkSpeed * 1.45) * CGFloat(dt)
            if posX <= sf.minX + 8 {
                posX = sf.minX + 8
                walkDir = 1
                petView.facingLeft = false
            } else if posX >= sf.maxX - panel.frame.width - 8 {
                posX = sf.maxX - panel.frame.width - 8
                walkDir = -1
                petView.facingLeft = true
            }
            petView.bobY = abs(sin(animTime * 6.0)) * 4.0
            petView.rotationDeg += walkDir * -260.0 * CGFloat(dt)
        case .peek:
            petView.bobY = sin(animTime * 2.5) * 3.0
        case .hydrate:
            petView.bobY = abs(sin(animTime * 4.5)) * 3.0
            petView.rotationDeg = sin(animTime * 4.5) * 3.0
        case .music:
            petView.bobY = abs(sin(animTime * 6.0)) * 6.0
            petView.rotationDeg = sin(animTime * 3.0) * 6.5
            if Int.random(in: 0..<38) == 0 {
                let notes = ["🎵", "🎶", "✨"]
                petView.particles.append(Particle(
                    text: notes.randomElement()!,
                    x: petView.bounds.midX + CGFloat.random(in: -28...28),
                    y: currentSize.rawValue * 0.78,
                    vx: CGFloat.random(in: -14...14),
                    vy: 30,
                    life: 1.1,
                    maxLife: 1.1,
                    scale: 0.9
                ))
            }
        case .dangle:
            petView.bobY = 0
            petView.rotationDeg = max(-22, min(22, -dragVelX * 1.6))
        }

        petView.squashX += (1.0 - petView.squashX) * min(1, CGFloat(dt) * 12)
        petView.squashY += (1.0 - petView.squashY) * min(1, CGFloat(dt) * 12)

        if bubbleTimer > 0 {
            bubbleTimer -= dt
            if bubbleTimer < 0.35 {
                petView.bubbleAlpha = max(0, CGFloat(bubbleTimer / 0.35))
            }
            if bubbleTimer <= 0 {
                petView.bubbleText = nil
                petView.bubbleAlpha = 0
            }
        }

        for i in (0..<petView.particles.count).reversed() {
            petView.particles[i].x += petView.particles[i].vx * CGFloat(dt)
            petView.particles[i].y += petView.particles[i].vy * CGFloat(dt)
            petView.particles[i].life -= CGFloat(dt)
            if petView.particles[i].life <= 0 {
                petView.particles.remove(at: i)
            }
        }

        panel.setFrameOrigin(NSPoint(x: posX, y: posY))
        petView.needsDisplay = true
    }
}

// MARK: - Entry Point
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
