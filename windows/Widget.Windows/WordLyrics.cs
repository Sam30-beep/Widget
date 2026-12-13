using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace Widget.Windows;
internal static class WordLyrics
{
    internal record Word(double Start, double? End, string Text);
    static readonly Regex Marks = new(@"<(\d{1,3}):(\d{2}(?:[.:]\d{1,3})?)>", RegexOptions.CultureInvariant);
    internal static double? Clock(string? value) {
        if (value == null) return null;
        var parts=value.Split(':');
        if(parts.Length is not (2 or 3))return null;
        if(!double.TryParse(parts[^1],NumberStyles.AllowDecimalPoint,CultureInfo.InvariantCulture,out var s)||s<0||s>=60)return null;
        if(!int.TryParse(parts[^2],NumberStyles.None,CultureInfo.InvariantCulture,out var m)||m<0||m>999||(parts.Length==3&&m>=60))return null;
        int h=0;if(parts.Length==3&&(!int.TryParse(parts[0],NumberStyles.None,CultureInfo.InvariantCulture,out h)||h<0||h>239))return null;
        return h*3600+m*60+s;
    }
    internal static string Strip(string text)=>Marks.Replace(text,"");
    internal static List<Word>? Enhanced(string text,double lineStart,double offset) {
        var tags=Marks.Matches(text);if(tags.Count==0||tags.Count>2048||!string.IsNullOrWhiteSpace(text[..tags[0].Index]))return null;
        var times=new List<double>();
        foreach(Match tag in tags){var t=Clock(tag.Groups[1].Value+":"+tag.Groups[2].Value.Replace(':','.'));if(t==null)return null;var adjusted=Math.Max(0,t.Value+offset);if(adjusted<lineStart||times.Count>0&&adjusted<=times[^1])return null;times.Add(adjusted);}
        var words=new List<Word>();
        for(int i=0;i<tags.Count;i++){
            int start=tags[i].Index+tags[i].Length;int end=i+1<tags.Count?tags[i+1].Index:text.Length;
            string part=text[start..end];if(string.IsNullOrWhiteSpace(part))continue;
            words.Add(new(times[i],i+1<times.Count?times[i+1]:null,part));
        }
        return words.Count==0?null:words;
    }
    // Supports absolute clock-time p/span TTML only; no relative, frame, or tick timing.
    internal static List<UniversalLyrics.Line> ParseTtml(string input) {
        if(Encoding.UTF8.GetByteCount(input)>1_000_000)return new();
        try {
            using var reader=XmlReader.Create(new StringReader(input),new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,MaxCharactersInDocument=1_000_000});
            var doc=XDocument.Load(reader,LoadOptions.PreserveWhitespace);var result=new List<UniversalLyrics.Line>();
            if(doc.Root?.Name.LocalName!="tt")return new();
            foreach(var p in doc.Descendants().Where(x=>x.Name.LocalName=="p")) {
                var start=Clock((string?)p.Attribute("begin"));var end=Clock((string?)p.Attribute("end"));
                if(start==null||end==null||end<=start)continue;
                if(p.Ancestors().Any(x=>x.Attribute("begin")!=null||x.Attribute("end")!=null||x.Attribute("dur")!=null||((string?)x.Attribute("timeContainer"))=="seq"))continue;
                var words=new List<Word>();bool valid=true;var text=new StringBuilder();
                foreach(var node in p.Nodes()) {
                    if(node is XText literal){text.Append(literal.Value);if(!string.IsNullOrWhiteSpace(literal.Value))valid=false;else if(words.Count>0){var last=words[^1];words[^1]=last with{Text=last.Text+literal.Value};}continue;}
                    if(node is not XElement span||span.Name.LocalName!="span"||span.HasElements){valid=false;continue;}
                    var a=Clock((string?)span.Attribute("begin"));var b=Clock((string?)span.Attribute("end"));text.Append(span.Value);
                    if(a==null||b==null||a<start||b>end||b<=a||words.Count>0&&a<words[^1].End){valid=false;continue;}
                    words.Add(new(a.Value,b.Value,span.Value));
                }
                if(!valid||words.Count==0){var plain=p.Value.Trim();if(plain.Length>0)result.Add(new(start.Value,plain,null,end));}
                else result.Add(new(start.Value,text.ToString().Trim(),words,end));
                if(result.Count>20000)return new();
            }
            return result.OrderBy(x=>x.Seconds).ToList();
        }catch(XmlException){return new();}catch(InvalidOperationException){return new();}
    }
    internal static int Active(UniversalLyrics.Line line,double position,double? nextLine=null){
        if(line.Words==null||!double.IsFinite(position))return -1;
        for(int i=line.Words.Count-1;i>=0;i--){var word=line.Words[i];if(position<word.Start)continue;double end=word.End??line.End??nextLine??double.PositiveInfinity;return position<end?i:-1;}return -1;
    }
}
