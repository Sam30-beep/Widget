import Foundation

/// All calls are made on the AppKit main thread. No automatic writes to corrupt primary files.
final class SkinStore {
    enum Failure: LocalizedError {
        case invalid(String)
        var errorDescription: String? { if case .invalid(let why) = self { return why }; return nil }
    }
    private let folder: URL
    private var values: [Bool:[Widget]] = [:]
    private var messages: [Bool:String] = [:]
    private var refreshed: [Bool:Date] = [:]
    init(folder: URL) { self.folder = folder }
    private func path(_ locked:Bool) -> URL { folder.appendingPathComponent(locked ? "lock.json" : "desktop.json") }
    private func backup(_ locked:Bool) -> URL { path(locked).appendingPathExtension("last-good") }
    static func decode(_ data:Data, locked:Bool) throws -> [Widget] {
        guard data.count <= 2_000_000 else { throw Failure.invalid("Skin exceeds 2 MB") }
        let w = try JSONDecoder().decode([Widget].self,from:data)
        guard w.count <= (locked ? 8 : 40) else { throw Failure.invalid("Too many widgets in skin") }
        var ids = Set<String>()
        for item in w {
            guard !item.id.isEmpty,ids.insert(item.id).inserted else { throw Failure.invalid("Duplicate or empty widget ID") }
            let metrics = [item.x,item.y,item.width,item.height] + [item.size,item.opacity,item.weight,item.radius,item.tracking,item.lineSpacing,item.padding,item.textOpacity,item.borderWidth,item.shadow,item.lyricOffset].compactMap{$0}
            guard metrics.allSatisfy({$0.isFinite && abs($0) <= 100_000}),item.width > 0,item.height > 0 else { throw Failure.invalid("Invalid widget dimensions or style values") }
        }
        return w
    }
    private func read(_ url:URL, _ locked:Bool) throws -> ([Widget],Data) {
        let n = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard n <= 2_000_000 else { throw Failure.invalid("Skin exceeds 2 MB") }
        let d = try Data(contentsOf:url); return (try Self.decode(d,locked:locked),d)
    }
    func cached(_ locked:Bool) -> [Widget] {
        // Inspect external JSON edits at most once every 10 seconds during playback.
        if let v = values[locked], Date().timeIntervalSince(refreshed[locked] ?? .distantPast) < 10 { return v }
        return load(locked)
    }
    func load(_ locked:Bool) -> [Widget] {
        refreshed[locked] = Date()
        if let (w,d) = try? read(path(locked),locked) {
            do {
                let old = try? Data(contentsOf:backup(locked))
                if old != d { try d.write(to:backup(locked),options:.atomic) }
                messages[locked] = "Valid • recovery copy available"
            } catch { messages[locked] = "Valid • backup write failed" }
            values[locked] = w; return w
        }
        if let (w,_) = try? read(backup(locked),locked) {
            messages[locked] = "Primary invalid or missing • using recovery copy"
            values[locked] = w; return w
        }
        messages[locked] = "Invalid or missing • no disk recovery copy"
        return values[locked] ?? []
    }
    func save(_ w:[Widget], _ locked:Bool) throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted,.sortedKeys]
        let d = try e.encode(w); _ = try Self.decode(d,locked:locked)
        // If the primary is damaged, keep it as an archive before any user-initiated save.
        try archiveInvalid(locked)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try d.write(to:path(locked),options:.atomic)
        values[locked] = w; refreshed[locked] = Date()
        do { try d.write(to:backup(locked),options:.atomic); messages[locked] = "Valid • recovery copy available" }
        catch { messages[locked] = "Valid • backup write failed" }
    }
    private func archiveInvalid(_ locked:Bool) throws {
        let p = path(locked)
        if FileManager.default.fileExists(atPath:p.path), (try? read(p,locked)) == nil {
            try FileManager.default.copyItem(at:p,to:p.appendingPathExtension("damaged-" + UUID().uuidString))
        }
    }
    @discardableResult func recover(_ locked:Bool) throws -> Bool {
        if (try? read(path(locked),locked)) != nil { return false }
        guard let (w,_) = try? read(backup(locked),locked) else { return false }
        try save(w,locked); return true
    }
    func status(_ locked:Bool) -> String {
        _ = load(locked)
        return (locked ? "Lock layout: " : "Desktop layout: ") + (messages[locked] ?? "Unknown")
    }
}
