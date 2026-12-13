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
using System.Windows.Documents;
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
    readonly List<TextBlock> styledText = new();
    readonly List<Border> surfaces = new();
    TextBlock time = null!, date = null!, title = null!, artist = null!, lyrics = null!, progress = null!, source = null!;
    Button play = null!, prev = null!, next = null!;
    Slider seek = null!;
    Image cover = null!;
    DispatcherTimer tick = null!, poll = null!;
    readonly DispatcherTimer saveDelay = new(){Interval=TimeSpan.FromMilliseconds(350)};
    GlobalSystemMediaTransportControlsSessionManager? manager;
    GlobalSystemMediaTransportControlsSession? active;
    Settings settings = new();
    Track track = new();
    List<UniversalLyrics.Line> lines = new();
    readonly Dictionary<string,DateTimeOffset> lyricAttempts = new();
    bool lyricBusy, onlineResult;
    int lyricGeneration;
    string loadedKey = "", artworkKey = "";
    string lyricRenderKey = "";
    double position;
    DateTimeOffset sampled;
    bool playing;
    public class Placement { public double X {get;set;}=40; public double Y {get;set;}=40; public double Width {get;set;}=400; public double Height {get;set;}=170; }
    public class Settings { public Placement Clock {get;set;}=new(); public Placement Player {get;set;}=new(){X=40,Y=240,Width=420,Height=280}; public string Font {get;set;}="Segoe UI"; public string Foreground {get;set;}="#EED9BE"; public string Background {get;set;}="#2B1D18"; public double Opacity {get;set;}=0.91; public double FontScale {get;set;}=1; public bool Snap {get;set;}=true; public bool OnlineLyrics {get;set;} public string AirPlaySource {get;set;}=""; public bool Locked {get;set;} public bool Topmost {get;set;} public bool ClockVisible {get;set;}=true; public bool PlayerVisible {get;set;}=true; }
    public class Track { public string Title {get;set;}="No media"; public string Artist {get;set;}=""; public string Album {get;set;}=""; public string Source {get;set;}=""; public string Key {get;set;}=""; public double Position {get;set;} public double Duration {get;set;} }
    static T Read<T>(string path,T fallback) where T:class { try {return JsonSerializer.Deserialize<T>(File.ReadAllText(path)) ?? fallback;} catch {return fallback;} }
    static void Write<T>(string path,T value) { var tmp=path+".tmp"; File.WriteAllText(tmp,JsonSerializer.Serialize(value)); File.Move(tmp,path,true); }
    protected override void OnStartup(StartupEventArgs e) {
        base.OnStartup(e); try {owns=mutex.WaitOne(0);} catch(AbandonedMutexException){owns=true;}
        if(!owns){Shutdown();return;}
        Directory.CreateDirectory(LyricDir);
        settings=Read(Config,Read(Config+".last-good",new Settings())); track=Read(Cache,new Track()); locked=settings.Locked;
        settings.Clock ??= new Placement(); settings.Player ??= new Placement(){X=40,Y=240,Width=420,Height=280};
        if(!Regex.IsMatch(track.Key??"", "^[A-F0-9]{64}$"))track=new Track(); position=MediaMath.Bound(track.Position,track.Duration); track.Duration=MediaMath.SafeDuration(track.Duration); sampled=DateTimeOffset.UtcNow;
        clock=MakeWindow("Widget Clock",settings.Clock,260,110); player=MakeWindow("Widget Music",settings.Player,350,250);
        BuildClock(); BuildPlayer(); ApplyAppearance(); ApplyTrack();
        try {if(track.Key.Length>0 && File.Exists(Art(track.Key))){SetCover(File.ReadAllBytes(Art(track.Key))); artworkKey=track.Key;}}catch{}
        saveDelay.Tick+=(_,_)=>{saveDelay.Stop();Save();}; BuildTray(); if(settings.ClockVisible)clock.Show(); if(settings.PlayerVisible)player.Show(); initialized=true; SetControls(null);
        tick=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(250)};tick.Tick+=(_,_)=>Render();tick.Start();
        poll=new DispatcherTimer{Interval=TimeSpan.FromSeconds(1)};poll.Tick+=async (_,_)=>await Refresh();poll.Start();
        SystemEvents.PowerModeChanged+=OnPowerMode;
        Render(); _=Refresh();
    }
    Window MakeWindow(string name,Placement p,double minW,double minH){
        var screen=SystemParameters.WorkArea; p.Width=Safe(p.Width,minW,minW,10000);p.Height=Safe(p.Height,minH,minH,10000);p.X=Safe(p.X,40,-100000,100000);p.Y=Safe(p.Y,40,-100000,100000); var w=new Window{Title=name,WindowStyle=WindowStyle.None,AllowsTransparency=true,Background=Brushes.Transparent,ShowInTaskbar=false,ResizeMode=ResizeMode.CanResizeWithGrip,MinWidth=minW,MinHeight=minH,Width=Math.Clamp(p.Width,minW,Math.Max(minW,screen.Width)),Height=Math.Clamp(p.Height,minH,Math.Max(minH,screen.Height)),Topmost=settings.Topmost,WindowStartupLocation=WindowStartupLocation.Manual};
        w.Left=Math.Clamp(p.X,screen.Left,Math.Max(screen.Left,screen.Right-w.Width));w.Top=Math.Clamp(p.Y,screen.Top,Math.Max(screen.Top,screen.Bottom-w.Height));
        w.Closing+=(_,a)=>{if(!closing){a.Cancel=true;w.Hide();Save();}};
        w.LocationChanged+=(_,_)=>ScheduleSave();w.SizeChanged+=(_,_)=>ScheduleSave();
        return w;
    }
    Border Surface(Window w){var b=new Border{Background=Coffee,CornerRadius=new CornerRadius(18),Padding=new Thickness(18),BorderBrush=new SolidColorBrush(Color.FromRgb(100,73,59)),BorderThickness=new Thickness(1)};w.Content=b;surfaces.Add(b);return b;}
    TextBlock Text(string s,double size,Brush? brush=null){var t=new TextBlock{Text=s,FontFamily=new FontFamily("Segoe UI"),FontSize=size,Foreground=brush??Cream,TextTrimming=TextTrimming.CharacterEllipsis,Tag=size};styledText.Add(t);return t;}
    TextBlock Handle(Window w,string label){var t=Text(label,11,Muted);t.Cursor=Cursors.SizeAll;t.MouseLeftButtonDown+=(_,e)=>{if(!locked && e.LeftButton==MouseButtonState.Pressed){try{w.DragMove();if(settings.Snap)SnapWindow(w);}catch(InvalidOperationException){} Save();}};return t;}
    void BuildClock(){var stack=new StackPanel();Surface(clock).Child=stack;stack.Children.Add(Handle(clock,"W I D G E T   /   C L O C K"));time=Text("",54);date=Text("",16,Muted);stack.Children.Add(time);stack.Children.Add(date);}
    Button Control(string label,Func<GlobalSystemMediaTransportControlsSession,Task<bool>> action){var b=new Button{Content=label,MinWidth=64,Margin=new Thickness(3),Padding=new Thickness(8,3,8,3),Foreground=Cream,Background=new SolidColorBrush(Color.FromRgb(75,51,41)),BorderThickness=new Thickness(0)};b.Click+=async (_,_)=>await Command(action);return b;}
    void BuildPlayer(){var stack=new StackPanel();Surface(player).Child=stack;stack.Children.Add(Handle(player,"W I D G E T   /   N O W   P L A Y I N G"));var info=new DockPanel{Margin=new Thickness(0,10,0,6)};cover=new Image{Width=65,Height=65,Stretch=Stretch.UniformToFill,Margin=new Thickness(0,0,12,0)};DockPanel.SetDock(cover,Dock.Left);info.Children.Add(cover);var names=new StackPanel();title=Text("",20);artist=Text("",14,Muted);source=Text("",10,Muted);names.Children.Add(title);names.Children.Add(artist);names.Children.Add(source);info.Children.Add(names);stack.Children.Add(info);
        lyrics=Text("",15);lyrics.TextWrapping=TextWrapping.Wrap;lyrics.MaxHeight=45;stack.Children.Add(lyrics);
        seek=new Slider{Minimum=0,Maximum=1,IsEnabled=false,Margin=new Thickness(0,5,0,0)};seek.AddHandler(Thumb.DragStartedEvent,new DragStartedEventHandler((_,_)=>seeking=true));seek.AddHandler(Thumb.DragCompletedEvent,new DragCompletedEventHandler(async (_,_)=>{if(seeking){var value=seek.Value;seeking=false;await Seek(value);}}));seek.PreviewMouseLeftButtonDown+=(_,_)=>seeking=true;seek.PreviewMouseLeftButtonUp+=async (_,_)=>{if(seeking){var value=seek.Value;seeking=false;await Seek(value);}};seek.LostMouseCapture+=(_,_)=>Dispatcher.BeginInvoke(new Action(()=>{if(!Mouse.LeftButton.Equals(MouseButtonState.Pressed))seeking=false;}));seek.PreviewKeyUp+=async (_,e)=>{if(e.Key is System.Windows.Input.Key.Left or System.Windows.Input.Key.Right or System.Windows.Input.Key.Up or System.Windows.Input.Key.Down or System.Windows.Input.Key.Home or System.Windows.Input.Key.End or System.Windows.Input.Key.PageUp or System.Windows.Input.Key.PageDown)await Seek(seek.Value);};stack.Children.Add(seek);progress=Text("",11,Muted);stack.Children.Add(progress);
        var buttons=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Center};prev=Control("Previous",async s=>s.GetPlaybackInfo().Controls.IsPreviousEnabled&&await s.TrySkipPreviousAsync());play=Control("Play",async s=>{var i=s.GetPlaybackInfo(); if((i.PlaybackStatus==GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)!=playing)return false;return playing?i.Controls.IsPauseEnabled&&await s.TryPauseAsync():i.Controls.IsPlayEnabled&&await s.TryPlayAsync();});next=Control("Next",async s=>s.GetPlaybackInfo().Controls.IsNextEnabled&&await s.TrySkipNextAsync());buttons.Children.Add(prev);buttons.Children.Add(play);buttons.Children.Add(next);stack.Children.Add(buttons);}
    void BuildTray(){tray=new Forms.NotifyIcon{Icon=System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!)??System.Drawing.SystemIcons.Application,Text="Widget 4.0 RC 2",Visible=true};var menu=new Forms.ContextMenuStrip();
        void Item(string label,Action action)=>menu.Items.Add(label,null,(_,_)=>Dispatcher.Invoke(action));
        Item("Toggle clock",()=>{if(clock.IsVisible)clock.Hide();else clock.Show();Save();});Item("Toggle music",()=>{if(player.IsVisible)player.Hide();else player.Show();Save();});Item("Lock / unlock positions",()=>{locked=!locked;clock.ResizeMode=player.ResizeMode=locked?ResizeMode.NoResize:ResizeMode.CanResizeWithGrip;Save();});Item("Always on top",()=>{settings.Topmost=!settings.Topmost;clock.Topmost=player.Topmost=settings.Topmost;Save();});Item("Import timed lyrics (LRC / TTML)",ImportLyrics);Item("AirPlay receiver setup…",AirPlaySetup);Item("Label current session as AirPlay…",LabelAirPlay);Item("Clear custom AirPlay label",()=>{settings.AirPlaySource="";ApplyTrack();Save();}); var online = new Forms.ToolStripMenuItem("Online lyrics (LRCLIB)"){Checked=settings.OnlineLyrics}; online.Click+=(_,_)=>Dispatcher.Invoke(()=>{if(!settings.OnlineLyrics&&MessageBox.Show("Send song title, artist, album and duration to LRCLIB when local lyrics are missing? Results stay in memory.","Enable online lyrics?",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;settings.OnlineLyrics=!settings.OnlineLyrics;online.Checked=settings.OnlineLyrics;lyricGeneration++;lyricAttempts.Clear();LoadLyrics();Save();});menu.Items.Add(online);Item("Appearance…",EditAppearance);Item("Reset positions",()=>{if(locked)return;clock.Left=40;clock.Top=40;player.Left=40;player.Top=240;Save();});var startup=new Forms.ToolStripMenuItem("Launch at login"){Checked=StartupEnabled()};startup.Click+=(_,_)=>Dispatcher.Invoke(()=>{try{SetStartup(!StartupEnabled());}catch(Exception e){MessageBox.Show(e.Message,"Widget");}startup.Checked=StartupEnabled();});menu.Items.Add(startup);
        Item("System Health",ShowHealth);Item("Refresh media",()=>{_=Refresh();});Item("Open data folder",()=>System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Root){UseShellExecute=true}));Item("Quit Widget",()=>{Save();lastCacheWrite=DateTimeOffset.MinValue;PersistTrack();closing=true;Shutdown();});tray.ContextMenuStrip=menu;tray.DoubleClick+=(_,_)=>Dispatcher.Invoke(()=>{clock.Show();player.Show();Save();});clock.ResizeMode=player.ResizeMode=locked?ResizeMode.NoResize:ResizeMode.CanResizeWithGrip;}
    static double Safe(double value,double fallback,double min,double max)=>double.IsFinite(value)?Math.Clamp(value,min,max):fallback;
    static Color ParseColor(string? value,Color fallback){try{if(value==null||!Regex.IsMatch(value,"^#[0-9a-fA-F]{6}$"))return fallback;return (Color)ColorConverter.ConvertFromString(value);}catch{return fallback;}}
    void ApplyAppearance(){
        lyricRenderKey="";
        var fg=ParseColor(settings.Foreground,Color.FromRgb(238,217,190));var bg=ParseColor(settings.Background,Color.FromRgb(43,29,24));bg.A=(byte)(255*Safe(settings.Opacity,.91,.1,1));
        foreach(var b in surfaces)b.Background=new SolidColorBrush(bg);
        foreach(var t in styledText){try{t.FontFamily=new FontFamily(string.IsNullOrWhiteSpace(settings.Font)?"Segoe UI":settings.Font);}catch{t.FontFamily=new FontFamily("Segoe UI");}t.Foreground=new SolidColorBrush(fg);if(t.Tag is double size)t.FontSize=size*Safe(settings.FontScale,1,.7,1.5);}
    }
    void SnapWindow(Window w){var a=SystemParameters.WorkArea;double snap(double value,params double[] targets){var target=targets.OrderBy(t=>Math.Abs(t-value)).First();return Math.Abs(target-value)<=12?target:value;}
        var other=w==clock?player:clock;w.Left=snap(w.Left,a.Left,a.Right-w.Width,a.Left+(a.Width-w.Width)/2,other.Left,other.Left+other.Width,other.Left-w.Width);w.Top=snap(w.Top,a.Top,a.Bottom-w.Height,a.Top+(a.Height-w.Height)/2,other.Top,other.Top+other.Height,other.Top-w.Height);}
    void EditAppearance(){
        var dialog=new Window{Title="Widget — Appearance",Width=410,Height=440,WindowStartupLocation=WindowStartupLocation.CenterScreen,ResizeMode=ResizeMode.NoResize,ShowInTaskbar=true,Topmost=true};
        var panel=new StackPanel{Margin=new Thickness(20)};dialog.Content=panel;
        TextBox field(string label,string value){panel.Children.Add(new TextBlock{Text=label,Margin=new Thickness(0,8,0,2)});var input=new TextBox{Text=value};panel.Children.Add(input);return input;}
        var font=field("Font family",settings.Font??"Segoe UI");var fg=field("Text colour (#RRGGBB)",settings.Foreground??"#EED9BE");var bg=field("Background colour (#RRGGBB)",settings.Background??"#2B1D18");
        panel.Children.Add(new TextBlock{Text="Background opacity",Margin=new Thickness(0,8,0,0)});var opacity=new Slider{Minimum=.1,Maximum=1,Value=Safe(settings.Opacity,.91,.1,1)};panel.Children.Add(opacity);
        panel.Children.Add(new TextBlock{Text="Text scale",Margin=new Thickness(0,8,0,0)});var scale=new Slider{Minimum=.7,Maximum=1.5,Value=Safe(settings.FontScale,1,.7,1.5)};panel.Children.Add(scale);
        var snap=new CheckBox{Content="Snap to edges and other widgets",IsChecked=settings.Snap,Margin=new Thickness(0,12,0,8)};panel.Children.Add(snap);
        var save=new Button{Content="Apply and save",Padding=new Thickness(8),Margin=new Thickness(0,8,0,0)};panel.Children.Add(save);save.Click+=(_,_)=>{if(!Regex.IsMatch(fg.Text,"^#[0-9a-fA-F]{6}$")||!Regex.IsMatch(bg.Text,"^#[0-9a-fA-F]{6}$")||string.IsNullOrWhiteSpace(font.Text)||font.Text.Length>100){MessageBox.Show("Enter a font name and two six-digit hex colours.","Widget");return;}settings.Font=font.Text.Trim();settings.Foreground=fg.Text;settings.Background=bg.Text;settings.Opacity=opacity.Value;settings.FontScale=scale.Value;settings.Snap=snap.IsChecked==true;ApplyAppearance();Save();dialog.Close();};dialog.ShowDialog();
    }
    void ScheduleSave(){if(!initialized||closing)return;saveDelay.Stop();saveDelay.Start();}
    void Save(){if(!initialized||clock==null||player==null)return;try{settings.Clock=new(){X=clock.Left,Y=clock.Top,Width=clock.Width,Height=clock.Height};settings.Player=new(){X=player.Left,Y=player.Top,Width=player.Width,Height=player.Height};settings.ClockVisible=clock.IsVisible;settings.PlayerVisible=player.IsVisible;settings.Locked=locked;Write(Config,settings);Write(Config+".last-good",settings);}catch{}}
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
            ApplyTrack();_ = RefreshLyrics();SetControls(info);lastGoodSample=DateTimeOffset.UtcNow;health="OK";poll.Interval=TimeSpan.FromSeconds(playing?1:2);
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
    void ShowHealth(){MessageBox.Show($"Version: 4.0.0-rc.2\nMedia: {health}\nSource: {track.Source}\nLast sample: {(lastGoodSample==DateTimeOffset.MinValue?"None":lastGoodSample.ToLocalTime().ToString("T"))}\nPlaying: {playing}\nLast command: {lastCommand}\nTimed lyrics: {lines.Count} lines, {lines.Count(x=>x.Words is {Count: >0})} word-timed ({(onlineResult?"LRCLIB":"local")})\nLaunch at login: {StartupEnabled()}\nData: {Root}","Widget — System Health");}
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
    bool IsAirPlaySource(string id)=>ReceiverIntegration.IsAirPlay(id,settings.AirPlaySource);
    void AirPlaySetup(){
        if(MessageBox.Show("Install and open ShairportQt separately, enable its system media controls, use a receiver password and connect your iPhone on a trusted network. Open the official downloads page?", "Widget — AirPlay receiver",MessageBoxButton.YesNo)==MessageBoxResult.Yes){try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(ReceiverIntegration.Downloads){UseShellExecute=true});}catch(Exception e){MessageBox.Show(e.Message,"Widget");}}
    }
    void LabelAirPlay(){if(active==null||string.IsNullOrWhiteSpace(track.Source)){MessageBox.Show("Connect the receiver and play a track first.","Widget");return;}if(MessageBox.Show("Label this media session as an AirPlay receiver?\n"+track.Source,"Widget",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;settings.AirPlaySource=track.Source;ApplyTrack();Save();}
    void ApplyTrack(){title.Text=track.Title;artist.Text=track.Artist;source.Text=IsAirPlaySource(track.Source)?"AirPlay • "+track.Source:track.Source;if(track.Key!=loadedKey){loadedKey=track.Key;LoadLyrics();}}
    void LoadLyrics(){lines.Clear();lyricRenderKey="";onlineResult=false;if(track.Key.Length==0)return;try{foreach(var ext in new[]{".ttml",".lrc"}){var path=Path.Combine(LyricDir,track.Key+ext);if(File.Exists(path)&&new FileInfo(path).Length<=1_000_000){lines=ext==".ttml"?WordLyrics.ParseTtml(File.ReadAllText(path)):UniversalLyrics.Parse(File.ReadAllText(path));if(lines.Count>0)break;}}}catch{}}
    async Task RefreshLyrics(){
        if(lyricBusy||closing||suspended||!settings.OnlineLyrics||lines.Count>0||!UniversalLyrics.Eligible(track.Title,track.Artist,track.Album,track.Duration))return;
        var key=track.Key;var generation=lyricGeneration;var snapshot=track;
        if(lyricAttempts.TryGetValue(key,out var last)&&(DateTimeOffset.UtcNow-last).TotalSeconds<120)return;
        foreach(var old in lyricAttempts.Where(x=>(DateTimeOffset.UtcNow-x.Value).TotalSeconds>=120).Select(x=>x.Key).ToArray())lyricAttempts.Remove(old);
        if(lyricAttempts.Count>=100)return;
        lyricAttempts[key]=DateTimeOffset.UtcNow;lyricBusy=true;
        try{var result=await UniversalLyrics.Fetch(snapshot.Title,snapshot.Artist,snapshot.Album,snapshot.Duration);
            if(!closing&&!suspended&&settings.OnlineLyrics&&generation==lyricGeneration&&key==track.Key&&Math.Abs(snapshot.Duration-track.Duration)<=2&&lines.Count==0&&result.Count>0){lines=result;lyricRenderKey="";onlineResult=true;}}
        finally{lyricBusy=false;}
    }
    void ImportLyrics(){
        if(track.Key.Length==0){MessageBox.Show("Play a song first.","Widget");return;}
        var key=track.Key;var dialog=new OpenFileDialog{Filter="Timed lyrics (*.lrc;*.ttml)|*.lrc;*.ttml"};
        if(dialog.ShowDialog()!=true)return;
        try{
            if(key!=track.Key)throw new IOException("Track changed; retry import.");
            var ext=Path.GetExtension(dialog.FileName).ToLowerInvariant();
            if(ext is not (".lrc" or ".ttml")||new FileInfo(dialog.FileName).Length>1_000_000)throw new IOException("Unsupported lyrics file or file too large.");
            var content=File.ReadAllText(dialog.FileName);var parsed=ext==".ttml"?WordLyrics.ParseTtml(content):UniversalLyrics.Parse(content);
            if(parsed.Count==0)throw new IOException("No valid timed lyrics found.");
            var path=Path.Combine(LyricDir,key+ext);var other=Path.Combine(LyricDir,key+(ext==".ttml"?".lrc":".ttml"));
            File.WriteAllText(path+".tmp",content);File.Move(path+".tmp",path,true);if(File.Exists(other))File.Delete(other);
            lyricGeneration++;LoadLyrics();
        }catch(Exception e){MessageBox.Show(e.Message,"Widget");}
    }
    void RenderLyrics(double position){
        int index=UniversalLyrics.IndexAt(lines,position);var line=index<0?null:lines[index];
        int word=line==null?-1:WordLyrics.Active(line,position,index+1<lines.Count?lines[index+1].Seconds:null);
        string plain=line?.Text??(lines.Count==0?(settings.OnlineLyrics?"No matching timed lyrics yet":"Import LRC / TTML or enable online lyrics"):"…");
        string key=index+"|"+word+"|"+plain;
        if(lyricRenderKey==key)return;lyricRenderKey=key;
        lyrics.Inlines.Clear();
        if(line?.Words is not {Count: >0}){lyrics.Inlines.Add(new Run(plain));return;}
        for(int i=0;i<line.Words.Count;i++){
            var run=new Run(line.Words[i].Text);if(i==word){run.FontWeight=FontWeights.Bold;run.TextDecorations=TextDecorations.Underline;}lyrics.Inlines.Add(run);
        }
    }
    static string Stamp(double v){var t=TimeSpan.FromSeconds(Math.Max(0,v));return $"{(int)t.TotalMinutes}:{t.Seconds:00}";}
    void Render(){if(clock.IsVisible){var now=DateTime.Now;var t=now.ToString("h:mm:ss tt");var d=now.ToString("dddd, MMMM d");if(time.Text!=t)time.Text=t;if(date.Text!=d)date.Text=d;}if(!player.IsVisible)return;var p=CurrentPosition();progress.Text=$"{Stamp(p)} / {(track.Duration>0?Stamp(track.Duration):"—")}";updating=true;if(!seeking){seek.Maximum=Math.Max(1,track.Duration);seek.Value=Math.Clamp(p,0,seek.Maximum);}updating=false;RenderLyrics(p);}
    protected override void OnExit(ExitEventArgs e){closing=true;SystemEvents.PowerModeChanged-=OnPowerMode;tick?.Stop();poll?.Stop();saveDelay.Stop();if(tray!=null){tray.Visible=false;tray.Dispose();}if(owns)mutex.ReleaseMutex();mutex.Dispose();base.OnExit(e);}
}
