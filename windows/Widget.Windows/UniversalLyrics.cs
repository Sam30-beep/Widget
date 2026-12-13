using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Widget.Windows;
internal static class UniversalLyrics
{
    internal record Line(double Seconds, string Text, List<WordLyrics.Word>? Words = null, double? End = null);
    static readonly Regex Stamps = new(@"\[(\d{1,3}):(\d{2}(?:[.:]\d{1,3})?)\]", RegexOptions.CultureInvariant);
    static readonly Regex Offset = new(@"(?im)^\s*\[offset:([+-]?\d+)\]\s*$");
    internal static List<Line> Parse(string source)
    {
        if (System.Text.Encoding.UTF8.GetByteCount(source) > 1_000_000) return new();
        var offsetMatch = Offset.Match(source);
        double offset = offsetMatch.Success && double.TryParse(offsetMatch.Groups[1].Value,NumberStyles.Float,CultureInfo.InvariantCulture,out var raw) ? Math.Clamp(raw/1000,-600,600) : 0;
        var result = new List<Line>();
        foreach(var row in source.Split('\n')) {
            var matches=Stamps.Matches(row);
            if(matches.Count==0) continue;
            var last=matches[matches.Count-1]; var text=row[(last.Index+last.Length)..].Trim();
            foreach(Match stamp in matches) {
                var minutes=double.Parse(stamp.Groups[1].Value,CultureInfo.InvariantCulture);
                if(!double.TryParse(stamp.Groups[2].Value.Replace(':','.'),NumberStyles.Float,CultureInfo.InvariantCulture,out var seconds)||seconds>=60)continue;
                var start=Math.Max(0,minutes*60+seconds+offset);
                var words=matches.Count==1?WordLyrics.Enhanced(text,start,offset):null;
                var end=words is {Count: >0}?words[^1].End:null;
                result.Add(new(start,WordLyrics.Strip(text),words,end));
                if(result.Count>20_000)return new();
            }
        }
        return result.OrderBy(x=>x.Seconds).ToList();
    }
    internal static int IndexAt(List<Line> lines,double position) {
        int low=0,high=lines.Count-1,found=-1;
        while(low<=high){int mid=low+(high-low)/2;if(lines[mid].Seconds<=position){found=mid;low=mid+1;}else high=mid-1;}
        return found<0||lines[found].End is double end&&position>=end?-1:found;
    }
    internal static string? At(List<Line> lines,double position) {var index=IndexAt(lines,position);return index<0?null:lines[index].Text;}
    static bool Same(string? a,string b)=>string.Equals(a?.Trim(),b.Trim(),StringComparison.OrdinalIgnoreCase);
    internal static bool Eligible(string title,string artist,string album,double duration)=>!string.IsNullOrWhiteSpace(title)&&!string.IsNullOrWhiteSpace(artist)&&!string.IsNullOrWhiteSpace(album)&&double.IsFinite(duration)&&duration>=1&&duration<864000;
    internal static Uri? RequestUri(string title,string artist,string album,double duration) {
        if(!Eligible(title,artist,album,duration))return null;
        return new Uri("https://lrclib.net/api/get?track_name="+Uri.EscapeDataString(title)+"&artist_name="+Uri.EscapeDataString(artist)+"&album_name="+Uri.EscapeDataString(album)+"&duration="+Math.Round(duration,MidpointRounding.AwayFromZero).ToString(CultureInfo.InvariantCulture));
    }
    internal static List<Line> Decode(byte[] data,string title,string artist,string album,double duration) {
        if(data.Length>1_000_000||!Eligible(title,artist,album,duration))return new();
        try {
            using var doc=JsonDocument.Parse(data);var x=doc.RootElement;
            if(!Same(x.GetProperty("trackName").GetString(),title)||!Same(x.GetProperty("artistName").GetString(),artist)||!Same(x.GetProperty("albumName").GetString(),album)||Math.Abs(x.GetProperty("duration").GetDouble()-duration)>2)return new();
            if(x.TryGetProperty("instrumental",out var instrumental)&&instrumental.ValueKind==JsonValueKind.True)return new();
            var text=x.GetProperty("syncedLyrics").GetString();if(text==null)return new();
            var lines=Parse(text);return lines.Count>0&&lines[^1].Seconds<=duration+5?lines:new();
        } catch {return new();}
    }
    static readonly HttpClient Http = new(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false}){Timeout=TimeSpan.FromSeconds(10),MaxResponseContentBufferSize=1_000_000};
    internal static async Task<List<Line>> Fetch(string title,string artist,string album,double duration) {
        var uri=RequestUri(title,artist,album,duration);if(uri==null)return new();
        try {
            using var request=new HttpRequestMessage(HttpMethod.Get,uri);request.Headers.UserAgent.ParseAdd("Widget/4.0.0-rc.2 (+https://github.com/Sam30-beep/Widget)");
            using var response=await Http.SendAsync(request);if(!response.IsSuccessStatusCode)return new();
            var data=await response.Content.ReadAsByteArrayAsync();return Decode(data,title,artist,album,duration);
        } catch {return new();}
    }
}
