import Foundation

struct RemoteMusicSample {
    let sourceID: String
    let sourceName: String
    let title: String
    let artist: String
    let album: String
    let identity: String
    let duration: Double
    let position: Double
    let rate: Double
    let playing: Bool
    let commands: Set<Int>
    let artwork: Data?

    init?(_ object: [String:Any]) {
        // Music.app retains its native AppleScript backend. Other applications
        // can expose their current timed media through the system session.
        guard Self.isEligible(object),
              let source = object["bundleIdentifier"] as? String,
              let title = object["title"] as? String, !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              let playing = object["playing"] as? Bool,
              let duration = (object["duration"] as? NSNumber)?.doubleValue,
              duration.isFinite, duration > 0, duration < 864000 else { return nil }
        let parent = object["parentApplicationBundleIdentifier"] as? String ?? ""
        sourceID = source
        sourceName = Self.name(for: parent.isEmpty ? source : parent, source:source)
        self.title = title; self.artist = object["artist"] as? String ?? ""
        self.album = object["album"] as? String ?? ""
        self.duration = duration; self.playing = playing
        let r = (object["playbackRate"] as? NSNumber)?.doubleValue ?? (playing ? 1 : 0)
        rate = playing && r.isFinite ? max(0,min(4,r)) : 0
        let elapsed = (object["elapsedTimeNow"] as? NSNumber)?.doubleValue ?? (object["elapsedTime"] as? NSNumber)?.doubleValue ?? 0
        position = elapsed.isFinite ? max(0,min(duration,elapsed)) : 0
        let identifier = object["contentItemIdentifier"] as? String ?? ""
        // Include source and process identity so identical tracks in two apps
        // cannot share command or artwork validation keys.
        let process = (object["processIdentifier"] as? NSNumber)?.stringValue ?? ""
        identity = ["remote",source,parent,process,identifier,title,artist,album,String(duration)].joined(separator:"|")
        commands = Set((object["supportedCommands"] as? [[String:Any]] ?? []).compactMap { entry in
            guard entry["enabled"] as? Bool == true else { return nil }
            return (entry["id"] as? NSNumber)?.intValue
        })
        if let encoded = object["artworkData"] as? String, encoded.utf8.count < 16_000_000 {
            artwork = Data(base64Encoded:encoded)
        } else { artwork = nil }
    }
    static func isEligible(_ object:[String:Any]) -> Bool {
        guard let source = object["bundleIdentifier"] as? String,
              !source.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return false }
        let parent = object["parentApplicationBundleIdentifier"] as? String ?? ""
        if source == "com.apple.controlcenter" {
            return object["mediaType"] as? String == "MRMediaRemoteMediaTypeMusic"
        }
        return source != "com.apple.Music" && parent != "com.apple.Music"
    }
    static func name(for id:String, source:String) -> String {
        if source == "com.apple.controlcenter" { return "AirPlay" }
        switch id.lowercased() {
        case "com.spotify.client": return "Spotify"
        case "com.apple.safari": return "Safari"
        case "com.google.chrome": return "Chrome"
        case "org.mozilla.firefox": return "Firefox"
        case "com.microsoft.edgemac": return "Edge"
        case "com.brave.browser": return "Brave"
        case "org.videolan.vlc": return "VLC"
        default: return id
        }
    }
}

enum RemoteMusicRead { case sample(RemoteMusicSample), other, failure }
enum RemoteMusicCLI {
    static var path: String? { ["/opt/homebrew/bin/media-control","/usr/local/bin/media-control"].first { FileManager.default.isExecutableFile(atPath:$0) } }
    // All invocations are on background queues. A timeout avoids hanging the app.
    static func run(_ args:[String]) -> Data? {
        guard let executable = path else { return nil }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:executable); process.arguments = args
        process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+4,execute:deadline)
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit(); deadline.cancel()
        return process.terminationStatus == 0 && data.count <= 20_000_000 ? data : nil
    }
    static func read(artwork:Bool = false) -> RemoteMusicRead {
        var args = ["get","--now"]; if !artwork { args.append("--no-artwork") }
        guard let bytes = run(args), let object = try? JSONSerialization.jsonObject(with:bytes,options:[.fragmentsAllowed]) else { return .failure }
        if object is NSNull { return .other }
        guard let dictionary = object as? [String:Any] else { return .failure }
        if RemoteMusicSample.isEligible(dictionary) {
            // An incomplete sample cannot safely be used to route commands.
            guard let sample = RemoteMusicSample(dictionary) else { return .failure }
            return .sample(sample)
        }
        return .other
    }
    static func arguments(action:String, sample:RemoteMusicSample, pauseIntent:Bool) -> [String]? {
        if action == "playpause" { let id = pauseIntent ? 1 : 0; return sample.commands.contains(id) ? [pauseIntent ? "pause" : "play"] : nil }
        if action == "next track" { return sample.commands.contains(4) ? ["next-track"] : nil }
        if action == "previous track" { return sample.commands.contains(5) ? ["previous-track"] : nil }
        if action.hasPrefix("seek:"), sample.commands.contains(24), let seconds = Double(action.dropFirst(5)), seconds.isFinite {
            return ["seek",String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),max(0,min(sample.duration,seconds)))]
        }
        return nil
    }
}

// Prefer a genuinely playing local track to an idle receiver. If both are
// paused, retain the last selected source when it still has a track.
enum PlaybackSourcePolicy {
    static func preferLocal(remotePlaying:Bool, localPlaying:Bool, localHasTrack:Bool, previousRemote:Bool, previousHasTrack:Bool) -> Bool {
        !remotePlaying && localHasTrack && (localPlaying || (!previousRemote && previousHasTrack))
    }
}
