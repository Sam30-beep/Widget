import AppKit
import CoreGraphics
import CoreFoundation
import Foundation
import Darwin
import IOKit.ps
import ServiceManagement
import UniformTypeIdentifiers

// Adapted from SkyLightWindow (MIT), Copyright (c) 2025 Lakr Aream.
// Private API: optional and only called after a lock notification. No input capture.
final class LockSpace {
    typealias Connection = @convention(c) () -> Int32
    typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
    typealias Show = @convention(c) (Int32, CFArray) -> Void
    typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Void
    private let handle: UnsafeMutableRawPointer
    private let connection: Int32
    private let space: Int32
    private let add: Add
    private let show: Show
    private let hide: Show?
    init?() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW | RTLD_LOCAL) else { return nil }
        guard let a = dlsym(h, "SLSMainConnectionID"), let b = dlsym(h, "SLSSpaceCreate"),
              let c = dlsym(h, "SLSSpaceSetAbsoluteLevel"), let d = dlsym(h, "SLSShowSpaces"),
              let e = dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { dlclose(h); return nil }
        let cid = unsafeBitCast(a, to: Connection.self)()
        guard cid > 0 else { dlclose(h); return nil }
        let sid = unsafeBitCast(b, to: Create.self)(cid, 1, 0)
        guard sid > 0 else { dlclose(h); return nil }
        guard unsafeBitCast(c, to: Level.self)(cid, sid, 400) == 0 else { dlclose(h); return nil }
        handle = h; connection = cid; space = sid
        add = unsafeBitCast(e, to: Add.self); show = unsafeBitCast(d, to: Show.self)
        hide = dlsym(h, "SLSHideSpaces").map { unsafeBitCast($0, to: Show.self) }
    }
    func attach(_ window: NSWindow) -> Bool {
        guard window.windowNumber > 0 else { return false }
        show(connection, [NSNumber(value: space)] as CFArray)
        add(connection, space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
        return true
    }
    func conceal() { if let hide = hide { hide(connection, [NSNumber(value: space)] as CFArray) } }
    // Keep the library loaded for the lifetime of this process, as in upstream.
}

struct Widget: Codable {
    var id: String
    var kind: String
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var font: String?
    var size: Double?
    var foreground: String?
    var background: String?
    var opacity: Double?
    var text: String?
    var format: String?
    var radius: Double?
    var weight: Double? = nil
    var italic: Bool? = nil
    var alignment: String? = nil
    var verticalAlignment: String? = nil
    var tracking: Double? = nil
    var lineSpacing: Double? = nil
    var padding: Double? = nil
    var textOpacity: Double? = nil
    var borderWidth: Double? = nil
    var shadow: Double? = nil
    var autoFit: Bool? = nil
    var lyricOffset: Double? = nil
    // Optional for backward compatibility with existing skin JSON.
    var positionLocked: Bool? = nil
}

let configFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/SAM Widget Studio V2", isDirectory: true)
func configURL(_ locked: Bool) -> URL { configFolder.appendingPathComponent(locked ? "lock.json" : "desktop.json") }

func color(_ hex: String?, fallback: NSColor, alpha: CGFloat = 1) -> NSColor {
    guard let hex = hex else { return fallback.withAlphaComponent(alpha) }
    let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    guard s.count == 6, let n = UInt32(s, radix: 16) else { return fallback.withAlphaComponent(alpha) }
    return NSColor(srgbRed: CGFloat((n >> 16) & 255)/255, green: CGFloat((n >> 8) & 255)/255, blue: CGFloat(n & 255)/255, alpha: alpha)
}
// All display formatting happens on the main thread. Bound the formatter cache.
private var dateFormatters: [String:DateFormatter] = [:]
func formatted(_ format: String) -> String {
    let key = Locale.current.identifier + "|" + TimeZone.current.identifier + "|" + format
    if let f = dateFormatters[key] { return f.string(from:Date()) }
    if dateFormatters.count >= 24 { dateFormatters.removeAll() }
    let f = DateFormatter(); f.locale = Locale.current; f.timeZone = .current; f.dateFormat = format
    dateFormatters[key] = f
    return f.string(from:Date())
}
func battery() -> String {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return "Battery unavailable" }
    for source in sources {
        guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              let current = d[kIOPSCurrentCapacityKey] as? NSNumber,
              let maximum = d[kIOPSMaxCapacityKey] as? NSNumber, maximum.doubleValue > 0 else { continue }
        let percent = Int((100 * current.doubleValue / maximum.doubleValue).rounded())
        let charging = (d[kIOPSIsChargingKey] as? Bool) == true
        return "\(percent)%" + (charging ? "  ⚡" : "")
    }
    return "Battery unavailable"
}
func disk() -> String {
    guard let d = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
          let free = d[.systemFreeSize] as? NSNumber else { return "Storage unavailable" }
    return ByteCountFormatter.string(fromByteCount: free.int64Value, countStyle: .file) + " free"
}

// LyricLine supplied by the MIT-licensed AppleMusicLyrics models.
func readLyrics(_ url: URL) -> [LyricLine] {
    guard let data = try? Data(contentsOf: url), data.count < 1_000_000,
          let source = String(data: data, encoding: .utf8) else { return [] }
    return UniversalLyrics.parse(source)
}
func widgetFont(_ w:Widget, size:CGFloat) -> NSFont {
    let traits: NSFontTraitMask = w.italic == true ? .italicFontMask : []
    let weight = Int(min(14,max(1,w.weight ?? 5)))
    return NSFontManager.shared.font(withFamily:w.font ?? "Helvetica Neue",traits:traits,weight:weight,size:size)
        ?? NSFont(name:w.font ?? "Helvetica Neue",size:size) ?? NSFont.systemFont(ofSize:size)
}

final class WidgetView: NSView {
    var widget: Widget
    // SAM V2.8.1 compact music header
    var heldMusicTitle = ""
    var musicText = "Apple Music not running"
    // SAM V2.8 minimal menu and persistent lyrics
    var musicAppOpen = false
    var musicProgress: Double = 0
    var musicDuration: Double = 0
    var musicElapsed: Double = 0
    var musicHasTrack = false
    var musicPlaying = false
    private var scrubFraction: Double?
    private var timelineReserve: CGFloat { passive ? 36 : 58 }
    private var timelineTrack: NSRect { NSRect(x:12,y:max(3,bounds.height-timelineReserve+4),width:max(1,bounds.width-24),height:3) }
    private var timelineHit: NSRect { timelineTrack.insetBy(dx:-6,dy:-8) }
    private func updateScrub(_ point:NSPoint) {
        scrubFraction = Double(min(1,max(0,(point.x-timelineTrack.minX)/timelineTrack.width)))
        needsDisplay = true
    }
    private func timeLabel(_ value:Double) -> String {
        guard value.isFinite else { return "0:00" }
        let t = Int(max(0,min(359999,value)))
        return t >= 3600 ? String(format:"%d:%02d:%02d",t/3600,(t/60)%60,t%60) : String(format:"%d:%02d",t/60,t%60)
    }
    var lyricLines: [LyricLine] = []
    var playbackPosition: Double = 0
    var lyricAvailable = false
    var lyricStatus = "Open Lyrics in Apple Music to load this song"
    var exactLyricTiming = false
    var lyricFileKey = ""
    var lyricFileStamp: Date?
    func setLyrics(url:URL?,position:Double) {
        playbackPosition = position; exactLyricTiming = false
        let key = url?.path ?? ""
        let stamp = url.flatMap { try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate }
        if key != lyricFileKey || stamp != lyricFileStamp {
            lyricFileKey = key; lyricFileStamp = stamp
            lyricLines = url.map(readLyrics) ?? []
        }
        lyricAvailable = !lyricLines.isEmpty
        lyricStatus = "No timed lyrics in this LRC file"
    }
    func setAppleLyrics(_ document: LyricsDocument, position: Double, status: String) {
        lyricFileKey = ""; lyricFileStamp = nil
        playbackPosition = position; lyricLines = document.lines
        lyricAvailable = !lyricLines.isEmpty; exactLyricTiming = document.wordTiming == .exact
        lyricStatus = status
    }
    var artwork: NSImage?
    lazy var photo: NSImage? = widget.text.flatMap { NSImage(contentsOfFile: NSString(string:$0).expandingTildeInPath) }
    var weatherText = "Set latitude,longitude in editor"
    var musicAction: ((String) -> Void)?
    var passive = true
    // No callback is installed for windows on the real lock screen.
    var widgetMenuAction: ((String) -> Void)?
    // SAM V2.5 direct drag and position lock
    // Only normal desktop / unlocked preview windows get this callback.
    var positionAction: ((NSPoint, Bool) -> Void)?
    var guideEndAction: (() -> Void)?
    var resizeDraggingCorner: Bool { resizingFromCorner }
    private var pressPoint: NSPoint?
    private var pressOrigin: NSPoint = .zero
    private var crossedDragThreshold = false
    private var pendingMusicAction: String?
    // SAM V2.7 live resize — enabled only on an unlocked editable window.
    var resizeOriginal: Widget? { didSet { needsDisplay = true } }
    var resizeAction: ((NSRect) -> Void)?
    private var resizeStartFrame: NSRect?
    private var resizingFromCorner = false
    private var editButton: String?
    private var handleRect: NSRect { NSRect(x:max(0,bounds.width-26),y:max(0,bounds.height-26),width:26,height:26) }
    private var doneRect: NSRect { NSRect(x:max(0,bounds.width-62),y:4,width:58,height:22) }
    private var cancelRect: NSRect { NSRect(x:4,y:4,width:58,height:22) }
    private func drawResizeChrome() {
        guard resizeOriginal != nil else { return }
        let accent = NSColor.systemOrange
        let outline = NSBezierPath(roundedRect:bounds.insetBy(dx:2,dy:2),xRadius:12,yRadius:12)
        accent.setStroke(); outline.lineWidth = 2; outline.stroke()
        let grip = NSBezierPath(roundedRect:handleRect.insetBy(dx:3,dy:3),xRadius:7,yRadius:7)
        accent.setFill(); grip.fill()
        NSColor.white.setStroke()
        let line = NSBezierPath(); line.move(to:NSPoint(x:handleRect.maxX-18,y:handleRect.maxY-7)); line.line(to:NSPoint(x:handleRect.maxX-7,y:handleRect.maxY-7)); line.line(to:NSPoint(x:handleRect.maxX-7,y:handleRect.maxY-18)); line.lineWidth=2.5; line.stroke()
        if bounds.width >= 132 && bounds.height >= 60 {
            let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center
            for (r,title) in [(cancelRect,"Cancel"),(doneRect,"Done")] {
                let bg = NSBezierPath(roundedRect:r,xRadius:10,yRadius:10)
                (title == "Done" ? accent : NSColor.black.withAlphaComponent(0.8)).setFill(); bg.fill()
                (title as NSString).draw(in:r.insetBy(dx:2,dy:3),withAttributes:[.font:NSFont.systemFont(ofSize:11,weight:.semibold),.foregroundColor:NSColor.white,.paragraphStyle:paragraph])
            }
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { widgetMenuAction != nil }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard widgetMenuAction != nil else { return nil }
        let menu = NSMenu(title: widget.kind.capitalized)
        func menuItem(_ title:String,_ command:String) -> NSMenuItem {
            let item = NSMenuItem(title:title,action:#selector(widgetMenuSelected(_:)),keyEquivalent:"")
            item.target = self; item.representedObject = command; return item
        }
        if resizeOriginal != nil {
            menu.addItem(menuItem("Done — Save Size & Position","finishResize"))
            menu.addItem(menuItem("Cancel — Restore Original","cancelResize"))
            return menu
        }
        menu.addItem(menuItem("Edit Widget…","quick"))
        let sizes = NSMenu(title:"Size")
        for (title,command) in [("Small","sizeSmall"),("Medium","sizeMedium"),("Large","sizeLarge"),("Custom…","directResize")] {
            let item = menuItem(title,command); item.isEnabled = widget.positionLocked != true; sizes.addItem(item)
        }
        sizes.autoenablesItems = false
        let sizeItem = NSMenuItem(title:"Size",action:nil,keyEquivalent:""); sizeItem.submenu = sizes; menu.addItem(sizeItem)
        let positionItem = menuItem(widget.positionLocked == true ? "Unlock Position" : "Lock Position","positionLock")
        menu.addItem(positionItem)
        menu.addItem(.separator())
        menu.addItem(menuItem("Remove Widget…","remove"))
        return menu
    }
    @objc private func widgetMenuSelected(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? String, let action = widgetMenuAction else { return }
        // Finish menu tracking before rebuilding the widget windows.
        DispatchQueue.main.async { action(command) }
    }
    private func musicButton(at point: NSPoint) -> String? {
        guard !passive, widget.kind == "music", bounds.contains(point) else { return nil }
        // Transport remains available even when Music is not running.
        guard point.y >= bounds.height - 29 else { return nil }
        return point.x < bounds.width / 3 ? "previous track" : point.x > bounds.width * 2 / 3 ? "next track" : "playpause"
    }
    override func mouseDown(with event: NSEvent) {
        pressPoint = nil; crossedDragThreshold = false; pendingMusicAction = nil; scrubFraction = nil
        guard let win = window, widgetMenuAction != nil else { return }
        pressPoint = NSEvent.mouseLocation; pressOrigin = win.frame.origin
        if resizeOriginal != nil {
            let point = convert(event.locationInWindow,from:nil)
            resizeStartFrame = win.frame; resizingFromCorner = handleRect.contains(point); editButton = nil
            if bounds.width >= 132 && bounds.height >= 60 {
                if doneRect.contains(point) { editButton = "finishResize" }
                else if cancelRect.contains(point) { editButton = "cancelResize" }
            }
            return
        }
        let point = convert(event.locationInWindow,from:nil)
        if !passive, widget.kind == "music", musicAppOpen, musicHasTrack, musicDuration > 0, timelineHit.contains(point) {
            updateScrub(point); return
        }
        pendingMusicAction = musicButton(at:point)
    }
    override func mouseDragged(with event: NSEvent) {
        if scrubFraction != nil { updateScrub(convert(event.locationInWindow,from:nil)); return }
        guard let start = pressPoint else { return }
        let now = NSEvent.mouseLocation, dx = now.x - start.x, dy = now.y - start.y
        if dx*dx + dy*dy >= 16 { crossedDragThreshold = true; pendingMusicAction = nil }
        if resizeOriginal != nil {
            guard editButton == nil, crossedDragThreshold, let frame = resizeStartFrame else { return }
            var proposed = frame
            if resizingFromCorner {
                proposed.size.width = max(80,frame.width+dx)
                proposed.size.height = max(40,frame.height-dy)
                proposed.origin.y = frame.maxY-proposed.height
            } else { proposed.origin.x += dx; proposed.origin.y += dy }
            resizeAction?(proposed); return
        }
        guard crossedDragThreshold, widget.positionLocked != true else { return }
        positionAction?(NSPoint(x: pressOrigin.x + dx, y: pressOrigin.y + dy), false)
    }
    override func mouseUp(with event: NSEvent) {
        defer { guideEndAction?() }
        if scrubFraction != nil {
            updateScrub(convert(event.locationInWindow,from:nil))
            let fraction = scrubFraction ?? 0; scrubFraction = nil; pressPoint = nil
            crossedDragThreshold = false; pendingMusicAction = nil
            if musicAppOpen && musicHasTrack && musicDuration > 0 { musicAction?("seek:" + String(fraction * musicDuration)) }
            needsDisplay = true; return
        }
        let start = pressPoint, dragged = crossedDragThreshold, button = pendingMusicAction
        if resizeOriginal != nil {
            let command = editButton
            pressPoint = nil; resizeStartFrame = nil; editButton = nil; crossedDragThreshold = false; pendingMusicAction = nil
            if !dragged, let command = command, let action = widgetMenuAction { DispatchQueue.main.async { action(command) } }
            return
        }
        pressPoint = nil; crossedDragThreshold = false; pendingMusicAction = nil
        guard let start = start else { return }
        let now = NSEvent.mouseLocation, dx = now.x - start.x, dy = now.y - start.y
        if dragged || dx*dx + dy*dy >= 16 {
            if widget.positionLocked != true {
                positionAction?(NSPoint(x: pressOrigin.x + dx, y: pressOrigin.y + dy), true)
            }
        } else if let button = button, button == musicButton(at: convert(event.locationInWindow, from: nil)) {
            musicAction?(button)
        }
    }
    var editing = false { didSet { needsDisplay = true } }
    init(_ widget: Widget, frame: NSRect) { self.widget = widget; super.init(frame: frame) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { editing }
    override func draw(_ dirtyRect: NSRect) {
        defer { drawResizeChrome() }
        let w = widget
        let alpha = CGFloat(min(1, max(0, w.opacity ?? 0.85)))
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let corner = CGFloat(min(50, max(0, w.radius ?? 20)))
        let path = NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner)
        color(w.background, fallback: .black, alpha: alpha).setFill(); path.fill()
        if (w.borderWidth ?? 0) > 0 { color(w.foreground,fallback:.white,alpha:0.35).setStroke(); path.lineWidth = CGFloat(min(12,max(0,w.borderWidth ?? 0))); path.stroke() }
        if editing { NSColor.systemOrange.setStroke(); path.lineWidth = 2; path.stroke() }
        let value: String
        var activeLyric: LyricLine?
        switch w.kind.lowercased() {
        case "clock": value = formatted(w.format ?? "HH:mm")
        case "date": value = formatted(w.format ?? "EEEE, d MMMM")
        case "battery": value = battery()
        case "storage": value = disk()
        case "music": value = musicText
        case "lyrics":
            if lyricAvailable {
                let t = playbackPosition + (w.lyricOffset ?? 0)
                let i = lyricLines.lastIndex(where: { $0.time <= t })
                activeLyric = i.map { lyricLines[$0] }
                value = activeLyric?.text ?? "…"
            } else { value = lyricStatus }
        case "weather": value = weatherText
        case "calendar": value = formatted("MMMM yyyy\nEEEE, d")
        case "photo":
            if let image = photo, image.size.width > 0, image.size.height > 0 {
                NSGraphicsContext.saveGraphicsState(); path.addClip()
                let factor = max(rect.width / image.size.width, rect.height / image.size.height)
                let size = NSSize(width: image.size.width * factor, height: image.size.height * factor)
                image.draw(in: NSRect(x: rect.midX-size.width/2, y: rect.midY-size.height/2, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                NSGraphicsContext.restoreGraphicsState(); return
            }
            value = "Select a photo in the editor"
        default: value = w.text ?? "Your text here"
        }
        let size = CGFloat(min(320, max(8, w.size ?? 24)))
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = w.alignment == "left" ? .left : w.alignment == "right" ? .right : .center; paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = CGFloat(min(50,max(0,w.lineSpacing ?? 0)))
        let ink = color(w.foreground, fallback:.white, alpha:CGFloat(min(1,max(0,w.textOpacity ?? 1))))
        var attrs: [NSAttributedString.Key: Any] = [.font: widgetFont(w,size:size), .foregroundColor:ink, .paragraphStyle:paragraph, .kern:CGFloat(min(30,max(-5,w.tracking ?? 0)))]
        if (w.shadow ?? 0) > 0 { let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.65); shadow.shadowBlurRadius = CGFloat(min(30,max(0,w.shadow ?? 0))); shadow.shadowOffset = NSSize(width:0,height:-1); attrs[.shadow] = shadow }
        let pad = CGFloat(min(max(0,w.padding ?? 12),Double(max(0,min(rect.width,rect.height)/2-2))))
        var content = rect.insetBy(dx:pad,dy:pad/2)
        if w.kind == "music" && musicDuration > 0 {
            let reserve = timelineReserve
            content.size.height = max(1, content.height - reserve)
            if let image = artwork, content.width > 145, content.height > 24 {
                let side = min(content.height, 64)
                image.draw(in: NSRect(x: content.minX, y: content.midY-side/2, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                content.origin.x += side + 8; content.size.width -= side + 8
            }
            let track = timelineTrack
            let fraction = max(0,min(1,scrubFraction ?? musicProgress))
            NSColor.white.withAlphaComponent(0.23).setFill(); NSBezierPath(roundedRect:track,xRadius:1.5,yRadius:1.5).fill()
            var progress = track; progress.size.width *= CGFloat(fraction)
            let tint = color(w.foreground, fallback:.white); tint.setFill(); NSBezierPath(roundedRect:progress,xRadius:1.5,yRadius:1.5).fill()
            if !passive && musicHasTrack { let dot:CGFloat = scrubFraction == nil ? 7 : 12; NSBezierPath(ovalIn:NSRect(x:progress.maxX-dot/2,y:track.midY-dot/2,width:dot,height:dot)).fill() }
            let elapsed = scrubFraction.map{$0 * musicDuration} ?? musicElapsed
            let timerFont = NSFont.monospacedDigitSystemFont(ofSize:10,weight:.regular)
            let left = NSMutableParagraphStyle(); left.alignment = .left
            let right = NSMutableParagraphStyle(); right.alignment = .right
            let y = track.maxY + 4
            (timeLabel(elapsed) as NSString).draw(in:NSRect(x:track.minX,y:y,width:track.width/2,height:13),withAttributes:[.font:timerFont,.foregroundColor:tint.withAlphaComponent(0.85),.paragraphStyle:left])
            (timeLabel(musicDuration) as NSString).draw(in:NSRect(x:track.midX,y:y,width:track.width/2,height:13),withAttributes:[.font:timerFont,.foregroundColor:tint.withAlphaComponent(0.85),.paragraphStyle:right])
        }
        if w.kind == "music" && !passive {
            if musicDuration <= 0 { content.size.height = max(1,content.height - 30) }
            let controls: [String] = ["◀◀", musicAppOpen && musicPlaying ? "Ⅱ" : "▶", "▶▶"]
                let buttonParagraph = NSMutableParagraphStyle(); buttonParagraph.alignment = .center
                for (i, title) in controls.enumerated() {
                    (title as NSString).draw(in: NSRect(x: CGFloat(i)*bounds.width/3, y: bounds.height-29, width: bounds.width/3, height: 24), withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: color(w.foreground, fallback: .white), .paragraphStyle: buttonParagraph])
                }
        }
        if w.kind == "music" {
            let source = musicHasTrack ? musicText : heldMusicTitle
            let lines = source.components(separatedBy:"\n").filter { !$0.isEmpty }
            let idleLabel = "Now Playing"
            if musicDuration <= 0 && !musicHasTrack && !lines.isEmpty && content.height >= 48 && content.width >= 100 {
                if let image = artwork, content.width >= 150 {
                    let side = min(54,content.height-20)
                    image.draw(in:NSRect(x:content.minX,y:content.minY+(content.height-side-20)/2,width:side,height:side),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
                    content.origin.x += side+8; content.size.width -= side+8
                }
            }
            var display = Array(lines.prefix(2))
            if display.isEmpty { display = [idleLabel] }
            let count = CGFloat(display.count)
            let available = max(1,content.height)
            let lineHeight = available / count
            let single = NSMutableParagraphStyle(); single.alignment = paragraph.alignment; single.lineBreakMode = .byTruncatingTail
            let maximum = min(size, max(1,lineHeight * 0.70))
            let baseFont = widgetFont(w,size:maximum)
            let usedHeight = min(available,ceil(max(baseFont.ascender-baseFont.descender+baseFont.leading,maximum))+2)
            let totalHeight = min(available,usedHeight*count)
            let startY = w.verticalAlignment == "top" ? content.minY : w.verticalAlignment == "bottom" ? content.maxY-totalHeight : content.midY-totalHeight/2
            let rowHeight = totalHeight/count
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect:content).addClip()
            for (i,line) in display.enumerated() {
                var rowAttrs = attrs
                let secondary = i > 0 || !musicHasTrack && display.count == 1
                rowAttrs[.font] = widgetFont(w,size:secondary ? maximum*0.88 : maximum)
                rowAttrs[.paragraphStyle] = single
                rowAttrs[.foregroundColor] = secondary ? ink.withAlphaComponent(ink.alphaComponent*0.83) : ink
                let row = NSRect(x:content.minX,y:startY+CGFloat(i)*rowHeight,width:content.width,height:rowHeight)
                (line as NSString).draw(with:row,options:[.usesLineFragmentOrigin,.usesFontLeading,.truncatesLastVisibleLine],attributes:rowAttrs,context:nil)
            }
            NSGraphicsContext.restoreGraphicsState()
            return
        }
        var string = NSAttributedString(string:value,attributes:attrs)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin,.usesFontLeading]
        if w.autoFit ?? (w.kind == "clock" || w.kind == "lyrics") {
            var fit = size
            for _ in 0..<30 {
                let measured = string.boundingRect(with:NSSize(width:max(1,content.width),height:10000),options:options)
                if measured.height <= content.height && measured.width <= content.width { break }
                fit = max(8,fit*0.90); attrs[.font] = widgetFont(w,size:fit); string = NSAttributedString(string:value,attributes:attrs)
                if fit <= 8 { break }
            }
        }
        // Highlight words only when the source provides exact timing.
        if exactLyricTiming, let line = activeLyric, !line.words.isEmpty,
           line.words.map(\.text).joined() == value {
            let highlighted = NSMutableAttributedString(attributedString:string)
            let dim = ink.withAlphaComponent(ink.alphaComponent * 0.38)
            let t = playbackPosition + (w.lyricOffset ?? 0)
            var cursor = 0
            for word in line.words {
                let length = (word.text as NSString).length
                if t < word.start { highlighted.addAttribute(.foregroundColor,value:dim,range:NSRange(location:cursor,length:length)) }
                cursor += length
            }
            string = highlighted
        }
        let measured = string.boundingRect(with: NSSize(width:max(1,content.width),height:10000), options: options)
        let height = min(content.height, ceil(measured.height) + 2)
        NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: content).addClip()
        let textY = w.verticalAlignment == "top" ? content.minY : w.verticalAlignment == "bottom" ? content.maxY-height : content.midY-height/2
        string.draw(with: NSRect(x: content.minX, y: textY, width: content.width, height: height), options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
    }
}


// SAM V2.9 mouse-drag alignment guides. Coordinates use AppKit screen space.
struct DragAlignment {
    static func anchors(_ r:NSRect, horizontal:Bool) -> [CGFloat] {
        horizontal ? [r.minX,r.midX,r.maxX] : [r.minY,r.midY,r.maxY]
    }
    static func targets(_ area:NSRect, peers:[NSRect], horizontal:Bool) -> [CGFloat] {
        anchors(area,horizontal:horizontal) + peers.flatMap { anchors($0,horizontal:horizontal) }
    }
    static func nearest(_ points:[CGFloat], _ targets:[CGFloat], threshold:CGFloat = 8) -> CGFloat? {
        var best:CGFloat? = nil
        for target in targets { for point in points {
            let delta = target-point
            if abs(delta) <= threshold && (best == nil || abs(delta) < abs(best!)) { best = delta }
        } }
        return best
    }
    static func snap(_ frame:NSRect, area:NSRect, peers:[NSRect]) -> NSRect {
        var result = frame
        result.origin.x += nearest(anchors(frame,horizontal:true),targets(area,peers:peers,horizontal:true)) ?? 0
        result.origin.y += nearest(anchors(frame,horizontal:false),targets(area,peers:peers,horizontal:false)) ?? 0
        return result
    }
    static func matching(_ frame:NSRect, area:NSRect, peers:[NSRect], horizontal:Bool) -> [CGFloat] {
        let points = anchors(frame,horizontal:horizontal)
        return targets(area,peers:peers,horizontal:horizontal).filter { t in points.contains { abs($0-t) < 0.75 } }
    }
}
final class AlignmentGuideView:NSView {
    var activeX:[CGFloat] = []
    var activeY:[CGFloat] = []
    override var isOpaque:Bool { false }
    override func draw(_ dirtyRect:NSRect) {
        func line(_ x:CGFloat?,_ y:CGFloat?,active:Bool) {
            let p = NSBezierPath()
            if let x = x { p.move(to:NSPoint(x:x,y:0)); p.line(to:NSPoint(x:x,y:bounds.height)) }
            else if let y = y { p.move(to:NSPoint(x:0,y:y)); p.line(to:NSPoint(x:bounds.width,y:y)) }
            p.lineWidth = active ? 1.5 : 1
            if !active { let dash:[CGFloat] = [5,5]; dash.withUnsafeBufferPointer { p.setLineDash($0.baseAddress,count:$0.count,phase:0) } }
            (active ? NSColor.systemOrange : NSColor.white.withAlphaComponent(0.33)).setStroke(); p.stroke()
        }
        line(bounds.midX,nil,active:false); line(nil,bounds.midY,active:false)
        for x in activeX { line(x,nil,active:true) }
        for y in activeY { line(nil,y,active:true) }
    }
}

final class PassiveWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// Coordinates are local to the screen, with y measured from its top edge.
// Only the lower central login/message area is reserved.
func lockReservedRect(in area: NSRect) -> NSRect {
    NSRect(x: area.width * 0.30, y: area.height * 0.65,
           width: area.width * 0.40, height: area.height * 0.35)
}

func widgetFrame(_ w: Widget, in area: NSRect, locked: Bool) -> NSRect {
    let width = min(area.width, CGFloat(max(80, w.width)))
    let height = min(area.height, CGFloat(max(40, w.height)))
    let desired = NSRect(x: CGFloat(w.x), y: CGFloat(w.y), width: width, height: height)
    let screen = NSRect(origin: .zero, size: area.size)
    func fit(_ region: NSRect) -> NSRect {
        let ww = min(width, region.width), hh = min(height, region.height)
        let x = min(max(desired.minX, region.minX), region.maxX - ww)
        let y = min(max(desired.minY, region.minY), region.maxY - hh)
        return NSRect(x: x, y: y, width: ww, height: hh)
    }
    var result = fit(screen)
    if locked {
        let reserved = lockReservedRect(in: area)
        // These three rectangles cover every point outside the reserved zone.
        let regions = [
            NSRect(x: 0, y: 0, width: screen.width, height: reserved.minY),
            NSRect(x: 0, y: 0, width: reserved.minX, height: screen.height),
            NSRect(x: reserved.maxX, y: 0, width: screen.width - reserved.maxX, height: screen.height)
        ]
        // Prefer keeping the requested dimensions. Among equal-size candidates,
        // choose the one closest to the requested position.
        var bestArea: CGFloat = -1
        var bestDistance: CGFloat = .greatestFiniteMagnitude
        for region in regions {
            let candidate = fit(region)
            let retained = candidate.width * candidate.height
            let dx = candidate.minX - desired.minX, dy = candidate.minY - desired.minY
            let distance = dx * dx + dy * dy
            if retained > bestArea + 0.000001 || (abs(retained - bestArea) <= 0.000001 && distance < bestDistance) {
                result = candidate; bestArea = retained; bestDistance = distance
            }
        }
    }
    return NSRect(x: area.minX + result.minX, y: area.maxY - result.maxY,
                  width: result.width, height: result.height)
}

let placementPresets = ["Custom", "Top left", "Top centre", "Top right", "Middle left", "Centre", "Middle right", "Bottom left", "Bottom centre", "Bottom right"]
func placedWidget(_ widget:Widget,in area:NSRect,locked:Bool,preset:Int)->Widget {
    guard (1...9).contains(preset), widget.positionLocked != true else { return widget }
    var w = widget
    let col = (preset-1)%3, row = (preset-1)/3
    let freeX = max(0,Double(area.width)-w.width), freeY = max(0,Double(area.height)-w.height)
    let insetX = min(16,freeX/2), insetY = min(16,freeY/2)
    w.x = col == 0 ? insetX : col == 1 ? freeX/2 : freeX-insetX
    w.y = row == 0 ? insetY : row == 1 ? freeY/2 : freeY-insetY
    if locked && row == 2 && col == 1 {
        // A bottom-centre preset means immediately above the protected login rectangle.
        w.y = max(0,Double(lockReservedRect(in:area).minY)-w.height-16)
    }
    let frame = widgetFrame(w,in:area,locked:locked)
    w.x = Double(frame.minX-area.minX); w.y = Double(area.maxY-frame.maxY)
    w.width = Double(frame.width); w.height = Double(frame.height)
    return w
}

func defaultWidget(_ kind: String, locked: Bool) -> Widget {
    var w = Widget(id:UUID().uuidString,kind:kind,x:35,y:locked ? 240 : 40,width:kind == "lyrics" || kind == "clock" ? 420 : 250,height:kind == "music" ? 130 : kind == "clock" ? 150 : 90,font:kind == "clock" || kind == "lyrics" ? "Georgia" : "Helvetica Neue",size:kind == "clock" ? 92 : kind == "lyrics" ? 32 : 24,foreground:"#F1DED0",background:"#211512",opacity:kind == "lyrics" || kind == "clock" ? 0 : 0.35,text:kind == "weather" ? "" : kind == "text" ? "Dream as if you'll live forever." : nil,format:kind == "date" ? "EEEE, d MMMM" : "HH:mm",radius:20)
    w.autoFit = kind == "clock" || kind == "lyrics"; return w
}
// V3: validated, atomic saves and a local last-known-good copy of each skin.
// Never replace an invalid primary file automatically: preserve it for diagnosis.
private let skinStore = SkinStore(folder:configFolder)
func loadWidgets(_ locked: Bool) -> [Widget] { skinStore.load(locked) }
func saveWidgets(_ widgets: [Widget], _ locked: Bool) throws { try skinStore.save(widgets,locked) }
func alert(_ title: String, _ detail: String) {
    let a = NSAlert(); a.messageText = title; a.informativeText = detail; a.runModal()
}

final class Canvas: NSView {
    weak var editor: Editor?
    var start = NSPoint.zero
    var original = NSRect.zero
    var resize = false
    var dragging = false
    override var isFlipped: Bool { true }
    func area() -> NSRect { editor?.area ?? NSRect(x:0,y:0,width:1440,height:900) }
    func scale() -> CGFloat { max(0.01,min((bounds.width-20)/max(1,area().width),(bounds.height-20)/max(1,area().height))) }
    func screenRect() -> NSRect {
        let s = scale(), a = area(); return NSRect(x:(bounds.width-a.width*s)/2,y:(bounds.height-a.height*s)/2,width:a.width*s,height:a.height*s)
    }
    func rect(_ w: Widget) -> NSRect {
        let a = area(), r = widgetFrame(w,in:a,locked:editor?.locked ?? false), s = scale(), b = screenRect()
        return NSRect(x:b.minX+(r.minX-a.minX)*s,y:b.minY+(a.maxY-r.maxY)*s,width:r.width*s,height:r.height*s)
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill(); NSBezierPath(rect:bounds).fill()
        let screen = screenRect()
        NSColor(srgbRed:0.16,green:0.10,blue:0.08,alpha:1).setFill(); NSBezierPath(roundedRect:screen,xRadius:8,yRadius:8).fill()
        guard let e = editor else { return }
        if e.locked {
            let reserved = lockReservedRect(in: area()), s = scale()
            let band = NSRect(x:screen.minX + reserved.minX*s, y:screen.minY + reserved.minY*s,
                              width:reserved.width*s, height:reserved.height*s)
            NSColor.white.withAlphaComponent(0.09).setFill(); NSBezierPath(rect:band).fill()
            let border = NSBezierPath(rect:band); border.lineWidth = 1
            NSColor.secondaryLabelColor.withAlphaComponent(0.45).setStroke(); border.stroke()
            let p = NSMutableParagraphStyle(); p.alignment = .center
            ("Native login area — reserved" as NSString).draw(in:NSRect(x:band.minX,y:band.midY-8,width:band.width,height:20),withAttributes:[.font:NSFont.systemFont(ofSize:11),.foregroundColor:NSColor.secondaryLabelColor,.paragraphStyle:p])
        }
        for (i,w) in e.widgets.enumerated() {
            let r = rect(w), p = NSBezierPath(roundedRect:r,xRadius:6,yRadius:6)
            color(w.background,fallback:.black,alpha:CGFloat(max(0.15,min(1,w.opacity ?? 0.5)))).setFill(); p.fill()
            (i == e.selected ? NSColor.systemOrange : NSColor.white.withAlphaComponent(0.22)).setStroke(); p.lineWidth = i == e.selected ? 2 : 1; p.stroke()
            let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
            let sample = w.kind == "clock" ? formatted(w.format ?? "HH:mm") : w.kind == "date" ? formatted(w.format ?? "EEEE, d MMMM") : w.kind == "text" ? (w.text ?? "Text") : w.kind == "lyrics" ? "Your synced lyrics" : w.kind.capitalized
            let previewSize = CGFloat(max(7,min(100,(w.size ?? 24)*Double(scale()))))
            (sample as NSString).draw(in:r.insetBy(dx:3,dy:3),withAttributes:[.font:widgetFont(w,size:previewSize),.foregroundColor:color(w.foreground,fallback:.white),.paragraphStyle:paragraph])
            if i == e.selected && w.positionLocked != true { NSColor.systemOrange.setFill(); NSBezierPath(rect:NSRect(x:r.maxX-8,y:r.maxY-8,width:8,height:8)).fill() }
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let e = editor else { return }; let point = convert(event.locationInWindow,from:nil)
        guard let i = e.widgets.indices.reversed().first(where:{rect(e.widgets[$0]).contains(point)}) else { return }
        e.select(i); dragging = false
        guard e.widgets[i].positionLocked != true else { return }
        start = point; original = rect(e.widgets[i]); resize = point.x >= original.maxX-12 && point.y >= original.maxY-12; dragging = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard dragging, let e = editor, e.widgets.indices.contains(e.selected), e.widgets[e.selected].positionLocked != true else { return }
        let p = convert(event.locationInWindow,from:nil), s = scale(), screen = screenRect()
        guard s > 0 else { return }
        var w = e.widgets[e.selected]
        if resize { w.width = Double(max(80,(original.width+p.x-start.x)/s)); w.height = Double(max(40,(original.height+p.y-start.y)/s)) }
        else { w.x = Double((original.minX+p.x-start.x-screen.minX)/s); w.y = Double((original.minY+p.y-start.y-screen.minY)/s) }
        let r = widgetFrame(w,in:area(),locked:e.locked)
        w.x = Double(r.minX-area().minX); w.y = Double(area().maxY-r.maxY); w.width = Double(r.width); w.height = Double(r.height)
        e.widgets[e.selected] = w; e.populate(); needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) { dragging = false }
}

final class Editor: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    var window: NSWindow!
    var widgets: [Widget] = []
    var locked = false
    var selected = 0
    var area: NSRect { let s = NSScreen.screens.first ?? NSScreen.main; return locked ? (s?.frame ?? NSRect(x:0,y:0,width:1440,height:900)) : (s?.visibleFrame ?? NSRect(x:0,y:0,width:1440,height:900)) }
    let profile = NSPopUpButton(frame:.zero,pullsDown:false), list = NSPopUpButton(frame:.zero,pullsDown:false), kinds = NSPopUpButton(frame:.zero,pullsDown:false), fontPicker = NSPopUpButton(frame:.zero,pullsDown:false)
    let canvas = Canvas()
    let addKind = NSPopUpButton(frame:.zero,pullsDown:false)
    var fields: [String:NSTextField] = [:]
    let foreground = NSColorWell(), background = NSColorWell()
    let alignment = NSPopUpButton(frame:.zero,pullsDown:false)
    let verticalAlignment = NSPopUpButton(frame:.zero,pullsDown:false)
    let placement = NSPopUpButton(frame:.zero,pullsDown:false)
    let italic = NSButton(checkboxWithTitle:"Italic",target:nil,action:nil)
    let autoFit = NSButton(checkboxWithTitle:"Auto-fit text",target:nil,action:nil)
    let positionLock = NSButton(checkboxWithTitle:"Lock position & size",target:nil,action:nil)
    let applied: () -> Void
    let types = ["clock","date","battery","storage","music","lyrics","weather","calendar","photo","text"]
    init(applied: @escaping () -> Void) { self.applied = applied; super.init(); create() }
    func button(_ title: String,_ action: Selector) -> NSButton { let b = NSButton(title:title,target:self,action:action); b.bezelStyle = .rounded; return b }
    func stack(_ views:[NSView], _ vertical:Bool = false) -> NSStackView { let s = NSStackView(views:views); s.orientation = vertical ? .vertical : .horizontal; s.alignment = vertical ? .leading : .centerY; s.spacing = 8; return s }
    func label(_ s:String) -> NSTextField { NSTextField(labelWithString:s) }
    func create() {
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:980,height:650),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title = "Widget — Layout Editor"; window.isReleasedWhenClosed = false; window.minSize = NSSize(width:900,height:650); window.center(); window.delegate = self
        for popup in [profile,list,addKind] { popup.setContentCompressionResistancePriority(.defaultLow,for:.horizontal); popup.widthAnchor.constraint(lessThanOrEqualToConstant:190).isActive = true }
        profile.addItems(withTitles:["Desktop","Lock screen"]); profile.target = self; profile.action = #selector(changeProfile)
        list.target = self; list.action = #selector(changeSelection)
        addKind.addItems(withTitles:types); kinds.addItems(withTitles:types); kinds.target = self; kinds.action = #selector(kindChanged)
        fontPicker.addItems(withTitles:NSFontManager.shared.availableFontFamilies.sorted()); fontPicker.widthAnchor.constraint(lessThanOrEqualToConstant:250).isActive = true; fontPicker.target = self; fontPicker.action = #selector(fontChanged)
        foreground.target = self; foreground.action = #selector(colorsChanged); background.target = self; background.action = #selector(colorsChanged)
        let header = stack([label("Layout"),profile,list,addKind,button("Add",#selector(addWidget)),button("Remove",#selector(removeWidget))])
        alignment.addItems(withTitles:["left","center","right"]); alignment.target = self; alignment.action = #selector(styleChanged)
        verticalAlignment.addItems(withTitles:["top","center","bottom"]); verticalAlignment.target = self; verticalAlignment.action = #selector(styleChanged)
        placement.addItems(withTitles:placementPresets); placement.target = self; placement.action = #selector(placeSelected)
        for control in [italic,autoFit] { control.target = self; control.action = #selector(styleChanged) }
        let hint = label("Drag to move; drag the orange corner to resize. Only the bottom-centre login area is reserved."); hint.font = .systemFont(ofSize:11); hint.textColor = .secondaryLabelColor
        let props = NSStackView(); props.orientation = .vertical; props.alignment = .leading; props.spacing = 7
        props.addArrangedSubview(stack([label("Type"),kinds])); props.addArrangedSubview(stack([label("Font"),fontPicker]))
        props.addArrangedSubview(stack([label("Text alignment"),alignment,verticalAlignment]))
        props.addArrangedSubview(stack([label("Widget position"),placement]))
        props.addArrangedSubview(stack([italic,autoFit]))
        positionLock.target = self; positionLock.action = #selector(positionLockChanged)
        props.addArrangedSubview(positionLock)
        for (key,title) in [("x","X"),("y","Y"),("width","Width"),("height","Height"),("size","Font size (8–320)"),("weight","Weight (1–14)"),("tracking","Letter spacing"),("lineSpacing","Line spacing"),("padding","Padding"),("textOpacity","Text opacity 0–1"),("opacity","Background opacity 0–1"),("radius","Corner radius"),("borderWidth","Border width"),("shadow","Text shadow"),("lyricOffset","Lyrics offset (seconds)"),("text","Text / path / coordinates"),("format","Clock / date format")] {
            let f = NSTextField(string:""); f.delegate = self; f.target = self; f.action = #selector(fieldsChanged); f.widthAnchor.constraint(equalToConstant:190).isActive = true; fields[key] = f
            props.addArrangedSubview(stack([label(title),f]))
        }
        props.addArrangedSubview(stack([label("Text"),foreground,label("Background"),background]))
        props.addArrangedSubview(stack([button("Choose photo…",#selector(choosePhoto)),button("Transparent",#selector(transparent))]))
        props.addArrangedSubview(stack([button("Import lyrics…",#selector(chooseLyrics)),button("Edit multiline text…",#selector(editText))]))
        props.addArrangedSubview(label("Weather: enter latitude,longitude in Text."))
        props.addArrangedSubview(label("Lyrics: blank path uses Apple Music cache; import LRC to override."))
        props.addArrangedSubview(label("Lock screen music is display-only."))
        let footer = stack([button("Import skin…",#selector(importSkin)),button("Export skin…",#selector(exportSkin)),button("Reload saved",#selector(reloadSaved)),button("Apply & Save",#selector(save))])
        canvas.editor = self; canvas.translatesAutoresizingMaskIntoConstraints = false
        let host = NSView(); window.contentView = host
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        let doc = NSView(); doc.translatesAutoresizingMaskIntoConstraints = false; scroll.documentView = doc
        props.translatesAutoresizingMaskIntoConstraints = false; doc.addSubview(props)
        NSLayoutConstraint.activate([doc.widthAnchor.constraint(equalTo:scroll.contentView.widthAnchor),props.topAnchor.constraint(equalTo:doc.topAnchor,constant:8),props.leadingAnchor.constraint(equalTo:doc.leadingAnchor,constant:6),props.trailingAnchor.constraint(lessThanOrEqualTo:doc.trailingAnchor,constant:-6),props.bottomAnchor.constraint(equalTo:doc.bottomAnchor,constant:-8)])
        for v in [header,hint,scroll,canvas,footer] { v.translatesAutoresizingMaskIntoConstraints = false; host.addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo:host.topAnchor,constant:15),header.leadingAnchor.constraint(equalTo:host.leadingAnchor,constant:15),header.trailingAnchor.constraint(lessThanOrEqualTo:host.trailingAnchor,constant:-15),
            hint.topAnchor.constraint(equalTo:header.bottomAnchor,constant:10),hint.leadingAnchor.constraint(equalTo:header.leadingAnchor),
            scroll.topAnchor.constraint(equalTo:hint.bottomAnchor,constant:15),scroll.trailingAnchor.constraint(equalTo:host.trailingAnchor,constant:-15),scroll.widthAnchor.constraint(equalToConstant:395),scroll.bottomAnchor.constraint(equalTo:footer.topAnchor,constant:-10),
            canvas.topAnchor.constraint(equalTo:scroll.topAnchor),canvas.leadingAnchor.constraint(equalTo:host.leadingAnchor,constant:15),canvas.trailingAnchor.constraint(equalTo:scroll.leadingAnchor,constant:-12),canvas.bottomAnchor.constraint(equalTo:footer.topAnchor,constant:-12),
            footer.bottomAnchor.constraint(equalTo:host.bottomAnchor,constant:-15),footer.leadingAnchor.constraint(equalTo:host.leadingAnchor,constant:15)
        ])
        reloadSaved()
    }
    func show() { NSApp.activate(ignoringOtherApps:true); window.makeKeyAndOrderFront(nil) }
    func syncList() { list.removeAllItems(); list.addItems(withTitles:widgets.enumerated().map { "\($0.offset+1). \($0.element.kind.capitalized)" }); if widgets.indices.contains(selected) { list.selectItem(at:selected) }; populate(); canvas.needsDisplay = true }
    func select(_ i:Int) { selected = i; if widgets.indices.contains(i) { list.selectItem(at:i) }; populate(); canvas.needsDisplay = true }
    func populate() {
        guard widgets.indices.contains(selected) else { for f in fields.values { f.stringValue = ""; f.isEnabled = false }; positionLock.isEnabled = false; positionLock.state = .off; placement.isEnabled = false; return }
        let w = widgets[selected]; positionLock.isEnabled = true; positionLock.state = w.positionLocked == true ? .on : .off
        for (key, field) in fields { field.isEnabled = w.positionLocked != true || !["x","y","width","height"].contains(key) }
        kinds.selectItem(withTitle:w.kind); fontPicker.selectItem(withTitle:w.font ?? "Helvetica Neue")
        alignment.selectItem(withTitle:w.alignment ?? "center"); verticalAlignment.selectItem(withTitle:w.verticalAlignment ?? "center"); placement.selectItem(at:0); placement.isEnabled = w.positionLocked != true; italic.state = w.italic == true ? .on : .off; autoFit.state = (w.autoFit ?? (w.kind == "clock" || w.kind == "lyrics")) ? .on : .off
        let values = ["x":w.x,"y":w.y,"width":w.width,"height":w.height,"size":w.size ?? 24,"opacity":w.opacity ?? 0.35,"radius":w.radius ?? 20,"weight":w.weight ?? 5,"tracking":w.tracking ?? 0,"lineSpacing":w.lineSpacing ?? 0,"padding":w.padding ?? 12,"textOpacity":w.textOpacity ?? 1,"borderWidth":w.borderWidth ?? 0,"shadow":w.shadow ?? 0,"lyricOffset":w.lyricOffset ?? 0]
        for (k,v) in values { fields[k]?.stringValue = String(format:"%.2f",v) }
        fields["text"]?.stringValue = w.text ?? ""; fields["format"]?.stringValue = w.format ?? ""; foreground.color = color(w.foreground,fallback:.white); background.color = color(w.background,fallback:.black)
    }
    @objc func placeSelected() {
        guard widgets.indices.contains(selected), widgets[selected].positionLocked != true else { return }
        let preset = placement.indexOfSelectedItem
        commitFields(); widgets[selected] = placedWidget(widgets[selected],in:area,locked:locked,preset:preset)
        populate(); canvas.needsDisplay = true
    }
    @objc func positionLockChanged() {
        guard widgets.indices.contains(selected) else { return }
        commitFields(); widgets[selected].positionLocked = positionLock.state == .on; populate(); canvas.needsDisplay = true
    }
    @objc func fieldsChanged() { commitFields() }
    func controlTextDidEndEditing(_ obj:Notification) { commitFields() }
    func commitFields() {
        guard widgets.indices.contains(selected) else { return }; var w = widgets[selected]
        func val(_ k:String,_ old:Double) -> Double { guard let s = fields[k]?.stringValue,let v = Double(s),v.isFinite else { return old }; return min(10000,max(-10000,v)) }
        if w.positionLocked != true { w.x = val("x",w.x); w.y = val("y",w.y); w.width = max(80,val("width",w.width)); w.height = max(40,val("height",w.height)) }; w.size = min(320,max(8,val("size",w.size ?? 24))); w.opacity = min(1,max(0,val("opacity",w.opacity ?? 0.35))); w.radius = min(50,max(0,val("radius",w.radius ?? 20)))
        w.weight = min(14,max(1,val("weight",w.weight ?? 5))); w.tracking = min(30,max(-5,val("tracking",w.tracking ?? 0))); w.lineSpacing = min(50,max(0,val("lineSpacing",w.lineSpacing ?? 0))); w.padding = min(100,max(0,val("padding",w.padding ?? 12))); w.textOpacity = min(1,max(0,val("textOpacity",w.textOpacity ?? 1))); w.borderWidth = min(12,max(0,val("borderWidth",w.borderWidth ?? 0))); w.shadow = min(30,max(0,val("shadow",w.shadow ?? 0))); w.lyricOffset = min(60,max(-60,val("lyricOffset",w.lyricOffset ?? 0)))
        w.text = fields["text"]?.stringValue; w.format = fields["format"]?.stringValue; widgets[selected] = w; canvas.needsDisplay = true
    }
    @objc func styleChanged() { guard widgets.indices.contains(selected) else { return }; widgets[selected].alignment = alignment.titleOfSelectedItem; widgets[selected].verticalAlignment = verticalAlignment.titleOfSelectedItem; widgets[selected].italic = italic.state == .on; widgets[selected].autoFit = autoFit.state == .on; canvas.needsDisplay = true }
    @objc func chooseLyrics() { guard widgets.indices.contains(selected) else { return }; let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension:"lrc") ?? .plainText,.plainText]; panel.allowsMultipleSelection = false; if panel.runModal() == .OK,let url = panel.url { guard !readLyrics(url).isEmpty else { alert("No timed lyrics","Choose a UTF-8 LRC file with [mm:ss.xx] timestamps."); return }; widgets[selected].kind = "lyrics"; widgets[selected].text = url.path; syncList() } }
    @objc func editText() { guard widgets.indices.contains(selected) else { return }; let a = NSAlert(); a.messageText = "Edit widget text"; let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:420,height:180)); scroll.hasVerticalScroller = true; let tv = NSTextView(frame:scroll.bounds); tv.isRichText = false; tv.string = widgets[selected].text ?? ""; scroll.documentView = tv; a.accessoryView = scroll; a.addButton(withTitle:"Save text"); a.addButton(withTitle:"Cancel"); if a.runModal() == .alertFirstButtonReturn { widgets[selected].text = tv.string; populate(); canvas.needsDisplay = true } }
    @objc func changeProfile() { locked = profile.indexOfSelectedItem == 1; reloadSaved() }
    @objc func changeSelection() { select(list.indexOfSelectedItem) }
    @objc func addWidget() { guard widgets.count < (locked ? 8 : 40) else { return }; widgets.append(defaultWidget(addKind.titleOfSelectedItem ?? "text",locked:locked)); selected = widgets.count-1; syncList() }
    @objc func removeWidget() { guard widgets.indices.contains(selected) else { return }; widgets.remove(at:selected); selected = max(0,min(selected,widgets.count-1)); syncList() }
    @objc func kindChanged() { guard widgets.indices.contains(selected),let kind = kinds.titleOfSelectedItem else { return }; widgets[selected].kind = kind; syncList() }
    @objc func fontChanged() { guard widgets.indices.contains(selected),let font = fontPicker.titleOfSelectedItem else { return }; widgets[selected].font = font; canvas.needsDisplay = true }
    func hex(_ c:NSColor) -> String { guard let v = c.usingColorSpace(.sRGB) else { return "#FFFFFF" }; return String(format:"#%02X%02X%02X",Int(v.redComponent*255),Int(v.greenComponent*255),Int(v.blueComponent*255)) }
    @objc func colorsChanged() { guard widgets.indices.contains(selected) else { return }; widgets[selected].foreground = hex(foreground.color); widgets[selected].background = hex(background.color); canvas.needsDisplay = true }
    @objc func transparent() { guard widgets.indices.contains(selected) else { return }; widgets[selected].opacity = 0; populate(); canvas.needsDisplay = true }
    @objc func choosePhoto() { guard widgets.indices.contains(selected) else { return }; let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.allowsMultipleSelection = false; if p.runModal() == .OK,let u = p.url { widgets[selected].kind = "photo"; widgets[selected].text = u.path; syncList() } }
    @objc func reloadSaved() { widgets = loadWidgets(locked); selected = 0; syncList() }
    @objc func save() { window.makeFirstResponder(nil); commitFields(); do { try saveWidgets(widgets,locked); applied() } catch { alert("Unable to save skin",error.localizedDescription) } }
    @objc func importSkin() { let p = NSOpenPanel(); p.allowedContentTypes = [.json]; if p.runModal() == .OK,let u = p.url { do { let v = try SkinStore.decode(Data(contentsOf:u),locked:locked); widgets = v; selected = 0; syncList() } catch { alert("Invalid skin",error.localizedDescription) } } }
    @objc func exportSkin() { commitFields(); let p = NSSavePanel(); p.nameFieldStringValue = locked ? "lock-skin.json" : "desktop-skin.json"; if p.runModal() == .OK,let u = p.url { do { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted,.sortedKeys]; try e.encode(widgets).write(to:u,options:.atomic) } catch { alert("Unable to export",error.localizedDescription) } } }
}

// Live controls update the real widget; changes are committed only on Done.
final class QuickSliderBinding: NSObject {
    let field: NSTextField
    var changed: (() -> Void)?
    init(_ field: NSTextField) { self.field = field }
    @objc func change(_ sender: NSSlider) { field.stringValue = String(format:"%.2f",sender.doubleValue); changed?() }
}
final class QuickLiveAction: NSObject {
    var changed: (() -> Void)?
    @objc func change(_ sender: Any?) { changed?() }
}

// SAM V2.8: non-modal widget inspector, with a single draft and explicit Done/Cancel.
final class QuickInspector: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    let panel: NSPanel
    let original: Widget
    var draft: Widget
    let preview: (Widget)->Void
    let finished: (Widget?)->Void
    var closed = false
    let fonts = NSPopUpButton(frame:.zero,pullsDown:false)
    let horizontal = NSPopUpButton(frame:.zero,pullsDown:false)
    let vertical = NSPopUpButton(frame:.zero,pullsDown:false)
    let placement = NSPopUpButton(frame:.zero,pullsDown:false)
    let formatField = NSTextField(string:"")
    let layoutArea:NSRect
    let lockedLayout:Bool
    let fg = NSColorWell(), bg = NSColorWell()
    let fit = NSButton(checkboxWithTitle:"Auto-fit text",target:nil,action:nil)
    let italic = NSButton(checkboxWithTitle:"Italic",target:nil,action:nil)
    var sliders:[String:NSSlider] = [:]
    var fields:[String:NSTextField] = [:]
    var limits:[String:ClosedRange<Double>] = [:]
    init(widget:Widget,near:NSRect,locked:Bool,preview:@escaping(Widget)->Void,finished:@escaping(Widget?)->Void) {
        self.original = widget; self.draft = widget; self.preview = preview; self.finished = finished
        let screen = NSScreen.screens.first ?? NSScreen.main
        self.layoutArea = (locked ? screen?.frame : screen?.visibleFrame) ?? NSRect(x:0,y:0,width:1440,height:900)
        self.lockedLayout = locked
        panel = NSPanel(contentRect:NSRect(x:0,y:0,width:416,height:490),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
        super.init()
        panel.title = "Edit \(widget.kind.capitalized)"; panel.delegate = self; panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false; panel.level = .floating
        let host = NSView(frame:NSRect(x:0,y:0,width:416,height:490)); panel.contentView = host
        func label(_ title:String,_ y:CGFloat) { let field = NSTextField(labelWithString:title); field.frame = NSRect(x:16,y:y+2,width:112,height:20); host.addSubview(field) }
        let names = NSFontManager.shared.availableFontFamilies.sorted(); fonts.addItems(withTitles:names)
        if let name = widget.font, !names.contains(name) { fonts.addItem(withTitle:name) }
        fonts.selectItem(withTitle:widget.font ?? "Helvetica Neue"); fonts.frame = NSRect(x:126,y:440,width:272,height:26); fonts.target = self; fonts.action = #selector(styleChanged(_:)); host.addSubview(fonts); label("Font",440)
        let rows:[(String,String,Double,ClosedRange<Double>)] = [
            ("size","Font size",widget.size ?? 24,8...320),
            ("width","Width",widget.width,80...max(80,Double(screen?.frame.width ?? 1440))),
            ("height","Height",widget.height,40...max(40,Double(screen?.frame.height ?? 900))),
            ("opacity","Background",widget.opacity ?? 0.35,0...1),
            ("textOpacity","Text opacity",widget.textOpacity ?? 1,0...1)]
        for (i,row) in rows.enumerated() {
            let (key,title,value,range) = row; let y = CGFloat(406-i*36)
            label(title,y); limits[key] = range
            let field = NSTextField(string:String(format:"%.2f",value)); field.frame = NSRect(x:126,y:y,width:70,height:24); field.delegate = self; field.target = self; field.action = #selector(numberChanged(_:)); fields[key] = field; host.addSubview(field)
            let slider = NSSlider(value:min(range.upperBound,max(range.lowerBound,value)),minValue:range.lowerBound,maxValue:range.upperBound,target:self,action:#selector(sliderChanged(_:))); slider.frame = NSRect(x:208,y:y,width:190,height:24); slider.isContinuous = true; sliders[key] = slider; host.addSubview(slider)
            if widget.positionLocked == true && (key == "width" || key == "height") { slider.isEnabled = false; field.isEnabled = false }
        }
        label("Text align",224)
        horizontal.addItems(withTitles:["Left","Centre","Right"]); horizontal.selectItem(at:widget.alignment == "left" ? 0 : widget.alignment == "right" ? 2 : 1)
        horizontal.frame = NSRect(x:126,y:224,width:130,height:26); horizontal.target = self; horizontal.action = #selector(styleChanged(_:)); host.addSubview(horizontal)
        vertical.addItems(withTitles:["Top","Middle","Bottom"]); vertical.selectItem(at:widget.verticalAlignment == "top" ? 0 : widget.verticalAlignment == "bottom" ? 2 : 1)
        vertical.frame = NSRect(x:264,y:224,width:134,height:26); vertical.target = self; vertical.action = #selector(styleChanged(_:)); host.addSubview(vertical)
        label("Position",188); placement.addItems(withTitles:placementPresets); placement.frame = NSRect(x:126,y:188,width:272,height:26); placement.target = self; placement.action = #selector(place(_:)); placement.isEnabled = widget.positionLocked != true; host.addSubview(placement)
        if widget.kind == "clock" || widget.kind == "date" {
            label("Format",152); formatField.stringValue = widget.format ?? (widget.kind == "clock" ? "HH:mm" : "EEEE, d MMMM"); formatField.frame = NSRect(x:126,y:152,width:272,height:24); formatField.target = self; formatField.action = #selector(formatChanged(_:)); formatField.delegate = self; host.addSubview(formatField)
        }
        label("Text colour",116); fg.frame = NSRect(x:126,y:114,width:55,height:25); fg.color = color(widget.foreground,fallback:.white); fg.target = self; fg.action = #selector(styleChanged(_:)); host.addSubview(fg)
        let bgLabel = NSTextField(labelWithString:"Background"); bgLabel.frame = NSRect(x:210,y:116,width:110,height:22); host.addSubview(bgLabel)
        bg.frame = NSRect(x:336,y:114,width:60,height:25); bg.color = color(widget.background,fallback:.black); bg.target = self; bg.action = #selector(styleChanged(_:)); host.addSubview(bg)
        fit.state = (widget.autoFit ?? (widget.kind == "clock" || widget.kind == "lyrics")) ? .on : .off; fit.frame = NSRect(x:16,y:79,width:175,height:24); fit.target = self; fit.action = #selector(styleChanged(_:)); host.addSubview(fit)
        italic.state = widget.italic == true ? .on : .off; italic.frame = NSRect(x:210,y:79,width:120,height:24); italic.target = self; italic.action = #selector(styleChanged(_:)); host.addSubview(italic)
        let cancelButton = NSButton(title:"Cancel",target:self,action:#selector(cancel)); cancelButton.frame = NSRect(x:218,y:14,width:84,height:30); cancelButton.bezelStyle = .rounded; cancelButton.keyEquivalent = "\u{1b}"; host.addSubview(cancelButton)
        let doneButton = NSButton(title:"Done",target:self,action:#selector(done)); doneButton.frame = NSRect(x:308,y:14,width:90,height:30); doneButton.bezelStyle = .rounded; doneButton.keyEquivalent = "\r"; host.addSubview(doneButton)
        let visible = screen?.visibleFrame ?? NSRect(x:0,y:0,width:1440,height:900); let f = panel.frame
        let rightX = near.maxX+14, leftX = near.minX-f.width-14
        let x = rightX+f.width <= visible.maxX ? rightX : leftX >= visible.minX ? leftX : visible.maxX-f.width-12
        panel.setFrameOrigin(NSPoint(x:max(visible.minX,min(visible.maxX-f.width,x)),y:max(visible.minY,min(visible.maxY-f.height,near.midY-f.height/2))))
    }
    func show() { NSApp.activate(ignoringOtherApps:true); panel.makeKeyAndOrderFront(nil) }
    func apply(_ key:String,_ value:Double) {
        switch key {
        case "size": draft.size = value; draft.autoFit = false; fit.state = .off
        case "width": if draft.positionLocked != true { draft.width = value }
        case "height": if draft.positionLocked != true { draft.height = value }
        case "opacity": draft.opacity = value
        case "textOpacity": draft.textOpacity = value
        default: break
        }
    }
    @objc func sliderChanged(_ sender:NSSlider) {
        guard !closed,let key = sliders.first(where:{$0.value === sender})?.key else { return }
        // Only update the edited field, avoiding repeated rewriting of all controls during a drag.
        let value = sender.doubleValue; fields[key]?.stringValue = String(format:"%.2f",value); apply(key,value); preview(draft)
    }
    @objc func numberChanged(_ sender:NSTextField) {
        guard !closed, sender.isEnabled,let key = fields.first(where:{$0.value === sender})?.key,let range = limits[key],let slider = sliders[key] else { return }
        let parsed = Double(sender.stringValue.replacingOccurrences(of:",",with:".")); let value = parsed.flatMap{$0.isFinite ? min(range.upperBound,max(range.lowerBound,$0)) : nil} ?? slider.doubleValue
        // Untouched fields must not turn off auto-fit or alter locked geometry on Done.
        let changed = abs(value-slider.doubleValue)>0.005
        sender.stringValue = String(format:"%.2f",value); slider.doubleValue = value
        if changed { apply(key,value); preview(draft) }
    }
    func controlTextDidEndEditing(_ obj:Notification) { if let f = obj.object as? NSTextField { if f === formatField { formatChanged(f) } else { numberChanged(f) } } }
    @objc func formatChanged(_ sender:NSTextField) { guard !closed else { return }; if !sender.stringValue.isEmpty { draft.format = sender.stringValue; preview(draft) } }
    @objc func place(_ sender:NSPopUpButton) {
        guard !closed, draft.positionLocked != true else { return }
        draft = placedWidget(draft,in:layoutArea,locked:lockedLayout,preset:sender.indexOfSelectedItem)
        for (key,value) in [("width",draft.width),("height",draft.height)] { sliders[key]?.doubleValue = value; fields[key]?.stringValue = String(format:"%.2f",value) }
        preview(draft)
    }
    func hex(_ c:NSColor)->String? { guard let v = c.usingColorSpace(.sRGB) else { return nil }; return String(format:"#%02X%02X%02X",Int(max(0,min(1,v.redComponent))*255),Int(max(0,min(1,v.greenComponent))*255),Int(max(0,min(1,v.blueComponent))*255)) }
    @objc func styleChanged(_ sender:Any?) {
        guard !closed else { return }; draft.font = fonts.titleOfSelectedItem ?? draft.font; draft.foreground = hex(fg.color) ?? draft.foreground; draft.background = hex(bg.color) ?? draft.background; draft.autoFit = fit.state == .on; draft.italic = italic.state == .on; draft.alignment = ["left","center","right"][max(0,horizontal.indexOfSelectedItem)]; draft.verticalAlignment = ["top","center","bottom"][max(0,vertical.indexOfSelectedItem)]; preview(draft)
    }
    @objc func done() { guard !closed else { return }; panel.makeFirstResponder(nil); if (draft.kind == "clock" || draft.kind == "date") && !formatField.stringValue.isEmpty { draft.format = formatField.stringValue }; finish(draft) }
    @objc func cancel() { finish(nil) }
    func finish(_ result:Widget?) { guard !closed else { return }; closed = true; panel.orderOut(nil); finished(result) }
    func windowShouldClose(_ sender:NSWindow)->Bool { cancel(); return false }
}

final class Studio: NSObject, NSApplicationDelegate {
    var status: NSStatusItem!
    var editor: Editor?
    var quickInspector: QuickInspector?
    private var alignmentWindow:PassiveWindow?
    var desktop: [PassiveWindow] = []
    var overlays: [PassiveWindow] = []
    var bridge: LockSpace?
    var lockEvent = false
    var lockGeneration = 0
    var lockStatus = "Not tested"
    var previewWindows: [PassiveWindow] = []
    var editingLockPreview = false
    var previewGeneration = 0
    var hasLocalMusicSample = false
    var remoteActive = false
    var remoteBusy = false
    var remoteRate = 1.0
    var remoteError = "Not sampled"
    var remoteSourceName = "System media"
    var musicPosition = 0.0
    // SAM V2.6.1 live playback clock
    var musicSample = ProcessInfo.processInfo.systemUptime
    var musicDuration = 0.0
    var musicPlaying = false
    var hasMusicSample = false
    var musicAppOpen = false
    var musicHasTrack = false
    var musicRetryAfter = Date.distantPast
    var commandGeneration = 0
    var commandPending = false
    private var musicEventGeneration = 0
    private var awaitingPlaybackSample = false
    private var stoppedSamples = 0
    private var lastTransportAt = -Double.infinity
    let musicCommandQueue = DispatchQueue(label:"local.sam.widgetstudio.musiccommands",qos:.userInitiated)
    var lastLyricByWidget = (UserDefaults.standard.dictionary(forKey:"lastLyricByWidget") as? [String:String]) ?? [:]
    var lastLyricText = UserDefaults.standard.string(forKey:"lastLyricText") ?? ""
    func rememberLyric(_ line:String, for id:String) {
        guard !line.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              lastLyricByWidget[id] != line else { return }
        lastLyricByWidget[id] = line; lastLyricText = line
        UserDefaults.standard.set(lastLyricByWidget,forKey:"lastLyricByWidget")
        UserDefaults.standard.set(lastLyricText,forKey:"lastLyricText")
    }
    func musicIdle(open:Bool) {
        rememberMusicDisplay(force:true)
        awaitingPlaybackSample = false; stoppedSamples = 0
        commandGeneration += 1; commandPending = false; musicAppOpen = open; musicHasTrack = false; musicPlaying = false
        musicText = open ? "Nothing playing" : "No active media session"
        musicProgress = 0; musicPosition = 0; musicDuration = 0
        // Keep the last track-matched artwork and snapshot while Music is closed.
        lastTrack = ""; artworkIdentity = []; artworkRetryAfter = .distantPast; acceptLyricsTrack(nil)
        // The last displayed lyric is stored separately and is never cleared here.
    }
    @objc func musicDidLaunch(_ n:Notification) {
        guard (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.apple.Music" else { return }
        if !remoteActive { musicAppOpen = true }; musicRetryAfter = .distantPast; refreshMusic(urgent:true)
    }
    @objc func musicDidQuit(_ n:Notification) {
        guard (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.apple.Music" else { return }
        guard !musicRunning(), !commandPending else { return }
        if remoteActive { refreshMusic(urgent:true); return }
        musicIdle(open:false)
        for w in allWindows + previewWindows { if let v = w.contentView as? WidgetView { updateView(v) } }
    }
    var lockMusicStatus = "Not tested"
    func playbackNow() -> Double {
        let elapsed = musicPlaying && !awaitingPlaybackSample ? max(0, ProcessInfo.processInfo.systemUptime - musicSample) : 0
        let position = max(0, musicPosition + elapsed * (remoteActive ? remoteRate : 1))
        return musicDuration > 0 ? min(musicDuration, position) : position
    }
    func reportLockMusic(_ message: String) {
        guard lockMusicStatus != message else { return }
        lockMusicStatus = message
        DiagnosticLogger.shared.info("Lock music: " + message)
        NSLog("Widget: lock music: %@", message)
    }
    var enabled = false
    var hidden = false
    var busy = false
    // V2.9.1: event-driven playback refresh, independent artwork loading.
    var musicRefreshQueued = false
    var artworkBusy = false
    var artworkIdentity: [String] = []
    var artworkRetryAfter = Date.distantPast
    let artworkQueue = DispatchQueue(label:"local.sam.widgetstudio.artwork",qos:.utility)
    var ticks = 0
    var sleeping = false
    var screenAsleep = false
    var wakeGeneration = 0
    var lastMusicSuccess: Date?
    var lastMusicError = "Not sampled yet"
    var lastPoll = Date.distantPast
    var timer: Timer?
    var toggle: NSMenuItem!
    var desktopMenuItem: NSMenuItem!
    var editLockMenuItem: NSMenuItem!
    var loginItem: NSMenuItem!
    var musicText = "No active media session"
    var musicProgress = 0.0
    var artwork: NSImage?
    var lastTrack = ""
    var heldMusicTitle = UserDefaults.standard.string(forKey:"heldMusicTitle") ?? ""
    // SAM 3.0.1 saved playback display
    private var heldMusicKey = ""
    private var heldPosition = 0.0
    private var heldDuration = 0.0
    private var heldSavedAt = Date.distantPast
    private var artworkKey = ""
    private var artworkCacheURL: URL { configFolder.appendingPathComponent("last-music-artwork.plist") }
    func restoreMusicDisplay() {
        if let state = UserDefaults.standard.dictionary(forKey:"heldMusicSnapshot"),
           let key = state["key"] as? String, !key.isEmpty,
           let title = state["title"] as? String, title == heldMusicTitle,
           let duration = (state["duration"] as? NSNumber)?.doubleValue, duration.isFinite, duration > 0,
           let position = (state["position"] as? NSNumber)?.doubleValue, position.isFinite {
            heldMusicKey = key; heldDuration = duration; heldPosition = min(duration,max(0,position))
        }
        guard !heldMusicKey.isEmpty else { return }
        let url = artworkCacheURL
        guard let bytes = (try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,
              bytes > 0, bytes <= 12_100_000, let raw = try? Data(contentsOf:url),
              let obj = (try? PropertyListSerialization.propertyList(from:raw,options:[],format:nil)) as? [String:Any],
              obj["key"] as? String == heldMusicKey, let data = obj["data"] as? Data,
              data.count <= 12_000_000, let image = NSImage(data:data) else { return }
        artwork = image; artworkKey = heldMusicKey
    }
    func rememberMusicDisplay(force:Bool = false) {
        guard musicHasTrack, !lastTrack.isEmpty, !heldMusicTitle.isEmpty, musicDuration.isFinite, musicDuration > 0 else { return }
        let changed = heldMusicKey != lastTrack
        heldMusicKey = lastTrack; heldDuration = musicDuration; heldPosition = min(musicDuration,max(0,playbackNow()))
        guard changed || force || Date().timeIntervalSince(heldSavedAt) >= 5 else { return }
        heldSavedAt = Date()
        UserDefaults.standard.set(["key":heldMusicKey,"title":heldMusicTitle,"duration":heldDuration,"position":heldPosition],forKey:"heldMusicSnapshot")
    }
    func cacheArtwork(_ data:Data, key:String) {
        let url = artworkCacheURL
        artworkQueue.async {
            do {
                let raw = try PropertyListSerialization.data(fromPropertyList:["key":key,"data":data],format:.binary,options:0)
                try raw.write(to:url,options:.atomic)
            } catch { DiagnosticLogger.shared.warning("Could not save last music artwork") }
        }
    }
    var currentLyricsTrack: TrackInfo?
    var appleLyrics = LyricsDocument.empty
    var lyricDocuments: [String:LyricsDocument] = [:]
    var lyricsKey = ""
    var lyricsLookupTime = Date.distantPast
    var lyricsBusy = false
    var onlineLyricsMenu: NSMenuItem?
    var onlineLyricsAttempts: [String:Date] = [:]
    var onlineLyricsEnabled: Bool { UserDefaults.standard.bool(forKey:"onlineLyricsOptIn") }
    var onlineLyricsGeneration = 0
    var appleLyricsStatus = "Play a song"
    let lyricsQueue = DispatchQueue(label:"local.sam.widgetstudio.lyrics",qos:.utility)
    let lyricsProvider = AppleMusicCacheLyricsProvider()
    var weather: [String:String] = [:]
    var weatherPending = Set<String>()
    var weatherTime: [String:Date] = [:]
    var allWindows: [PassiveWindow] { desktop + overlays }
    func applicationDidFinishLaunching(_ notification: Notification) {
        DiagnosticLogger.shared.startSession()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = status.button {
            if let image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "Widget") {
                image.isTemplate = true
                button.image = image
                button.imagePosition = .imageOnly
            } else {
                button.title = "W"
            }
            button.toolTip = "Widget"
            button.setAccessibilityLabel("Widget")
        }
        let m = NSMenu()
        func item(_ name:String,_ action:Selector, on menu:NSMenu? = nil) -> NSMenuItem {
            let i = NSMenuItem(title:name,action:action,keyEquivalent:""); i.target = self
            (menu ?? m).addItem(i); return i
        }
        func submenu(_ title:String) -> NSMenu {
            let sub = NSMenu(title:title)
            let entry = NSMenuItem(title:title,action:nil,keyEquivalent:""); entry.submenu = sub; m.addItem(entry)
            return sub
        }
        _ = item("Edit Widgets…",#selector(openEditor))
        editLockMenuItem = item("Edit Lock Screen…",#selector(toggleEditLockPreview))
        m.addItem(.separator())
        desktopMenuItem = item("Show Desktop Widgets",#selector(toggleDesktop))
        toggle = item("Show Lock Screen Widgets",#selector(toggleLock))
        m.addItem(.separator())
        let settings = submenu("Settings")
        loginItem = item("Launch at Login",#selector(toggleLogin),on:settings)
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        _ = item("Preview Lock Screen",#selector(previewLock),on:settings)
        onlineLyricsMenu = item("Online lyrics (LRCLIB)",#selector(toggleOnlineLyrics),on:settings)
        onlineLyricsMenu?.state = onlineLyricsEnabled ? .on : .off
        settings.addItem(.separator())
        _ = item("Previous Track",#selector(previous),on:settings)
        _ = item("Play / Pause",#selector(playPause),on:settings)
        _ = item("Next Track",#selector(next),on:settings)
        let health = submenu("Troubleshooting")
        _ = item("System Health…",#selector(showHealth),on:health)
        _ = item("Lock Widget Status…",#selector(showStatus),on:health)
        _ = item("Refresh Widgets",#selector(refreshEngine),on:health)
        _ = item("Recover Layout Backup…",#selector(recoverLayouts),on:health)
        _ = item("Open Diagnostic Log",#selector(openDiagnostics),on:health)
        m.addItem(.separator()); _ = item("Quit Widget",#selector(quit)); status.menu = m
        let center = DistributedNotificationCenter.default()
        // Music has historically used these distributed notifications. They are
        // hints, not a supported timing contract; the fallback timer remains active.
        for name in ["com.apple.Music.playerInfo", "com.apple.iTunes.playerInfo"] {
            center.addObserver(self,selector:#selector(musicChanged(_:)),name:Notification.Name(name),object:nil,suspensionBehavior:.deliverImmediately)
        }
        center.addObserver(self,selector:#selector(locked(_:)),name:Notification.Name("com.apple.screenIsLocked"),object:nil,suspensionBehavior:.deliverImmediately)
        center.addObserver(self,selector:#selector(unlocked(_:)),name:Notification.Name("com.apple.screenIsUnlocked"),object:nil,suspensionBehavior:.deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sessionInactive(_:)),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sessionActive(_:)),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(screenChanged(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        enabled = UserDefaults.standard.bool(forKey:"lockEnabled"); toggle.state = enabled ? .on : .off
        hidden = UserDefaults.standard.bool(forKey:"desktopHidden"); desktopMenuItem.state = hidden ? .off : .on
        if !UserDefaults.standard.bool(forKey:"loginPreferenceInitialized") {
            UserDefaults.standard.set(true,forKey:"loginPreferenceInitialized")
            if SMAppService.mainApp.status == .notRegistered {
                do { try SMAppService.mainApp.register() } catch { NSLog("Widget: login item registration: %@",error.localizedDescription) }
            }
            loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
        restoreMusicDisplay()
        musicAppOpen = musicRunning()
        if !musicAppOpen { musicIdle(open:false) }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(musicDidLaunch(_:)),name:NSWorkspace.didLaunchApplicationNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(musicDidQuit(_:)),name:NSWorkspace.didTerminateApplicationNotification,object:nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self,selector:#selector(willSleep(_:)),name:NSWorkspace.willSleepNotification,object:nil)
        workspace.addObserver(self,selector:#selector(didWake(_:)),name:NSWorkspace.didWakeNotification,object:nil)
        workspace.addObserver(self,selector:#selector(displaysSleep(_:)),name:NSWorkspace.screensDidSleepNotification,object:nil)
        workspace.addObserver(self,selector:#selector(displaysWake(_:)),name:NSWorkspace.screensDidWakeNotification,object:nil)
        reloadDesktop(); refreshMusic(); refreshWeather()
        let updateTimer = Timer(timeInterval:0.25,repeats:true) { [weak self] _ in self?.tick() }
        timer = updateTimer
        updateTimer.tolerance = 0.035
        RunLoop.main.add(updateTimer, forMode:.common)
    }
    func sessionLocked() -> Bool? { guard let session = CGSessionCopyCurrentDictionary() as? [String:Any] else { return nil }; return (session["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue }
    func makeWindow(_ w:Widget,lock:Bool,editablePreview:Bool = false) -> PassiveWindow? {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else { return nil }
        let frame = widgetFrame(w,in:lock ? screen.frame : screen.visibleFrame,locked:lock)
        let win = PassiveWindow(contentRect:frame,styleMask:[.borderless],backing:.buffered,defer:false)
        win.isReleasedWhenClosed = false; win.isOpaque = false; win.backgroundColor = .clear; win.hasShadow = false; win.isMovable = false; win.hidesOnDeactivate = false
        win.collectionBehavior = [.stationary,.ignoresCycle,.canJoinAllSpaces]
        win.canBecomeVisibleWithoutLogin = lock && !editablePreview
        win.level = lock && !editablePreview ? .screenSaver : editablePreview ? .normal : NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1)
        win.ignoresMouseEvents = lock && !editablePreview
        let view = WidgetView(w,frame:NSRect(origin:.zero,size:frame.size)); view.passive = lock || w.kind != "music"
        if !lock { view.musicAction = { [weak self] action in self?.command(action) } }
        if !lock || editablePreview {
            view.widgetMenuAction = { [weak self] action in self?.editFromWidget(w.id, locked:lock, action:action) }
            view.positionAction = { [weak self, weak win, weak view] origin, commit in
                guard let self = self, let win = win, let view = view else { return }
                self.moveWidget(view, window:win, origin:origin, locked:lock, commit:commit)
            }
            view.guideEndAction = { [weak self] in self?.hideAlignmentGuides() }
            view.resizeAction = { [weak self,weak win,weak view] frame in
                guard let self = self,let win = win,let view = view,view.resizeOriginal != nil,
                      let screen = NSScreen.screens.first ?? NSScreen.main else { return }
                let area = lock ? screen.frame : screen.visibleFrame
                let peers = self.alignmentPeers(excluding:win,locked:lock)
                let adjusted = view.resizeDraggingCorner || NSEvent.modifierFlags.contains(.option) ? frame : DragAlignment.snap(frame,area:area,peers:peers)
                var proposed = view.widget
                proposed.x = Double(adjusted.minX-area.minX); proposed.y = Double(area.maxY-adjusted.maxY)
                proposed.width = Double(adjusted.width); proposed.height = Double(adjusted.height)
                self.liveWidget(proposed,view:view,window:win,locked:lock)
                self.showAlignmentGuides(frame:win.frame,area:area,peers:peers)
            }
        }
        updateView(view); win.contentView = view; return win
    }
    func updateView(_ v:WidgetView) {
        let position = playbackNow()
        v.musicAppOpen = musicAppOpen; v.musicHasTrack = musicHasTrack; v.musicPlaying = musicPlaying
        let displayedDuration = musicHasTrack ? musicDuration : heldDuration
        let displayedPosition = musicHasTrack ? position : heldPosition
        v.musicDuration = displayedDuration; v.musicElapsed = displayedPosition
        v.heldMusicTitle = heldMusicTitle
        v.musicText = musicText; v.musicProgress = displayedDuration > 0 ? displayedPosition / displayedDuration : 0; v.artwork = artwork; v.weatherText = weather[v.widget.text ?? ""] ?? "Set latitude,longitude in editor"
        if v.widget.kind == "lyrics" {
            if !musicHasTrack {
                let held = lastLyricByWidget[v.widget.id] ?? lastLyricText
                // A static line has no word-timing animation; it remains until a fresh song sample arrives.
                v.setAppleLyrics(.empty,position:0,status:held.isEmpty ? "Play a song" : held)
                v.needsDisplay = true; return
            }
            let path = (v.widget.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            if !path.isEmpty {
                v.setLyrics(url:URL(fileURLWithPath:NSString(string:path).expandingTildeInPath),position:position)
            } else if !appleLyrics.lines.isEmpty || currentLyricsTrack == nil {
                v.setAppleLyrics(appleLyrics,position:position,status:appleLyricsStatus)
            } else {
                // Preserve existing per-track local LRC files as a fallback.
                let parts = musicText.components(separatedBy:"\n")
                let name = parts.count >= 2 ? (parts[1] + " - " + parts[0]).replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:":",with:"_") + ".lrc" : ""
                let url = configFolder.appendingPathComponent("Lyrics",isDirectory:true).appendingPathComponent(name)
                if !name.isEmpty && FileManager.default.fileExists(atPath:url.path) {
                    v.setLyrics(url:url,position:position)
                } else { v.setAppleLyrics(appleLyrics,position:position,status:appleLyricsStatus) }
            }
            // Save the actual rendered line (including each widget's lyric offset), not a placeholder.
            if v.lyricAvailable, let line = v.lyricLines.last(where:{$0.time <= position + (v.widget.lyricOffset ?? 0)}) {
                rememberLyric(line.text,for:v.widget.id)
            }
        }
        v.needsDisplay = true
    }
    func alignmentPeers(excluding win:PassiveWindow,locked:Bool) -> [NSRect] {
        (locked ? previewWindows : desktop).filter { $0 !== win && $0.isVisible }.map { $0.frame }
    }
    func hideAlignmentGuides() {
        alignmentWindow?.orderOut(nil)
    }
    func showAlignmentGuides(frame:NSRect,area:NSRect,peers:[NSRect]) {
        guard !lockEvent, sessionLocked() != true else { hideAlignmentGuides(); return }
        let win:PassiveWindow
        if let existing = alignmentWindow { win = existing; if win.frame != area { win.setFrame(area,display:false) } }
        else {
            win = PassiveWindow(contentRect:area,styleMask:[.borderless],backing:.buffered,defer:false)
            win.isReleasedWhenClosed = false; win.isOpaque = false; win.backgroundColor = .clear
            win.hasShadow = false; win.ignoresMouseEvents = true; win.isMovable = false
            win.canBecomeVisibleWithoutLogin = false; win.level = .floating
            win.collectionBehavior = [.stationary,.ignoresCycle,.canJoinAllSpaces]
            win.contentView = AlignmentGuideView(frame:NSRect(origin:.zero,size:area.size))
            alignmentWindow = win
        }
        guard let v = win.contentView as? AlignmentGuideView else { return }
        v.frame = NSRect(origin:.zero,size:area.size)
        v.activeX = DragAlignment.matching(frame,area:area,peers:peers,horizontal:true).map { $0-area.minX }
        v.activeY = DragAlignment.matching(frame,area:area,peers:peers,horizontal:false).map { $0-area.minY }
        v.needsDisplay = true
        if !win.isVisible { win.orderFrontRegardless() }
    }
    func clear(_ windows:[PassiveWindow]) { hideAlignmentGuides(); for w in windows { w.orderOut(nil); w.close() } }
    func reloadDesktop() { clear(desktop); desktop = loadWidgets(false).prefix(40).compactMap { makeWindow($0,lock:false) }; if !hidden && !lockEvent && sessionLocked() != true { desktop.forEach { $0.orderFrontRegardless() } }; refreshWeather() }
    @objc func openEditor() {
        guard !lockEvent, sessionLocked() != true else { return }
        quickInspector?.cancel(); cancelDirectResize()
        if editor == nil { editor = Editor { [weak self] in self?.reloadDesktop(); self?.refreshMusic(); if self?.editingLockPreview == true { self?.displayLockPreview(editable:true) } } }
        else if editor?.window.isVisible == false { editor?.reloadSaved() }
        editor?.show()
    }
    func moveWidget(_ view:WidgetView, window win:PassiveWindow, origin:NSPoint, locked:Bool, commit:Bool) {
        // Never allow input callbacks on actual lock-screen windows or during authentication.
        guard !lockEvent, sessionLocked() != true, win.isVisible,
              (!locked || editingLockPreview),
              (locked ? previewWindows : desktop).contains(where: { $0 === win }),
              editor?.window.isVisible != true, quickInspector == nil, view.widget.positionLocked != true,
              let screen = NSScreen.screens.first ?? NSScreen.main else { return }
        let area = locked ? screen.frame : screen.visibleFrame
        var proposed = view.widget
        // Move the rendered rectangle, not an oversized unrenderable skin rectangle.
        proposed.width = Double(win.frame.width); proposed.height = Double(win.frame.height)
        proposed.x = Double(origin.x - area.minX)
        proposed.y = Double(area.maxY - origin.y - win.frame.height)
        let peers = alignmentPeers(excluding:win,locked:locked)
        let candidate = NSRect(origin:origin,size:win.frame.size)
        let snapped = NSEvent.modifierFlags.contains(.option) ? candidate : DragAlignment.snap(candidate,area:area,peers:peers)
        proposed.x = Double(snapped.minX-area.minX); proposed.y = Double(area.maxY-snapped.maxY)
        let frame = widgetFrame(proposed, in:area, locked:locked)
        if !commit { win.setFrame(frame, display:true); showAlignmentGuides(frame:frame,area:area,peers:peers); return }
        hideAlignmentGuides()
        var widgets = loadWidgets(locked)
        guard let i = widgets.firstIndex(where: { $0.id == view.widget.id }), widgets[i].positionLocked != true else {
            win.setFrame(widgetFrame(view.widget,in:area,locked:locked),display:true); return
        }
        // Preserve other attributes from the saved skin; only update geometry.
        widgets[i].x = Double(frame.minX - area.minX); widgets[i].y = Double(area.maxY - frame.maxY)
        widgets[i].width = Double(frame.width); widgets[i].height = Double(frame.height)
        do {
            try saveWidgets(widgets,locked)
            view.widget = widgets[i]; win.setFrame(frame,display:true); view.needsDisplay = true
        } catch {
            win.setFrame(widgetFrame(view.widget,in:area,locked:locked),display:true)
            alert("Unable to save widget position",error.localizedDescription)
        }
    }
    func liveWidget(_ proposed:Widget,view:WidgetView,window win:PassiveWindow,locked:Bool) {
        guard !lockEvent,sessionLocked() != true,win.isVisible,(!locked || editingLockPreview),
              (locked ? previewWindows : desktop).contains(where:{$0 === win}),
              let screen = NSScreen.screens.first ?? NSScreen.main else { return }
        let area = locked ? screen.frame : screen.visibleFrame
        let frame = widgetFrame(proposed,in:area,locked:locked)
        var visible = proposed
        visible.x = Double(frame.minX-area.minX); visible.y = Double(area.maxY-frame.maxY)
        visible.width = Double(frame.width); visible.height = Double(frame.height)
        view.widget = visible
        if win.frame != frame { win.setFrame(frame,display:false); view.frame = NSRect(origin:.zero,size:frame.size) }
        view.needsDisplay = true
    }
    func cancelDirectResize() {
        hideAlignmentGuides()
        for win in desktop + previewWindows {
            guard let v = win.contentView as? WidgetView,let original = v.resizeOriginal else { continue }
            v.resizeOriginal = nil; v.widget = original
            if let screen = NSScreen.screens.first ?? NSScreen.main {
                let isPreview = previewWindows.contains(where:{$0 === win})
                let frame = widgetFrame(original,in:isPreview ? screen.frame : screen.visibleFrame,locked:isPreview)
                win.setFrame(frame,display:true); v.frame = NSRect(origin:.zero,size:frame.size); v.needsDisplay = true
            }
        }
    }
    func editFromWidget(_ id:String, locked:Bool, action:String) {
        guard !lockEvent, sessionLocked() != true, quickInspector == nil, !locked || editingLockPreview else { return }
        if editor?.window.isVisible == true {
            alert("Finish the open layout editor first", "Apply & Save your changes or close the editor, then right-click the widget again."); return
        }
        var widgets = loadWidgets(locked)
        guard let i = widgets.firstIndex(where: { $0.id == id }) else { return }
        if action == "editor" {
            openEditor(); guard let e = editor else { return }
            e.profile.selectItem(at:locked ? 1 : 0); e.changeProfile(); e.select(i); return
        }
        var w = widgets[i]
        let activeWindow = (locked ? previewWindows : desktop).first { ($0.contentView as? WidgetView)?.widget.id == id }
        let activeView = activeWindow?.contentView as? WidgetView
        if action == "directResize" {
            guard w.positionLocked != true else { alert("Position is locked","Right-click and choose Unlock Position first."); return }
            cancelDirectResize()
            activeView?.resizeOriginal = w
            return
        }
        if action == "cancelResize" || action == "finishResize" {
            guard let win = activeWindow,let v = activeView,let original = v.resizeOriginal else { return }
            if action == "finishResize" {
                guard w.positionLocked != true else { cancelDirectResize(); return }
                w.x = v.widget.x; w.y = v.widget.y; w.width = v.widget.width; w.height = v.widget.height
                widgets[i] = w
                do { try saveWidgets(widgets,locked); v.resizeOriginal = nil; v.widget = w; v.needsDisplay = true }
                catch { alert("Unable to save size",error.localizedDescription) }
            } else { v.resizeOriginal = nil; liveWidget(original,view:v,window:win,locked:locked) }
            return
        }
        switch action {
        case "positionLock": w.positionLocked = !(w.positionLocked ?? false)
        case "appleLyrics": w.text = nil; lyricsLookupTime = .distantPast
        case "quick":
            guard let win = activeWindow,let view = activeView else { return }
            cancelDirectResize()
            let original = w
            let inspector = QuickInspector(widget:w,near:win.frame,locked:locked,preview:{ [weak self,weak win,weak view] draft in
                guard let self = self,let win = win,let view = view else { return }
                self.liveWidget(draft,view:view,window:win,locked:locked)
            },finished:{ [weak self,weak win,weak view] edited in
                guard let self = self else { return }; self.quickInspector = nil
                guard let win = win,let view = view else { return }
                guard let edited = edited, !self.lockEvent,self.sessionLocked() != true else {
                    self.liveWidget(original,view:view,window:win,locked:locked); return
                }
                var latest = loadWidgets(locked)
                guard let index = latest.firstIndex(where:{$0.id == id}) else { return }
                self.liveWidget(edited,view:view,window:win,locked:locked)
                latest[index] = view.widget
                do { try saveWidgets(latest,locked) }
                catch { self.liveWidget(original,view:view,window:win,locked:locked); alert("Unable to save widget",error.localizedDescription) }
            })
            quickInspector = inspector; inspector.show(); return
        case "sizeSmall", "sizeMedium", "sizeLarge":
            guard w.positionLocked != true else { return }
            let factor:Double = action == "sizeSmall" ? 0.75 : action == "sizeLarge" ? 1.5 : 1.0
            let base = defaultWidget(w.kind,locked:locked)
            w.width = base.width*factor; w.height = base.height*factor
        case "larger": w.size = min(320,(w.size ?? 24)+4); w.autoFit = false
        case "smaller": w.size = max(8,(w.size ?? 24)-4); w.autoFit = false
        case "transparent": w.opacity = 0
        case "italic": w.italic = !(w.italic ?? false)
        case "duplicate":
            guard widgets.count < (locked ? 8 : 40) else { alert("Widget limit reached", "Remove a widget before adding another."); return }
            var copy = w; copy.id = UUID().uuidString; copy.positionLocked = false; copy.x += 24; copy.y += 24; widgets.append(copy)
        case "remove":
            let a = NSAlert(); a.messageText = "Remove \(w.kind.capitalized) widget?"; a.addButton(withTitle:"Remove"); a.addButton(withTitle:"Cancel")
            NSApp.activate(ignoringOtherApps:true); guard a.runModal() == .alertFirstButtonReturn else { return }; widgets.remove(at:i)
        default: return
        }
        // An alert can run a nested event loop. Check the lock state again before saving.
        guard !lockEvent, sessionLocked() != true else { return }
        if action != "remove" { widgets[i] = w }
        do {
            try saveWidgets(widgets,locked)
            if locked { if editingLockPreview { displayLockPreview(editable:true) } }
            else { reloadDesktop() }
        } catch { if locked { if editingLockPreview { displayLockPreview(editable:true) } } else { reloadDesktop() }; alert("Unable to save widget",error.localizedDescription) }
    }
    @objc func screenChanged(_ n:Notification) {
        guard !sleeping else { return }
        quickInspector?.cancel(); cancelDirectResize()
        if !lockEvent && sessionLocked() != true { reloadDesktop(); if editingLockPreview { displayLockPreview(editable:true) } }
        else if lockEvent && sessionLocked() == true { hideLock(); showLock() }
    }
    @objc func willSleep(_ n:Notification) {
        sleeping = true; wakeGeneration += 1; lockGeneration += 1
        cancelDirectResize(); quickInspector?.cancel(); endLockPreview(); hideLock()
        desktop.forEach { $0.orderOut(nil) }
        rememberMusicDisplay(force:true)
        musicPosition = playbackNow(); musicSample = ProcessInfo.processInfo.systemUptime; awaitingPlaybackSample = true
        commandGeneration += 1; commandPending = false; musicRefreshQueued = false
        DiagnosticLogger.shared.info("System sleep: paused update loop")
    }
    @objc func displaysSleep(_ n:Notification) { screenAsleep = true; hideAlignmentGuides() }
    @objc func displaysWake(_ n:Notification) { screenAsleep = false; if !sleeping { scheduleWakeRefresh() } }
    @objc func didWake(_ n:Notification) { sleeping = false; screenAsleep = false; scheduleWakeRefresh() }
    func scheduleWakeRefresh() {
        wakeGeneration += 1; let generation = wakeGeneration
        DispatchQueue.main.asyncAfter(deadline:.now()+0.65) { [weak self] in
            guard let self = self, self.wakeGeneration == generation, !self.sleeping else { return }
            self.musicRetryAfter = .distantPast; self.lastPoll = .distantPast
            // Never infer an unlock from a missing session-state value.
            if self.sessionLocked() == false {
                self.lockEvent = false; self.lockGeneration += 1; self.hideLock(); self.reloadDesktop()
            } else if self.sessionLocked() == true {
                self.desktop.forEach { $0.orderOut(nil) }
                if self.lockEvent { self.showLock() } else { self.locked(Notification(name:Notification.Name("SAMWakeLocked"))) }
            }
            self.refreshMusic(urgent:true)
            if !self.lockEvent && self.sessionLocked() == false { self.refreshWeather() }
            DiagnosticLogger.shared.info("Display/system wake: refreshed available session")
        }
    }
    @objc func showHealth() {
        let state = SMAppService.mainApp.status == .enabled ? "Enabled" : SMAppService.mainApp.status == .requiresApproval ? "Needs approval" : "Not enabled"
        let last = lastMusicSuccess.map { DateFormatter.localizedString(from:$0,dateStyle:.none,timeStyle:.medium) } ?? "No successful sample this session"
        let music = remoteActive ? (musicPlaying ? "\(remoteSourceName) — Playing" : "\(remoteSourceName) — Paused") : (musicRunning() ? (musicHasTrack ? (musicPlaying ? "Playing" : "Paused / inactive") : "Open, no current sample") : "Closed — cached lyric retained")
        let skin = [false,true].map { skinStore.status($0) }.joined(separator:"\n")
        let details = ["Version: 4.0.0 (RC 2) • PID \(ProcessInfo.processInfo.processIdentifier)", "Desktop: \(desktop.count) windows; \(hidden ? "hidden" : "enabled")", "Lock: \(enabled ? "enabled" : "disabled") — \(lockStatus)", "Music: \(music)", "System media: \(remoteError)", "Last successful sample: \(last)", "Last query: \(lastMusicError)", "Lyrics: \(appleLyricsStatus)", "Launch at login: \(state)", skin, "Native permissions are managed in System Settings.", "Lock-window requests do not prove visual rendering."].joined(separator:"\n")
        alert("Widget — System Health",details)
    }
    @objc func refreshEngine() {
        guard !lockEvent, sessionLocked() != true else { return }
        quickInspector?.cancel(); cancelDirectResize(); endLockPreview(); hideLock(); reloadDesktop()
        musicRetryAfter = .distantPast; lastPoll = .distantPast; refreshMusic(urgent:true); refreshWeather()
        DiagnosticLogger.shared.info("Manual widget refresh")
    }
    @objc func recoverLayouts() {
        guard !lockEvent,sessionLocked() != true else { return }
        let a = NSAlert(); a.messageText = "Recover invalid layouts?"; a.informativeText = "Only damaged or missing layouts will be restored from their validated last-good copies. Existing valid layouts will not change. Invalid files are archived."
        a.addButton(withTitle:"Recover"); a.addButton(withTitle:"Cancel")
        guard a.runModal() == .alertFirstButtonReturn, !lockEvent, sessionLocked() != true else { return }
        do { var recovered = 0; for locked in [false,true] { if try skinStore.recover(locked) { recovered += 1 } }; refreshEngine(); alert("Layout recovery", "Restored \(recovered) layout(s). Check System Health for details.") }
        catch { alert("Recovery incomplete",error.localizedDescription) }
    }
    @objc func openDiagnostics() { DiagnosticLogger.shared.prepareFile(); NSWorkspace.shared.activateFileViewerSelecting([DiagnosticLogger.shared.logFileURL]) }

    @objc func toggleDesktop() { hideAlignmentGuides(); quickInspector?.cancel(); hidden.toggle(); desktopMenuItem.state = hidden ? .off : .on; UserDefaults.standard.set(hidden,forKey:"desktopHidden"); desktop.forEach { if hidden || lockEvent { $0.orderOut(nil) } else { $0.orderFrontRegardless() } } }
    func report(_ message:String) { guard lockStatus != message else { return }; lockStatus = message; DiagnosticLogger.shared.info("Lock: " + message); NSLog("Widget: %@",message) }
    @objc func showStatus() { alert("Lock widgets: \(enabled ? "Enabled" : "Disabled")",lockStatus + "\nLast lock music status: \(lockMusicStatus)\nSaved widgets: \(loadWidgets(true).count)\nUse the Lock screen layout, Apply & Save, then lock your Mac.") }
    func endLockPreview() { quickInspector?.cancel(); previewGeneration += 1; editingLockPreview = false; editLockMenuItem?.title = "Edit Lock Screen…"; clear(previewWindows); previewWindows = [] }
    func displayLockPreview(editable:Bool) {
        guard !lockEvent,sessionLocked() != true else { return }; endLockPreview(); editingLockPreview = editable; if editable { editLockMenuItem?.title = "Done Editing Lock Screen" }
        for widget in loadWidgets(true).prefix(8) {
            guard let w = makeWindow(widget,lock:true,editablePreview:editable) else { continue }
            w.canBecomeVisibleWithoutLogin = false; w.level = .floating
            previewWindows.append(w); w.orderFrontRegardless()
        }
        if !editable {
            let generation = previewGeneration
            DispatchQueue.main.asyncAfter(deadline:.now()+5) { [weak self] in guard let self = self,self.previewGeneration == generation else { return }; self.endLockPreview() }
        }
    }
    @objc func previewLock() { displayLockPreview(editable:false) }
    @objc func toggleEditLockPreview() { if editingLockPreview { endLockPreview() } else { displayLockPreview(editable:true) } }
    @objc func toggleLock() { enabled.toggle(); UserDefaults.standard.set(enabled,forKey:"lockEnabled"); toggle.state = enabled ? .on : .off; if !enabled { hideLock(); report("Disabled") } else { report("Armed — lock your Mac") } }
    @objc func sessionInactive(_ n:Notification) { cancelDirectResize(); quickInspector?.cancel(); desktop.forEach { $0.orderOut(nil) }; endLockPreview() }
    @objc func sessionActive(_ n:Notification) { if sessionLocked() == false { unlocked(n) } }
    @objc func locked(_ n:Notification) {
        cancelDirectResize()
        quickInspector?.cancel()
        lockEvent = true; lockGeneration += 1; let generation = lockGeneration
        reportLockMusic("Waiting for a locked playback sample")
        desktop.forEach { $0.orderOut(nil) }; endLockPreview(); editor?.window.orderOut(nil)
        guard enabled else { report("Lock received; widgets disabled"); return }
        report("Lock received; preparing saved layout")
        for delay in [0.4,1.0,2.0] { DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
            guard let self = self,self.lockGeneration == generation,self.lockEvent,self.overlays.isEmpty else { return }; self.showLock()
        } }
    }
    func showLock() {
        guard enabled,lockEvent,overlays.isEmpty,!sleeping,!screenAsleep else { return }
        let widgets = loadWidgets(true); guard !widgets.isEmpty else { report("No saved lock widgets"); return }
        if bridge == nil { bridge = LockSpace() }; guard let bridge = bridge else { report("Lock API unavailable"); return }
        for widget in widgets.prefix(8) {
            guard let w = makeWindow(widget,lock:true),bridge.attach(w) else { continue }; overlays.append(w); w.orderFrontRegardless()
        }
        report("Requested \(overlays.count) lock windows; visual confirmation required")
    }
    func hideLock() { clear(overlays); overlays.removeAll(); bridge?.conceal() }
    @objc func unlocked(_ n:Notification) { lockEvent = false; lockGeneration += 1; hideLock(); refreshMusic(); if !hidden && sessionLocked() != true { desktop.forEach { $0.orderFrontRegardless() } } }
    func tick() {
        // The display-wake handler refreshes music and visible widgets immediately.
        guard !sleeping, !screenAsleep else { return }
        ticks = (ticks + 1) % 240
        for w in allWindows + previewWindows where w.isVisible {
            guard let v = w.contentView as? WidgetView else { continue }
            let kind = v.widget.kind.lowercased()
            switch kind {
            case "music", "lyrics":
                if ticks % 4 == 0 || musicPlaying { updateView(v) }
            case "clock", "date", "calendar", "weather":
                if ticks % 4 == 0 { updateView(v) }
            case "battery", "storage":
                if ticks % 20 == 0 { updateView(v) }
            default:
                // Text/photos are rendered on creation and explicit edits, not by polling.
                break
            }
        }
        // Preserve active and paused polling intervals for responsive source switching.
        let interval: TimeInterval = musicPlaying ? 1 : (RemoteMusicCLI.path != nil ? 2 : 4)
        if Date().timeIntervalSince(lastPoll) >= interval { lastPoll = Date(); refreshMusic() }
        if ticks == 0 && !lockEvent { refreshWeather() }
    }
    static func runScript(_ source:String) -> String? {
        let p = Process(); p.executableURL = URL(fileURLWithPath:"/usr/bin/osascript"); p.arguments = ["-e",source]; let output = Pipe(); p.standardOutput = output; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }; let data = output.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); guard p.terminationStatus == 0 else { return nil }; return String(data:data,encoding:.utf8)?.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    func musicRunning() -> Bool { NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").contains { !$0.isTerminated } }
    @objc func musicChanged(_ notification:Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.musicEventGeneration += 1
            self.musicRetryAfter = .distantPast
            self.refreshMusic(urgent:true)
        }
    }
    func redrawPlayback() {
        for w in allWindows + previewWindows {
            if let v = w.contentView as? WidgetView, v.widget.kind == "music" || v.widget.kind == "lyrics" { updateView(v) }
        }
    }
    func refreshMusic(urgent:Bool = false) {
        guard !sleeping, !screenAsleep else { return }
        guard RemoteMusicCLI.path != nil else { if remoteActive { remoteActive = false; musicIdle(open:musicRunning()) }; refreshLocalMusic(urgent:urgent); return }
        let widgets = skinStore.cached(false) + skinStore.cached(true)
        guard widgets.contains(where:{$0.kind == "music" || $0.kind == "lyrics"}) else { return }
        guard !commandPending, !remoteBusy, !busy else { if urgent { musicRefreshQueued = true }; return }
        remoteBusy = true
        let generation = commandGeneration
        let eventGeneration = musicEventGeneration
        let wantsLyrics = widgets.contains(where:{$0.kind == "lyrics" && ($0.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty})
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = RemoteMusicCLI.read()
            let sampledAt = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async {
                guard let self = self else { return }; self.remoteBusy = false
                let queued = self.musicRefreshQueued
                self.musicRefreshQueued = false
                defer {
                    if queued && !self.sleeping && !self.screenAsleep && !self.commandPending {
                        if self.busy { self.musicRefreshQueued = true }
                        else { self.refreshMusic(urgent:true) }
                    }
                }
                guard !self.sleeping, !self.screenAsleep, generation == self.commandGeneration,
                      eventGeneration == self.musicEventGeneration, !self.commandPending else { return }
                switch result {
                case .sample(let sample):
                    self.remoteError = sample.sourceName + " — system Now Playing"
                    if !sample.playing && self.musicRunning() {
                        // A paused receiver can remain in Now Playing after AirPlay disconnects.
                        self.refreshLocalMusic(urgent:urgent, pausedRemote:sample, remoteSampledAt:sampledAt)
                    } else { self.applyRemote(sample, sampledAt:sampledAt, wantsLyrics:wantsLyrics) }
                case .other:
                    self.remoteError = "No compatible non-Music session"
                    if self.remoteActive {
                        self.remoteActive = false; self.awaitingPlaybackSample = true
                        self.musicRetryAfter = .distantPast
                        if !self.musicRunning() { self.musicIdle(open:false); self.redrawPlayback() }
                    }
                    self.refreshLocalMusic(urgent:urgent)
                case .failure:
                    self.remoteError = "Media-control query failed"
                    if self.remoteActive {
                        self.musicPosition = self.playbackNow(); self.musicSample = ProcessInfo.processInfo.systemUptime; self.awaitingPlaybackSample = true
                        self.lastMusicError = self.remoteError
                        if self.lockEvent { self.reportLockMusic("System media sample unavailable; holding last position") }
                    } else { self.refreshLocalMusic(urgent:urgent) }
                }
            }
        }
    }
    func applyRemote(_ sample:RemoteMusicSample,sampledAt:Double,wantsLyrics:Bool) {
        if !remoteActive { DiagnosticLogger.shared.info("Playback source switched to system Now Playing") }
        remoteActive = true; remoteRate = sample.rate; remoteSourceName = sample.sourceName
        let changed = lastTrack != sample.identity
        let title = sample.title + "\n" + sample.artist
        if heldMusicTitle != title { heldMusicTitle = title; UserDefaults.standard.set(title,forKey:"heldMusicTitle") }
        if changed {
            lastTrack = sample.identity; artworkIdentity = []; artworkRetryAfter = .distantPast
            if artworkKey != lastTrack { artwork = nil; artworkKey = "" }
        }
        musicAppOpen = true; musicHasTrack = true; musicPlaying = sample.playing; hasMusicSample = true
        awaitingPlaybackSample = false; stoppedSamples = 0
        musicText = title; musicPosition = sample.position; musicDuration = sample.duration; musicSample = sampledAt
        musicProgress = sample.position/sample.duration; lastMusicSuccess = Date(); lastMusicError = "OK — system Now Playing"
        rememberMusicDisplay(force:changed)
        let track = TrackInfo(title:sample.title,artist:sample.artist,album:sample.album,duration:sample.duration,position:sample.position,state:sample.playing ? .playing : .paused)
        acceptLyricsTrack(wantsLyrics ? track : nil); redrawPlayback(); requestRemoteArtwork()
        if lockEvent { reportLockMusic("Live system Now Playing samples") }
    }
    func requestRemoteArtwork() {
        guard remoteActive, !artworkBusy, artwork == nil, Date() >= artworkRetryAfter else { return }
        let key = lastTrack; artworkBusy = true; artworkRetryAfter = Date().addingTimeInterval(5)
        artworkQueue.async { [weak self] in
            let result = RemoteMusicCLI.read(artwork:true)
            DispatchQueue.main.async {
                guard let self = self else { return }; self.artworkBusy = false
                guard self.remoteActive, self.lastTrack == key else { return }
                if case .sample(let sample) = result, sample.identity == key, let data = sample.artwork, data.count <= 12_000_000, let image = NSImage(data:data) {
                    self.artwork = image; self.artworkKey = key; self.cacheArtwork(data,key:key); self.redrawPlayback()
                }
            }
        }
    }
    func refreshLocalMusic(urgent:Bool = false, pausedRemote:RemoteMusicSample? = nil, remoteSampledAt:Double = 0) {
        guard !sleeping else { return }
        let onLock = lockEvent || sessionLocked() == true
        let widgets = skinStore.cached(false) + skinStore.cached(true)
        guard widgets.contains(where:{$0.kind == "music" || $0.kind == "lyrics"}) else { return }
        let wantsLyrics = widgets.contains(where:{$0.kind == "lyrics" && ($0.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty})
        func usePausedRemote() -> Bool {
            guard let sample = pausedRemote else { return false }
            applyRemote(sample,sampledAt:remoteSampledAt,wantsLyrics:wantsLyrics)
            return true
        }
        // Do not let an idle poll cancel a playback command during a cold launch.
        if commandPending { if urgent { musicRefreshQueued = true }; return }
        guard musicRunning() else {
            if usePausedRemote() { return }
            if musicAppOpen || musicHasTrack { musicIdle(open:false); redrawPlayback() }
            if onLock { reportLockMusic("Music is not running — holding last lyric") }; return
        }
        musicAppOpen = true
        // Do not cause a first-time Automation permission prompt on a locked Mac.
        if onLock && (!enabled || !hasLocalMusicSample) { _ = usePausedRemote(); return }
        guard Date() >= musicRetryAfter else { _ = usePausedRemote(); return }
        if busy || commandPending { if urgent { musicRefreshQueued = true }; return }
        musicRefreshQueued = false
        busy = true
        let generation = commandGeneration
        let eventGeneration = musicEventGeneration
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let script = """
            if application id "com.apple.Music" is not running then return "Music closed"
            with timeout of 5 seconds
              tell application id "com.apple.Music"
                set stateBefore to player state as string
                if stateBefore is "stopped" then return "Nothing playing"
                set t to current track
                set ident to ""
                try
                  set ident to (persistent ID of t) as text
                end try
                set trackName to name of t
                set trackArtist to artist of t
                set trackAlbum to album of t
                set trackDuration to duration of t as string
                set trackPosition to player position as string
                set trackState to player state as string
                if trackState is not stateBefore then return "Track changing"
                if ident is not "" then
                  if (persistent ID of current track as text) is not ident then return "Track changing"
                end if
                return trackName & linefeed & trackArtist & linefeed & trackPosition & linefeed & trackDuration & linefeed & trackState & linefeed & "album:" & trackAlbum & linefeed & "id:" & ident
              end tell
            end timeout
            """
            let result = Studio.runScript(script)
            let sampledAt = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async {
                guard let self = self else { return }; self.busy = false
                defer {
                    if self.musicRefreshQueued { self.musicRefreshQueued = false; self.refreshMusic(urgent:true) }
                }
                guard !self.sleeping, !self.screenAsleep, generation == self.commandGeneration, eventGeneration == self.musicEventGeneration else { return }
                func useRemoteFallback() -> Bool {
                    guard let sample = pausedRemote else { return false }
                    self.applyRemote(sample,sampledAt:remoteSampledAt,wantsLyrics:wantsLyrics)
                    return true
                }
                guard self.musicRunning() else { if !useRemoteFallback() { self.musicIdle(open:false); self.redrawPlayback() }; return }
                guard let result = result else {
                    self.musicRetryAfter = Date().addingTimeInterval(self.lockEvent ? 3 : (self.hasMusicSample ? 2 : 20))
                    if self.lastMusicError != "Music query failed" { DiagnosticLogger.shared.warning("Music query failed; backing off") }
                    self.lastMusicError = "Music query failed"
                    if useRemoteFallback() { return }
                    if self.lockEvent { self.reportLockMusic("Music query unavailable; estimating last known track until its end") }
                    else if !self.hasMusicSample { self.musicText = "Music unavailable — check Automation permission" }
                    return
                }
                if result == "Track changing" { return } // next notification or fallback retries
                if result == "Music closed" { if !useRemoteFallback() { self.lastMusicError = result; self.musicIdle(open:self.musicRunning()); self.redrawPlayback() }; return }
                if result == "Nothing playing" {
                    if useRemoteFallback() { return }
                    self.stoppedSamples += 1
                    if self.musicHasTrack && self.stoppedSamples < 2 {
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { [weak self] in self?.refreshMusic(urgent:true) }
                        return
                    }
                    self.lastMusicError = result; self.musicIdle(open:self.musicRunning()); self.redrawPlayback(); return
                }
                let parts = result.components(separatedBy:"\n")
                guard parts.count >= 7,
                    let rawPos = Double(parts[2].replacingOccurrences(of:",",with:".")), rawPos.isFinite,
                    let duration = Double(parts[3].replacingOccurrences(of:",",with:".")), duration.isFinite, duration > 0, duration < 864000 else { _ = useRemoteFallback(); return }
                let position = max(0, min(duration,rawPos))
                let track = TrackInfo(title:parts[0],artist:parts[1],album:String(parts[5].dropFirst(6)),duration:duration,position:position,state:PlayerState(appleScriptValue:parts[4]))
                guard track.state == .playing || track.state == .paused else { _ = useRemoteFallback(); return }
                if pausedRemote != nil && !PlaybackSourcePolicy.preferLocal(remotePlaying:false,localPlaying:track.state == .playing,localHasTrack:true,previousRemote:self.remoteActive,previousHasTrack:self.musicHasTrack) { _ = useRemoteFallback(); return }
                if self.remoteActive { DiagnosticLogger.shared.info("Playback source switched to Mac Music") }
                self.remoteActive = false; self.remoteRate = 1
                if pausedRemote != nil { self.remoteError = "Paused system session ignored — Mac Music selected" }
                self.stoppedSamples = 0; self.awaitingPlaybackSample = false
                let title = parts.prefix(2).joined(separator:"\n")
                let identity = [parts[0],parts[1],parts[5],parts[6]]
                let key = identity.joined(separator:"\n") + "|" + String(duration)
                let changed = self.lastTrack != key
                self.hasMusicSample = true; self.hasLocalMusicSample = true; self.musicRetryAfter = .distantPast
                self.lastMusicSuccess = Date(); self.lastMusicError = "OK"
                self.musicAppOpen = true; self.musicHasTrack = true
                if self.heldMusicTitle != title { self.heldMusicTitle = title; UserDefaults.standard.set(title,forKey:"heldMusicTitle") }
                self.musicText = title; self.musicProgress = duration > 0 ? position/duration : 0
                self.musicPosition = position; self.musicDuration = duration; self.musicSample = sampledAt
                self.musicPlaying = track.state == .playing
                if changed {
                    self.lastTrack = key; self.artworkIdentity = identity
                    if self.artworkKey != key { self.artwork = nil; self.artworkKey = "" }
                    self.artworkRetryAfter = .distantPast
                }
                self.rememberMusicDisplay(force:changed)
                // Publish title/time/lyrics immediately, before any artwork I/O.
                self.acceptLyricsTrack(wantsLyrics ? track : nil)
                self.redrawPlayback()
                self.requestCurrentArtwork()
                if self.lockEvent { self.reportLockMusic("Live Music samples received") }
            }
        }
    }
    func requestCurrentArtwork() {
        guard !remoteActive, !artworkBusy, musicHasTrack, !lastTrack.isEmpty, artwork == nil,
              Date() >= artworkRetryAfter, musicRunning() else { return }
        let key = lastTrack, identity = artworkIdentity
        artworkBusy = true
        artworkRetryAfter = Date().addingTimeInterval(10)
        artworkQueue.async { [weak self] in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("sam-art-\(UUID().uuidString).img")
            defer { try? FileManager.default.removeItem(at:url) }
            let path = url.path.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"")
            let script = """
            if application id "com.apple.Music" is not running then return "none"
            with timeout of 4 seconds
              tell application id "com.apple.Music"
                set t to current track
                if (count of artworks of t) is 0 then return "none"
                set ident to ""
                try
                  set ident to (persistent ID of t) as text
                end try
                set tag to (name of t) & linefeed & (artist of t) & linefeed & "album:" & (album of t) & linefeed & "id:" & ident
                set artworkData to raw data of artwork 1 of t
                if ident is not "" then
                  if (persistent ID of current track as text) is not ident then return "Track changing"
                end if
              end tell
            end timeout
            set f to open for access (POSIX file "\(path)") with write permission
            try
              set eof f to 0
              write artworkData to f
              close access f
            on error
              close access f
              return "none"
            end try
            return tag
            """
            let result = Studio.runScript(script)
            let bytes = (try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
            let data = result?.components(separatedBy:"\n") == identity && bytes > 0 && bytes <= 12_000_000 ? (try? Data(contentsOf:url)) : nil
            DispatchQueue.main.async {
                guard let self = self else { return }; self.artworkBusy = false
                if self.lastTrack == key && self.musicHasTrack && self.artworkIdentity == identity, let data = data {
                    if let image = NSImage(data:data) {
                        self.artwork = image; self.artworkKey = key
                        self.cacheArtwork(data,key:key); self.redrawPlayback()
                    }
                }
                // One artwork job at a time; an old track must never replace the new cover.
                if self.lastTrack != key { self.requestCurrentArtwork() }
            }
        }
    }
    @objc func toggleOnlineLyrics() {
        if !onlineLyricsEnabled {
            let dialog = NSAlert(); dialog.messageText = "Enable online lyrics?"
            dialog.informativeText = "Widget sends the current song title, artist, album and duration to LRCLIB (lrclib.net) when local lyrics are missing. No music-service credentials are sent. Full results stay in memory; the existing last displayed line may be saved locally. You can turn this off anytime."
            dialog.addButton(withTitle:"Enable"); dialog.addButton(withTitle:"Cancel")
            guard dialog.runModal() == .alertFirstButtonReturn else { return }
        }
        UserDefaults.standard.set(!onlineLyricsEnabled,forKey:"onlineLyricsOptIn")
        onlineLyricsGeneration += 1; onlineLyricsAttempts.removeAll()
        onlineLyricsMenu?.state = onlineLyricsEnabled ? .on : .off
        if !onlineLyricsEnabled {
            lyricDocuments = lyricDocuments.filter { $0.value.source != "LRCLIB" }
            if appleLyrics.source == "LRCLIB" { appleLyrics = .empty }
        }
        lyricsLookupTime = .distantPast; acceptLyricsTrack(currentLyricsTrack); redrawPlayback()
    }
    // Native cache takes priority; online fallback is opt-in and bounded.
    func acceptLyricsTrack(_ track: TrackInfo?) {
        currentLyricsTrack = track
        let key = track.map { $0.identityKey + "|" + $0.album.lowercased() } ?? ""
        if key != lyricsKey {
            lyricsKey = key; appleLyrics = lyricDocuments[key] ?? .empty; lyricsLookupTime = .distantPast
            appleLyricsStatus = key.isEmpty ? "Play a song" : (appleLyrics.lines.isEmpty ? "Looking for lyrics…" : appleLyrics.source)
        }
        guard let track = track, !lyricsBusy, appleLyrics.lines.isEmpty,
              Date().timeIntervalSince(lyricsLookupTime) >= 15 else { return }
        lyricsBusy = true; lyricsLookupTime = Date()
        let provider = lyricsProvider
        lyricsQueue.async { [weak self] in
            var document = provider.lyrics(for:track)
            if document.lines.isEmpty {
                let filename = (track.artist + " - " + track.title).replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:":",with:"_") + ".lrc"
                let lines = readLyrics(configFolder.appendingPathComponent("Lyrics",isDirectory:true).appendingPathComponent(filename))
                if !lines.isEmpty { document = LyricsDocument(lines:lines,plainText:nil,source:"Local LRC",isSynced:true,wordTiming:.none) }
            }
            let resolved = document
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                guard self.lyricsKey == key else { self.finishLyrics(.empty,key:key); return }
                guard resolved.lines.isEmpty, self.onlineLyricsEnabled, UniversalLyrics.eligible(track),
                      Date().timeIntervalSince(self.onlineLyricsAttempts[key] ?? .distantPast) >= 120 else { self.finishLyrics(resolved,key:key); return }
                if self.onlineLyricsAttempts.count >= 100 { self.onlineLyricsAttempts = self.onlineLyricsAttempts.filter { Date().timeIntervalSince($0.value) < 120 }; if self.onlineLyricsAttempts.count >= 100 { self.finishLyrics(resolved,key:key); return } }
                self.onlineLyricsAttempts[key] = Date()
                let generation = self.onlineLyricsGeneration
                Task { [weak self] in
                    let online = await UniversalLyrics.fetch(track)
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self else { return }
                        self.finishLyrics(self.onlineLyricsEnabled && self.onlineLyricsGeneration == generation ? online : .empty,key:key)
                    }
                }
            }
        }
    }
    func finishLyrics(_ document:LyricsDocument,key:String) {
        lyricsBusy = false
        guard lyricsKey == key else { acceptLyricsTrack(currentLyricsTrack); return }
        appleLyrics = document
        if !document.lines.isEmpty {
            if lyricDocuments.count >= 12, let oldest = lyricDocuments.keys.first { lyricDocuments.removeValue(forKey:oldest) }
            lyricDocuments[key] = document
        }
        appleLyricsStatus = document.lines.isEmpty ? (onlineLyricsEnabled ? "No matching timed lyrics yet" : (remoteActive ? "No local lyrics — enable online lyrics or import LRC" : "Open Lyrics in Apple Music to load this song")) : document.source
        redrawPlayback()
    }
    func command(_ action:String) {
        guard !sleeping,!lockEvent,sessionLocked() != true,!commandPending else { return }
        // A vanished third-party session may leave its title/artwork on screen.
        // Never redirect a click on that cached display to Apple Music.
        let heldExternal = !musicHasTrack && heldMusicKey.hasPrefix("remote|")
        guard !heldExternal else { refreshMusic(urgent:true); return }
        guard RemoteMusicCLI.path != nil else { if !remoteActive { commandLocal(action) }; return }
        let pauseIntent = musicHasTrack && musicPlaying
        let expectedRemote = remoteActive
        let expectedKey = lastTrack
        let isSeek = action.hasPrefix("seek:")
        let now = ProcessInfo.processInfo.systemUptime
        guard isSeek || now - lastTransportAt >= 0.35 else { return }
        commandGeneration += 1; let generation = commandGeneration; commandPending = true
        musicCommandQueue.async { [weak self] in
            let result = RemoteMusicCLI.read()
            DispatchQueue.main.async {
                guard let self = self, self.commandGeneration == generation else { return }
                guard !self.sleeping,!self.lockEvent,self.sessionLocked() != true else { self.commandPending = false; return }
                switch result {
                case .sample(let sample):
                    if !sample.playing && !expectedRemote && self.musicRunning() && self.musicHasTrack {
                        self.commandPending = false
                        self.commandLocal(action)
                        return
                    }
                    // A new active session appeared after the widget drew its controls. Refresh before acting.
                    guard expectedRemote && expectedKey == sample.identity else {
                        self.commandPending = false; self.refreshMusic(urgent:true); return
                    }
                    guard (!isSeek || (expectedRemote && expectedKey == sample.identity)),
                          let args = RemoteMusicCLI.arguments(action:action,sample:sample,pauseIntent:expectedRemote ? pauseIntent : sample.playing) else {
                        self.commandPending = false; self.refreshMusic(urgent:true); return
                    }
                    self.lastTransportAt = ProcessInfo.processInfo.systemUptime
                    self.musicCommandQueue.async { [weak self] in
                        var sent = false
                        if case .sample(let latest) = RemoteMusicCLI.read(), latest.identity == expectedKey,
                           let verified = RemoteMusicCLI.arguments(action:action,sample:latest,pauseIntent:pauseIntent), verified == args {
                            sent = RemoteMusicCLI.run(verified) != nil
                        }
                        DispatchQueue.main.async {
                            guard let self = self, self.commandGeneration == generation else { return }
                            self.commandPending = false
                            if !sent { self.lastMusicError = "System media command failed" }
                            self.refreshMusic(urgent:true)
                        }
                    }
                case .other:
                    self.commandPending = false
                    // Never launch a second player as a fallback to a vanished AirPlay session.
                    if expectedRemote { self.refreshMusic(urgent:true); return }
                    self.commandLocal(action)
                case .failure:
                    self.commandPending = false; self.lastMusicError = "Could not verify playback source"; self.refreshMusic(urgent:true)
                }
            }
        }
    }
    func commandLocal(_ action:String) {
        guard !sleeping,!lockEvent,sessionLocked() != true, !commandPending else { return }
        let isSeek = action.hasPrefix("seek:")
        let now = ProcessInfo.processInfo.systemUptime
        if !isSeek && now - lastTransportAt < 0.35 { return }
        musicRetryAfter = .distantPast
        let wasClosed = !musicRunning()
        let operation:String
        if action.hasPrefix("seek:"), let seconds = Double(action.dropFirst(5)), seconds.isFinite, !wasClosed, musicHasTrack, musicDuration > 0 {
            let position = min(musicDuration,max(0,seconds))
            operation = "set player position to " + String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),position)
        } else {
            guard ["previous track","playpause","next track"].contains(action) else { return }
            lastTransportAt = now
            if action == "playpause" {
                // The displayed button specifies intent; never toggle a potentially stale state.
                operation = !wasClosed && musicHasTrack && musicPlaying ? "pause" : "play"
            } else if wasClosed {
                // Only an explicit user click on a closed player requests playback after launch.
                operation = action + "\nplay"
            } else { operation = action }
        }
        commandGeneration += 1; let generation = commandGeneration; commandPending = true
        for win in allWindows + previewWindows { if let v = win.contentView as? WidgetView { updateView(v) } }
        func send() {
            guard self.commandGeneration == generation else { return }
            guard !self.sleeping, !self.lockEvent, self.sessionLocked() != true else { self.commandPending = false; return }
            self.musicCommandQueue.async { [weak self] in
                let script = "if application id \"com.apple.Music\" is not running then return \"closed\"\nwith timeout of 8 seconds\n tell application id \"com.apple.Music\"\n" + operation + "\nend tell\nend timeout\nreturn \"ok\""
                let result = Studio.runScript(script)
                DispatchQueue.main.async {
                    guard let self = self, self.commandGeneration == generation else { return }
                    self.commandPending = false
                    if result != "ok" { NSLog("Widget: Music playback command did not complete") }
                    self.refreshMusic(urgent:true)
                }
            }
        }
        if wasClosed {
            let config = NSWorkspace.OpenConfiguration(); config.activates = false
            NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:"/System/Applications/Music.app"),configuration:config) { [weak self] app,error in
                DispatchQueue.main.async {
                    guard let self = self, self.commandGeneration == generation else { return }
                    guard app != nil else {
                        self.commandPending = false
                        NSLog("Widget: Music launch failed: %@",error?.localizedDescription ?? "unknown error")
                        return
                    }
                    self.musicAppOpen = true
                    send()
                }
            }
        } else { send() }
    }
    @objc func previous() { command("previous track") }; @objc func playPause() { command("playpause") }; @objc func next() { command("next track") }
    func refreshWeather() {
        for w in (loadWidgets(false)+loadWidgets(true)).filter({$0.kind == "weather"}) {
            let key = w.text ?? ""; let pieces = key.split(separator:",").map{$0.trimmingCharacters(in:.whitespaces)}
            guard pieces.count == 2,let lat = Double(pieces[0]),let lon = Double(pieces[1]),lat.isFinite,lon.isFinite,abs(lat)<=90,abs(lon)<=180 else { continue }
            guard !weatherPending.contains(key),Date().timeIntervalSince(weatherTime[key] ?? .distantPast)>900 else { continue }
            var components = URLComponents(string:"https://api.open-meteo.com/v1/forecast")!; components.queryItems = [URLQueryItem(name:"latitude",value:String(lat)),URLQueryItem(name:"longitude",value:String(lon)),URLQueryItem(name:"current",value:"temperature_2m,weather_code")]
            guard let url = components.url else { continue }; weatherPending.insert(key); weatherTime[key] = Date(); weather[key] = weather[key] ?? "Loading weather…"
            URLSession.shared.dataTask(with:url) { [weak self] data,_,_ in
                var result = "Weather unavailable"
                if let data = data,let obj = (try? JSONSerialization.jsonObject(with:data)) as? [String:Any],let current = obj["current"] as? [String:Any],let temp = current["temperature_2m"] as? NSNumber {
                    let code = (current["weather_code"] as? NSNumber)?.intValue ?? -1; let condition = code == 0 ? "Clear" : (1...3).contains(code) ? "Cloudy" : (45...48).contains(code) ? "Fog" : (51...67).contains(code) ? "Rain" : (71...77).contains(code) ? "Snow" : (80...82).contains(code) ? "Showers" : (95...99).contains(code) ? "Thunderstorms" : "Weather"
                    result = "\(Int(temp.doubleValue.rounded()))°C\n\(condition)"
                }
                DispatchQueue.main.async { self?.weatherPending.remove(key); self?.weather[key] = result }
            }.resume()
        }
    }
    @objc func toggleLogin() { UserDefaults.standard.set(true,forKey:"loginPreferenceInitialized"); do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }; loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off; if SMAppService.mainApp.status == .requiresApproval { alert("Approval needed","Enable Widget in System Settings → General → Login Items.") } } catch { alert("Login item unavailable",error.localizedDescription) } }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ n:Notification) { rememberMusicDisplay(force:true); hideLock(); endLockPreview(); clear(desktop); timer?.invalidate(); DiagnosticLogger.shared.info("Normal termination") }
}
// Kernel releases this advisory lock automatically if the process crashes.
try? FileManager.default.createDirectory(at:configFolder,withIntermediateDirectories:true)
let instancePath = configFolder.appendingPathComponent(".instance.lock").path
let instanceFD = Darwin.open(instancePath,O_CREAT | O_RDWR | O_NOFOLLOW, mode_t(S_IRUSR | S_IWUSR))
if instanceFD < 0 { fputs("Widget: cannot open instance lock\n",stderr); exit(1) }
if flock(instanceFD, LOCK_EX | LOCK_NB) != 0 { close(instanceFD); exit(0) }
let app = NSApplication.shared
let delegate = Studio()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
close(instanceFD)
