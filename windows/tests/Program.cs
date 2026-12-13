using Widget.Windows;

int checks = 0;
void Check(string name, double actual, double expected)
{
    if (!double.IsFinite(actual) || Math.Abs(actual - expected) > 0.00001)
        throw new Exception($"{name}: expected {expected}, got {actual}");
    Console.WriteLine($"PASS: {name}");
    checks++;
}
Check("playing", MediaMath.Position(12, 180, true, 1, 3), 15);
Check("paused", MediaMath.Position(12, 180, false, 1, 3), 12);
Check("double speed", MediaMath.Position(12, 180, true, 2, 3), 18);
Check("clamp end", MediaMath.Position(179, 180, true, 1, 3), 180);
Check("negative seek", MediaMath.Bound(-1, 180), 0);
Check("unknown duration", MediaMath.Position(12, 0, true, 1, 3), 15);
Check("future timestamp", MediaMath.Position(12, 180, true, 1, -3), 12);
Check("invalid duration", MediaMath.SafeDuration(double.NaN), 0);
Check("invalid position", MediaMath.Bound(double.PositiveInfinity, 180), 0);
Check("invalid rate", MediaMath.Position(12, 180, true, double.NaN, 3), 15);
Check("zero rate", MediaMath.Position(12, 180, true, 0, 3), 12);
Console.WriteLine($"{checks} timeline tests passed.");
var lines=UniversalLyrics.Parse("[00:10.50][00:02.00] second\n[00:05:250] middle\n[offset:-1000]\n[00:99]bad\n[00:00]first");
void Assert(bool result,string name){if(!result)throw new Exception(name);Console.WriteLine("PASS: "+name);checks++;}
Assert(lines.Select(x=>x.Seconds).SequenceEqual(new double[]{0,1,4.25,9.5}),"sorted LRC and offsets");
Assert(UniversalLyrics.At(lines,2)=="second","timed selection");
Assert(UniversalLyrics.At(lines,-1)==null,"before first line");
Assert(UniversalLyrics.Parse("plain text").Count==0,"untimed rejected");
Assert(UniversalLyrics.Parse(new string('x',1000001)).Count==0,"size limit");
Assert(UniversalLyrics.RequestUri("A & B","Artist","Album",200)?.AbsoluteUri.Contains("%26")==true,"URL encoding");
var response=System.Text.Encoding.UTF8.GetBytes("{\"trackName\":\"A & B\",\"artistName\":\"Artist\",\"albumName\":\"Album\",\"duration\":200,\"instrumental\":false,\"syncedLyrics\":\"[00:01.00]First\"}");
Assert(UniversalLyrics.Decode(response,"A & B","Artist","Album",200).Count==1,"matched response");
Assert(UniversalLyrics.Decode(response,"A & B","Artist","Album",205).Count==0,"duration mismatch");
Assert(UniversalLyrics.Decode(response,"A & B","Artist","Different",200).Count==0,"album mismatch");
Assert(UniversalLyrics.Decode(response,"Different","Artist","Album",200).Count==0,"title mismatch");
Assert(UniversalLyrics.RequestUri("Track","Artist","",200)==null,"incomplete track rejected");
Console.WriteLine($"{checks} total Windows portable tests passed.");
var wordLines=UniversalLyrics.Parse("[00:01.00]<00:01.00>One <00:02.00>two<00:03.00>\n[00:05.00]Line only");
Assert(wordLines.Count==2&&wordLines[0].Words?.Count==2,"enhanced LRC word count");
Assert(UniversalLyrics.At(wordLines,1.5)=="One two","strip word tags");
Assert(WordLyrics.Active(wordLines[0],1.5)==0,"first word active");
Assert(WordLyrics.Active(wordLines[0],2.0)==1,"second word active at boundary");
Assert(UniversalLyrics.At(wordLines,3.0)==null,"explicit line end");
Assert(wordLines[1].Words==null,"plain LRC has no fabricated timing");
Assert(UniversalLyrics.Parse("[00:01]<00:02>one <00:01>two")[0].Words==null,"nonmonotonic times fallback");
var shifted=UniversalLyrics.Parse("[offset:-500]\n[00:01]<00:01>one<00:02>");
Assert(shifted[0].Words?[0].Start==0.5,"word timing offset");
var ttml=WordLyrics.ParseTtml("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='00:01.000' end='00:04.000'><span begin='00:01.000' end='00:02.000'>One</span> <span begin='00:03.000' end='00:04.000'>two</span></p></div></body></tt>");
Assert(ttml.Count==1&&ttml[0].Words?.Count==2,"TTML timed spans");
Assert(WordLyrics.Active(ttml[0],2.5)==-1,"TTML silence gap");
Assert(WordLyrics.Active(ttml[0],3.1)==1,"TTML second word");
Assert(WordLyrics.ParseTtml("<!DOCTYPE tt [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><tt>&x;</tt>").Count==0,"DTD prohibited");
Assert(ReceiverIntegration.IsAirPlay("ShairportQt.exe",null),"receiver detected");
Assert(ReceiverIntegration.IsAirPlay("unknown-id","unknown-id"),"explicit receiver label");
Assert(!ReceiverIntegration.IsAirPlay("Spotify.exe",null),"Spotify not labeled receiver");
Console.WriteLine($"{checks} total Windows portable tests including word timing and receiver recognition passed.");
