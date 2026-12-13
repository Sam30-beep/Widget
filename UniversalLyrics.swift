import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Pure parsing/matching, shared with portable tests. No account credentials.
enum UniversalLyrics {
    static func parse(_ source:String) -> [LyricLine] {
        guard source.utf8.count <= 1_000_000 else { return [] }
        let stamp = try! NSRegularExpression(pattern:#"\[(\d{1,3}):(\d{2}(?:[.:]\d{1,3})?)\]"#)
        let offsetPattern = try! NSRegularExpression(pattern:#"(?im)^\s*\[offset:([+-]?\d+)\]\s*$"#)
        let ns = source as NSString
        let offset = offsetPattern.firstMatch(in:source,range:NSRange(location:0,length:ns.length)).flatMap { Double(ns.substring(with:$0.range(at:1))) }.map { max(-600,min(600,$0/1000)) } ?? 0
        var lines:[LyricLine] = []
        for row in source.components(separatedBy:.newlines) {
            let text = row as NSString
            let matches = stamp.matches(in:row,range:NSRange(location:0,length:text.length))
            guard let last = matches.last else { continue }
            let lyric = text.substring(from:NSMaxRange(last.range)).trimmingCharacters(in:.whitespaces)
            for m in matches {
                guard let min = Double(text.substring(with:m.range(at:1))), let sec = Double(text.substring(with:m.range(at:2)).replacingOccurrences(of:":",with:".")), sec < 60 else { continue }
                lines.append(LyricLine(time:max(0,min*60+sec+offset),text:lyric))
                if lines.count > 20_000 { return [] }
            }
        }
        return lines.enumerated().sorted { $0.element.time == $1.element.time ? $0.offset < $1.offset : $0.element.time < $1.element.time }.map(\.element)
    }
    static func normalize(_ value:String) -> String { value.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() }
    static func eligible(_ t:TrackInfo) -> Bool { !normalize(t.title).isEmpty && !normalize(t.artist).isEmpty && !normalize(t.album).isEmpty && t.duration.isFinite && t.duration >= 1 && t.duration < 864000 }
    static func request(_ t:TrackInfo) -> URLRequest? {
        guard eligible(t) else { return nil }
        var c = URLComponents(string:"https://lrclib.net/api/get")!
        c.queryItems = [.init(name:"track_name",value:t.title),.init(name:"artist_name",value:t.artist),.init(name:"album_name",value:t.album),.init(name:"duration",value:String(Int(t.duration.rounded())))]
        guard let url = c.url else { return nil }
        var r = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:8)
        r.setValue("Widget/4.0.0-rc.2 (https://github.com/Sam30-beep/Widget)",forHTTPHeaderField:"User-Agent")
        return r
    }
    private struct Response:Decodable { let trackName:String; let artistName:String; let albumName:String; let duration:Double; let instrumental:Bool?; let syncedLyrics:String? }
    static func decode(_ data:Data, track:TrackInfo) -> LyricsDocument {
        guard eligible(track), data.count <= 1_000_000, let x = try? JSONDecoder().decode(Response.self,from:data),
              normalize(x.trackName)==normalize(track.title), normalize(x.artistName)==normalize(track.artist), normalize(x.albumName)==normalize(track.album), x.duration.isFinite, abs(x.duration-track.duration)<=2,
              x.instrumental != true, let text=x.syncedLyrics else { return .empty }
        let lines=parse(text)
        guard !lines.isEmpty, lines.last!.time <= track.duration+5 else { return .empty }
        return LyricsDocument(lines:lines,plainText:nil,source:"LRCLIB",isSynced:true,wordTiming:.none)
    }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) { completionHandler(nil) }
    }
    static func fetch(_ track:TrackInfo) async -> LyricsDocument {
        guard let r=request(track) else { return .empty }
        let config=URLSessionConfiguration.ephemeral; config.timeoutIntervalForRequest=8; config.timeoutIntervalForResource=10; config.httpCookieStorage=nil
        let session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.finishTasksAndInvalidate() }
        do { let (data,response)=try await session.data(for:r); guard let h=response as? HTTPURLResponse, h.statusCode==200, h.url?.host=="lrclib.net" else { return .empty }; return decode(data,track:track) } catch { return .empty }
    }
}
