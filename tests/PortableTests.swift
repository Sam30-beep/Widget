import Foundation
@main struct PortableTests {
 static func main() throws {
    var n=0
    func check(_ condition: @autoclosure () -> Bool,_ name:String) { if !condition(){fatalError("FAIL: \(name)")}; n+=1;print("PASS: \(name)") }
    let l=UniversalLyrics.parse("[00:10.50][00:02.00] second\n[00:05:250] middle\n[offset:-1000]\n[00:99]bad\n[00:00]first")
    check(l.map(\.time)==[0,1,4.25,9.5],"sorted LRC, repeated timestamps, offsets and invalid seconds")
    check(l.map(\.text)==["first","second","middle","second"],"LRC text")
    check(UniversalLyrics.parse("plain only").isEmpty,"reject untimed text")
    check(UniversalLyrics.parse(String(repeating:"a",count:1_000_001)).isEmpty,"size guard")
    let t=TrackInfo(title:"A & B",artist:"Artist",album:"Album",duration:200,position:0,state:.playing)
    check(UniversalLyrics.request(t)?.url?.host=="lrclib.net","HTTPS provider host")
    check(UniversalLyrics.request(t)?.url?.absoluteString.contains("%26")==true,"URL encoding")
    let fixture:[String:Any]=["trackName":"A & B","artistName":"Artist","albumName":"Album","duration":200,"instrumental":false,"syncedLyrics":"[00:01.00]First\n[00:02.00]Second"]
    func doc(_ changes:[String:Any]=[:])->LyricsDocument { UniversalLyrics.decode(try! JSONSerialization.data(withJSONObject:fixture.merging(changes){_,v in v}),track:t) }
    check(doc().source=="LRCLIB" && doc().lines.count==2,"matching response")
    check(doc().line(at:1.5)?.text=="First","synchronized line selection")
    check(doc().line(at:0.5)==nil,"before first line")
    check(doc(["duration":205]).lines.isEmpty,"duration mismatch")
    check(doc(["albumName":"Other"]).lines.isEmpty,"album mismatch")
    check(doc(["trackName":"Other"]).lines.isEmpty,"track mismatch")
    check(doc(["instrumental":true]).lines.isEmpty,"instrumental ignored")
    check(doc(["syncedLyrics":"[04:00.00]Too late"]).lines.isEmpty,"outside timeline")
    check(doc(["syncedLyrics":NSNull()]).lines.isEmpty,"missing timed lyrics")
    let base:[String:Any]=["bundleIdentifier":"com.spotify.client","title":"Track","artist":"Artist","album":"Album","duration":120,"elapsedTime":12,"playing":true,"playbackRate":1,"supportedCommands":[["id":0,"enabled":true],["id":1,"enabled":true],["id":4,"enabled":false],["id":24,"enabled":true]]]
    func sample(_ changes:[String:Any]=[:])->RemoteMusicSample? { RemoteMusicSample(base.merging(changes){_,v in v}) }
    check(sample()?.sourceName=="Spotify","Spotify detection")
    check(sample(["bundleIdentifier":"com.apple.Music"])==nil,"Apple Music native fallback")
    check(sample(["bundleIdentifier":"com.apple.controlcenter","mediaType":"MRMediaRemoteMediaTypeMusic"])?.sourceName=="AirPlay","AirPlay detection")
    check(sample(["bundleIdentifier":"com.apple.controlcenter"])==nil,"nonmusic Control Centre rejected")
    check(sample(["bundleIdentifier":"com.google.Chrome"])?.sourceName=="Chrome","browser detection")
    check(sample(["elapsedTime":999])?.position==120,"position bounds")
    check(RemoteMusicCLI.arguments(action:"playpause",sample:sample()!,pauseIntent:true)==["pause"],"explicit pause")
    check(RemoteMusicCLI.arguments(action:"playpause",sample:sample()!,pauseIntent:false)==["play"],"explicit play")
    check(RemoteMusicCLI.arguments(action:"next track",sample:sample()!,pauseIntent:false)==nil,"disabled command")
    check(RemoteMusicCLI.arguments(action:"seek:999",sample:sample()!,pauseIntent:false)==["seek","120.000"],"seek clamp")
    print("\(n) portable Swift assertions passed")
 }
}
