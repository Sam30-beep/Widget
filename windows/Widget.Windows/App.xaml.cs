using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using Windows.Media.Control;
using Forms = System.Windows.Forms;

namespace Widget.Windows;
public partial class App : Application
{
    static readonly string Root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Widget");
    static readonly string Config = Path.Combine(Root,"settings.json");
    static readonly string Cache = Path.Combine(Root,"track.json");
    static string Art(string key) => Path.Combine(Root,"artwork-"+key+".bin");
    static readonly string LyricDir = Path.Combine(Root,"Lyrics");
    static readonly Brush Cream = new SolidColorBrush(Color.FromRgb(238,217,190));
    static readonly Brush Muted = new SolidColorBrush(Color.FromRgb(191,165,147));
    static readonly Brush Coffee = new SolidColorBrush(Color.FromArgb(232,43,29,24));
    readonly Mutex mutex = new(false,"Local\\Widget.Windows.Preview");
    bool owns, closing, busy, commanding, updating, seeking, locked, initialized, refreshPending, suspended;
    double playbackRate = 1;
    string lastCacheState = "";
    DateTimeOffset lastCacheWrite = DateTimeOffset.MinValue;
    DateTimeOffset lastGoodSample = DateTimeOffset.MinValue;
    string health = "Waiting for media";
    string lastCommand = "None";
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    Forms.NotifyIcon? tray;
    Window clock = null!, player = null!;
    TextBlock time = null!, date = null!, title = null!, artist = null!, lyrics = null!, progress = null!, source = null!;
    Button play = null!, prev = null!, next = null!;
    Slider seek = null!;
    Image cover = null!;
    DispatcherTimer tick = null!, poll = null!;
    GlobalSystemMediaTransportControlsSessionManager? manager;
    GlobalSystemMediaTransportControlsSession? active;
    Settings settings = new();
    Track track = new();
    List<Line> lines = new();
    string loadedKey = "", artworkKey = "";
    double position;
    DateTimeOffset sampled;
    bool playing;
    record Line(double Seconds,string Text);
    public class Placement { public double X {get;set;}=40; public double Y {get;set;}=40; public double Width {get;set;}=400; public double Height {get;set;}=170; }
    public class Settings { public Placement Clock {get;set;}=new(); public Placement Player {get;set;}=new(){X=40,Y=240,Width=420,Height=280}; public bool Locked {get;set;} public bool Topmost {get;set;} public bool ClockVisible {get;set;}=true; public bool PlayerVisible {get;set;}=true; }
    public class Track { public string Title {get;set;}="No media"; public string Artist {get;set;}=""; public string Album {get;set;}=""; public string Source {get;set;}=""; public string Key {get;set;}=""; public double Position {get;set;} public double Duration {get;set;} }
    static T Read<T>(string path,T fallback) where T:class { try {return JsonSerializer.Deserialize<T>(File.ReadAllText(path)) ?? fallback;} catch {return fallback;} }
    static void Write<T>(string path,T value) { var tmp=path+".tmp"; File.WriteAllText(tmp,JsonSerializer.Serialize(value)); File.Move(tmp,path,true); }
    protected override void OnStartup(StartupEventArgs e) {
        base.OnStartup(e); try {owns=mutex.WaitOne(0);} catch(AbandonedMutexException){owns=true;}
        if(!owns){Shutdown();return;}
        Directory.CreateDirectory(LyricDir);
        settings=Read(Config,new Settings()); track=Read(Cache,new Track()); locked=settings.Locked;
        settings.Clock ??= new Placement(); settings.Player ??= new Placement(){X=40,Y=240,Width=420,Height=280};
        if(!Regex.IsMatch(track.Key??"", "^[A-F0-9]{64}$"))track=new Track(); position=MediaMath.Bound(track.Position,track.Duration); track.Duration=MediaMath.SafeDuration(track.Duration); sampled=DateTimeOffset.UtcNow;
        clock=MakeWindow("Widget Clock",settings.Clock,260,110); player=MakeWindow("Widget Music",settings.Player,350,250);
        BuildClock(); BuildPlayer(); ApplyTrack();
        try {if(track.Key.Length>0 && File.Exists(Art(track.Key))){SetCover(File.ReadAllBytes(Art(track.Key))); artworkKey=track.Key;}}catch{}
        BuildTray(); if(settings.ClockVisible)clock.Show(); if(settings.PlayerVisible)player.Show(); initialized=true; SetControls(null);
        tick=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(250)};tick.Tick+=(_,_)=>Render();tick.Start();
        poll=new DispatcherTimer{Interval=TimeSpan.FromSeconds(1)};poll.Tick+=async (_,_)=>await Refresh();poll.Start();
        SystemEvents.PowerModeChanged+=OnPowerMode;
        Render(); _=Refresh();
    }
    Window MakeWindow(string name,Placement p,double minW,double minH){
        var screen=SystemParameters.WorkArea; var w=new Window{Title=name,WindowStyle=WindowStyle.None,AllowsTransparency=true,Background=Brushes.Transparent,ShowInTaskbar=false,ResizeMode=ResizeMode.CanResizeWithGrip,MinWidth=minW,MinHeight=minH,Width=Math.Clamp(p.Width,minW,Math.Max(minW,screen.Width)),Height=Math.Clamp(p.Height,minH,Math.Max(minH,screen.Height)),Topmost=settings.Topmost,WindowStartupLocation=WindowStartupLocation.Manual};
        w.Left=Math.Clamp(p.X,screen.Left,Math.Max(screen.Left,screen.Right-w.Width));w.Top=Math.Clamp(p.Y,screen.Top,Math.Max(screen.Top,screen.Bottom-w.Height));
        w.Closing+=(_,a)=>{if(!closing){a.Cancel=true;w.Hide();Save();}};
        w.LocationChanged+=(_,_)=>{if(!closing)Save();};w.SizeChanged+=(_,_)=>{if(!closing)Save();};
        return w;
    }
    Border Surface(Window w){var b=new Border{Background=Coffee,CornerRadius=new CornerRadius(18),Padding=new Thickness(18),BorderBrush=new SolidColorBrush(Color.FromRgb(100,73,59)),BorderThickness=new Thickness(1)};w.Content=b;return b;}
    TextBlock Text(string s,double size,Brush? brush=null)=>new(){Text=s,FontFamily=new FontFamily("Segoe UI"),FontSize=size,Foreground=brush??Cream,TextTrimming=TextTrimming.CharacterEllipsis};
    TextBlock Handle(Window w,string label){var t=Text(label,11,Muted);t.Cursor=Cursors.SizeAll;t.MouseLeftButtonDown+=(_,e)=>{if(!locked && e.LeftButton==MouseButtonState.Pressed){try{w.DragMove();}catch(InvalidOperationException){} Save();}};return t;}
    void BuildClock(){var stack=new StackPanel();Surface(clock).Child=stack;stack.Children.Add(Handle(clock,"W I D G E T   /   C L O C K"));time=Text("",54);date=Text("",16,Muted);stack.Children.Add(time);stack.Children.Add(date);}
    Button Control(string label,Func<GlobalSystemMediaTransportControlsSession,Task<bool>> action){var b=new Button{Content=label,MinWidth=64,Margin=new Thickness(3),Padding=new Thickness(8,3,8,3),Foreground=Cream,Background=new SolidColorBrush(Color.FromRgb(75,51,41)),BorderThickness=new Thickness(0)};b.Click+=async (_,_)=>await Command(action);return b;}
    void BuildPlayer(){var stack=new StackPanel();Surface(player).Child=stack;stack.Children.Add(Handle(player,"W I D G E T   /   N O W   P L A Y I N G"));var info=new DockPanel{Margin=new Thickness(0,10,0,6)};cover=new Image{Width=65,Height=65,Stretch=Stretch.UniformToFill,Margin=new Thickness(0,0,12,0)};DockPanel.SetDock(cover,Dock.Left);info.Children.Add(cover);var names=new StackPanel();title=Text("",20);artist=Text("",14,Muted);source=Text("",10,Muted);names.Children.Add(title);names.Children.Add(artist);names.Children.Add(source);info.Children.Add(names);stack.Children.Add(info);
        lyrics=Text("",15);lyrics.TextWrapping=TextWrapping.Wrap;lyrics.MaxHeight=45;stack.Children.Add(lyrics);
        seek=new Slider{Minimum=0,Maximum=1,IsEnabled=false,Margin=new Thickness(0,5,0,0)};seek.AddHandler(Thumb.DragStartedEvent,new DragStartedEventHandler((_,_)=>seeking=true));seek.AddHandler(Thumb.DragCompletedEvent,new DragCompletedEventHandler(async (_,_)=>{if(seeking){var value=seek.Value;seeking=false;await Seek(value);}}));seek.PreviewMouseLeftButtonDown+=(_,_)=>seeking=true;seek.PreviewMouseLeftButtonUp+=async (_,_)=>{if(seeking){var value=seek.Value;seeking=false;await Seek(value);}};seek.LostMouseCapture+=(_,_)=>Dispatcher.BeginInvoke(new Action(()=>{if(!Mouse.LeftButton.Equals(MouseButtonState.Pressed))seeking=false;}));seek.PreviewKeyUp+=async (_,e)=>{if(e.Key is System.Windows.Input.Key.Left or System.Windows.Input.Key.Right or System.Windows.Input.Key.Up or System.Windows.Input.Key.Down or System.Windows.Input.Key.Home or System.Windows.Input.Key.End or System.Windows.Input.Key.PageUp or System.Windows.Input.Key.PageDown)await Seek(seek.Value);};stack.Children.Add(seek);progress=Text("",11,Muted);stack.Children.Add(progress);
        var buttons=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Center};prev=Control("Previous",async s=>s.GetPlaybackInfo().Controls.IsPreviousEnabled&&await s.TrySkipPreviousAsync());play=Control("Play",async s=>{var i=s.GetPlaybackInfo(); if((i.PlaybackStatus==GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)!=playing)return false;return playing?i.Controls.IsPauseEnabled&&await s.TryPauseAsync():i.Controls.IsPlayEnabled&&await s.TryPlayAsync();});next=Control("Next",async s=>s.GetPlaybackInfo().Controls.IsNextEnabled&&await s.TrySkipNextAsync());buttons.Children.Add(prev);buttons.Children.Add(play);buttons.Children.Add(next);stack.Children.Add(buttons);}
    void BuildTray(){tray=new Forms.NotifyIcon{Icon=System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!)??System.Drawing.SystemIcons.Application,Text="Widget 4.0 Alpha 2",Visible=true};var menu=new Forms.ContextMenuStrip();
        void Item(string label,Action action)=>menu.Items.Add(label,null,(_,_)=>Dispatcher.Invoke(action));
        Item("Toggle clock",()=>{if(clock.IsVisible)clock.Hide();else clock.Show();Save();});Item("Toggle music",()=>{if(player.IsVisible)player.Hide();else player.Show();Save();});Item("Lock / unlock positions",()=>{locked=!locked;clock.ResizeMode=player.ResizeMode=locked?ResizeMode.NoResize:ResizeMode.CanResizeWithGrip;Save();});Item("Always on top",()=>{settings.Topmost=!settings.Topmost;clock.Topmost=player.Topmost=settings.Topmost;Save();});Item("Import timed lyrics (.lrc)",ImportLyrics);Item("Reset positions",()=>{clock.Left=40;clock.Top=40;player.Left=40;player.Top=240;Save();});var startup=new Forms.ToolStripMenuItem("Launch at login"){Checked=StartupEnabled()};startup.Click+=(_,_)=>Dispatcher.Invoke(()=>{try{SetStartup(!StartupEnabled());}catch(Exception e){MessageBox.Show(e.Message,"Widget");}startup.Checked=StartupEnabled();});menu.Items.Add(startup);
        Item("System Health",ShowHealth);Item("Refresh media",()=>{_=Refresh();});Item("Open data folder",()=>System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Root){UseShellExecute=true}));Item("Quit Widget",()=>{Save();lastCacheWrite=DateTimeOffset.MinValue;PersistTrack();closing=true;Shutdown();});tray.ContextMenuStrip=menu;tray.DoubleClick+=(_,_)=>Dispatcher.Invoke(()=>{clock.Show();player.Show();Save();});clock.ResizeMode=player.ResizeMode=locked?ResizeMode.NoResize:ResizeMode.CanResizeWithGrip;}
    void Save(){if(!initialized||clock==null||player==null)return;try{settings.Clock=new(){X=clock.Left,Y=clock.Top,Width=clock.Width,Height=clock.Height};settings.Player=new(){X=player.Left,Y=player.Top,Width=player.Width,Height=player.Height};settings.ClockVisible=clock.IsVisible;settings.PlayerVisible=player.IsVisible;settings.Locked=locked;Write(Config,settings);}catch{}}
    static string Key(string title,string artist,string album)=>Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes((title+"\n"+artist+"\n"+album).ToUpperInvariant())));
    static bool IsPlaying(GlobalSystemMediaTransportControlsSession s)=>s.GetPlaybackInfo().PlaybackStatus==GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
    GlobalSystemMediaTransportControlsSession? Select(){
        if(manager==null)return null;
        var current=manager.GetCurrentSession();
        var sessions=manager.GetSessions();
        if(current!=null&&IsPlaying(current))return current;
        if(active!=null){var previous=sessions.FirstOrDefault(x=>SameSession(x,active));if(previous!=null&&IsPlaying(previous))return previous;}
        return sessions.FirstOrDefault(IsPlaying)??current??(active==null?null:sessions.FirstOrDefault(x=>SameSession(x,active)))??sessions.FirstOrDefault();
    }
    bool SameSession(GlobalSystemMediaTransportControlsSession? a,GlobalSystemMediaTransportControlsSession? b){
        if(a==null||b==null)return false;
        if(Equals(a,b))return true;
        // WinRT projections may wrap the same session more than once. Only fall back to
        // source identity if Windows currently exposes exactly one session for that app.
        return a.SourceAppUserModelId==b.SourceAppUserModelId&&manager?.GetSessions().Count(x=>x.SourceAppUserModelId==a.SourceAppUserModelId)==1;
    }
    void RequestRefresh(){if(closing)return;Dispatcher.BeginInvoke(new Action(()=>{if(!closing)_=Refresh();}));}
    void OnPowerMode(object? sender, PowerModeChangedEventArgs e){Dispatcher.BeginInvoke(new Action(()=>{if(closing)return;if(e.Mode==PowerModes.Suspend){suspended=true;poll.Stop();tick.Stop();position=CurrentPosition();playing=false;SetControls(null);PersistTrack();}else if(e.Mode==PowerModes.Resume){suspended=false;tick.Start();poll.Start();_=Refresh();}}));}
    double CurrentPosition()=>MediaMath.Position(position,track.Duration,playing,playbackRate,(DateTimeOffset.UtcNow-sampled).TotalSeconds);
    void NoSession(string message){position=CurrentPosition();active=null;playing=false;SetControls(null);source.Text=message;health=message;poll.Interval=TimeSpan.FromSeconds(2);PersistTrack();}
    void PersistTrack(){
        if(string.IsNullOrEmpty(track.Key))return;
        track.Position=CurrentPosition();
        string state=track.Key+"|"+track.Source+"|"+playing;
        if(state==lastCacheState&&(DateTimeOffset.UtcNow-lastCacheWrite).TotalSeconds<10)return;
        try{Write(Cache,track);lastCacheState=state;lastCacheWrite=DateTimeOffset.UtcNow;}catch{}
    }
    async Task Refresh(){
        if(closing||suspended)return;if(busy||commanding){refreshPending=true;return;}busy=true;
        try{
            if(manager==null){manager=await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();manager.CurrentSessionChanged+=(_,_)=>RequestRefresh();manager.SessionsChanged+=(_,_)=>RequestRefresh();}
            var session=Select();if(session==null){NoSession("Cached / no active session");return;}
            var props=await session.TryGetMediaPropertiesAsync();if(closing||suspended)return;
            if(!SameSession(Select(),session)){NoSession("Source changed; awaiting next sample");return;}
            if(string.IsNullOrWhiteSpace(props.Title)){NoSession("Session has no track metadata");return;}
            var info=session.GetPlaybackInfo();var timeline=session.GetTimelineProperties();var key=Key(props.Title,props.Artist,props.AlbumTitle);
            active=session;playing=info.PlaybackStatus==GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
            playbackRate=MediaMath.SafeRate(info.PlaybackRate??1);var duration=MediaMath.SafeDuration(timeline.EndTime.TotalSeconds);
            position=MediaMath.Position(timeline.Position.TotalSeconds,duration,playing,playbackRate,Math.Clamp((DateTimeOffset.UtcNow-timeline.LastUpdatedTime).TotalSeconds,0,60));sampled=DateTimeOffset.UtcNow;
            bool changed=key!=track.Key;track=new(){Title=props.Title,Artist=props.Artist,Album=props.AlbumTitle,Source=session.SourceAppUserModelId,Key=key,Position=position,Duration=duration};
            ApplyTrack();SetControls(info);lastGoodSample=DateTimeOffset.UtcNow;health="OK";poll.Interval=TimeSpan.FromSeconds(playing?1:2);
            if(changed){seeking=false;cover.Source=null;artworkKey="";try{if(File.Exists(Art(key))){SetCover(File.ReadAllBytes(Art(key)));artworkKey=key;}}catch{}}
            if(artworkKey!=key&&props.Thumbnail!=null){try{
                using var stream=await props.Thumbnail.OpenReadAsync();if(stream.Size>0&&stream.Size<=8*1024*1024){using var reader=new global::Windows.Storage.Streams.DataReader(stream.GetInputStreamAt(0));var n=await reader.LoadAsync((uint)stream.Size);
                    if(n==stream.Size&&!closing&&!suspended&&track.Key==key&&SameSession(Select(),session)){var bytes=new byte[(int)n];reader.ReadBytes(bytes);SetCover(bytes);File.WriteAllBytes(Art(key),bytes);artworkKey=key;PruneArtwork();}
                }
            }catch{}}
            PersistTrack();
        }catch(Exception e){if(!closing&&!suspended)NoSession("Media session unavailable: "+e.GetType().Name);}
        finally{busy=false;if(refreshPending&&!closing&&!suspended){refreshPending=false;RequestRefresh();}}
    }
    void PruneArtwork(){try{foreach(var file in new DirectoryInfo(Root).EnumerateFiles("artwork-*.bin").OrderByDescending(x=>x.LastWriteTimeUtc).Skip(20))file.Delete();}catch{}}
    bool StartupEnabled(){try{using var key=Registry.CurrentUser.OpenSubKey(RunKey);return string.Equals(key?.GetValue("Widget") as string, "\""+Environment.ProcessPath+"\"",StringComparison.OrdinalIgnoreCase);}catch{return false;}}
    void SetStartup(bool enabled){using var key=Registry.CurrentUser.CreateSubKey(RunKey)??throw new IOException("Startup settings unavailable");if(enabled)key.SetValue("Widget","\""+Environment.ProcessPath+"\"");else key.DeleteValue("Widget",false);}
    void ShowHealth(){MessageBox.Show($"Version: 4.0.0-alpha.2\nMedia: {health}\nSource: {track.Source}\nLast sample: {(lastGoodSample==DateTimeOffset.MinValue?"None":lastGoodSample.ToLocalTime().ToString("T"))}\nPlaying: {playing}\nLast command: {lastCommand}\nTimed lyrics: {lines.Count} lines\nLaunch at login: {StartupEnabled()}\nData: {Root}","Widget — System Health");}
    void SetCover(byte[] bytes){using var ms=new MemoryStream(bytes);var image=new BitmapImage();image.BeginInit();image.CacheOption=BitmapCacheOption.OnLoad;image.DecodePixelWidth=256;image.StreamSource=ms;image.EndInit();image.Freeze();cover.Source=image;}
    void SetControls(GlobalSystemMediaTransportControlsSessionPlaybackInfo? i){var c=i?.Controls;play.IsEnabled=playing?c?.IsPauseEnabled==true:c?.IsPlayEnabled==true;prev.IsEnabled=c?.IsPreviousEnabled==true;next.IsEnabled=c?.IsNextEnabled==true;seek.IsEnabled=c?.IsPlaybackPositionEnabled==true&&track.Duration>0;play.Content=playing?"Pause":"Play";}
    async Task Command(Func<GlobalSystemMediaTransportControlsSession,Task<bool>> action){
        if(commanding||busy||active==null||closing||suspended)return;commanding=true;var expected=active;var expectedKey=track.Key;
        try{var session=Select();if(session==null||!SameSession(session,expected)){lastCommand="Source changed; refresh and retry";return;}
            var props=await session.TryGetMediaPropertiesAsync();
            if(closing||suspended||!SameSession(Select(),session)||Key(props.Title,props.Artist,props.AlbumTitle)!=expectedKey){lastCommand="Track changed; refresh and retry";return;}
            lastCommand=await action(session)?"Accepted":"Command rejected or unavailable";
        }catch{lastCommand="Command failed";}finally{commanding=false;await Refresh();}
    }
    async Task Seek(double value){if(updating||!seek.IsEnabled)return;await Command(async s=>s.GetPlaybackInfo().Controls.IsPlaybackPositionEnabled&&await s.TryChangePlaybackPositionAsync(TimeSpan.FromSeconds(MediaMath.Bound(value,track.Duration)).Ticks));}
    void ApplyTrack(){title.Text=track.Title;artist.Text=track.Artist;source.Text=track.Source;if(track.Key!=loadedKey){loadedKey=track.Key;LoadLyrics();}}
    void LoadLyrics(){lines.Clear();if(track.Key.Length==0)return;try{foreach(var l in File.ReadLines(Path.Combine(LyricDir,track.Key+".lrc"))){var matches=Regex.Matches(l,@"\[(\d+):(\d+(?:\.\d+)?)\]");var content=Regex.Replace(l,@"\[[^\]]*\]","").Trim();foreach(Match m in matches){if(double.TryParse(m.Groups[2].Value,System.Globalization.NumberStyles.Float,System.Globalization.CultureInfo.InvariantCulture,out var sec))lines.Add(new(double.Parse(m.Groups[1].Value,System.Globalization.CultureInfo.InvariantCulture)*60+sec,content));}}lines=lines.OrderBy(l=>l.Seconds).ToList();}catch{}}
    void ImportLyrics(){if(track.Key.Length==0){MessageBox.Show("Play a song first.","Widget");return;}var dialog=new OpenFileDialog{Filter="Timed lyrics (*.lrc)|*.lrc"};if(dialog.ShowDialog()==true){try{File.Copy(dialog.FileName,Path.Combine(LyricDir,track.Key+".lrc"),true);LoadLyrics();}catch(Exception e){MessageBox.Show(e.Message,"Widget");}}}
    static string Stamp(double v){var t=TimeSpan.FromSeconds(Math.Max(0,v));return $"{(int)t.TotalMinutes}:{t.Seconds:00}";}
    void Render(){if(clock.IsVisible){var now=DateTime.Now;var t=now.ToString("h:mm:ss tt");var d=now.ToString("dddd, MMMM d");if(time.Text!=t)time.Text=t;if(date.Text!=d)date.Text=d;}if(!player.IsVisible)return;var p=CurrentPosition();progress.Text=$"{Stamp(p)} / {(track.Duration>0?Stamp(track.Duration):"—")}";updating=true;if(!seeking){seek.Maximum=Math.Max(1,track.Duration);seek.Value=Math.Clamp(p,0,seek.Maximum);}updating=false;lyrics.Text=lines.Count==0?"Timed lyrics: import an LRC from the tray":lines.LastOrDefault(x=>x.Seconds<=p)?.Text??"…";}
    protected override void OnExit(ExitEventArgs e){closing=true;SystemEvents.PowerModeChanged-=OnPowerMode;tick?.Stop();poll?.Stop();if(tray!=null){tray.Visible=false;tray.Dispose();}if(owns)mutex.ReleaseMutex();mutex.Dispose();base.OnExit(e);}
}
