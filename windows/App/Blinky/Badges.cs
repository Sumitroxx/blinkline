// BadgeLayer: the clear sheet over the front window that carries the small numbers. Every click goes through it, it never takes the keyboard, and it is in no picture.
// Where each number stands is worked out in Core, see Badges. This only draws them.
using System.Windows; using System.Windows.Interop; using System.Windows.Media;
namespace Blinkline;

public sealed class BadgeLayer : Window {
    static BadgeLayer? one; public static BadgeLayer Shared => one ??= On.Ui(() => one ?? new()); readonly Plates plates = new(); nint h; Box area; public nint Handle => h;
    /// Can they be seen now?
    public bool Up { get; private set; }
    BadgeLayer() {
        Title = "Blinky numbers"; WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = null; Topmost = true; ShowInTaskbar = false; ShowActivated = false; ResizeMode = ResizeMode.NoResize; WindowStartupLocation = WindowStartupLocation.Manual; IsHitTestVisible = false; Focusable = false; Left = Top = 0; Width = Height = 1; Opacity = 0; Content = plates;
        SourceInitialized += (_, _) => { h = new WindowInteropHelper(this).Handle; Clear(); lock (Hands.Mine) Hands.Mine.Add(h); }; DpiChanged += (_, _) => Dispatcher.BeginInvoke(() => { if (!Up) return; Place(); plates.InvalidateVisual(); });
    }
    /// Clicks go through it, it isn't activated, and Alt+Tab doesn't show it.
    void Clear() => Native.SetLong(h, -20, Native.GetLong(h, -20) | 0x08000000 | 0x80 | 0x20);
    void Place() => Native.SetWindowPos(h, -1, (int)area.X, (int)area.Y, (int)area.W, (int)area.H, 0x10);
    /// Puts a number on each of these controls. over: the part of the screen they are in, in its own pixels. was: see Badges.Lay.
    public List<Badges.Badge> Put(IReadOnlyList<Aim.Item> l, Box over, IReadOnlyList<Badges.Badge>? was) {
        bool fresh = !Up; Up = true; area = over; if (!IsVisible) Show(); Clear(); Place(); Place();          // on a screen with another scale Windows resizes it after the first time
        var o = Badges.Lay(l, area.X, area.Y, area.Right, area.Bottom, Native.GetDpiForWindow(h) / 96.0, was); plates.Set(o, area); List<nint> mine; lock (Hands.Mine) mine = [.. Hands.Mine]; foreach (var m in mine) if (m != h && Native.IsWindowVisible(m)) Native.SetWindowPos(m, -1, 0, 0, 0, 0, 0x13);          // what Blinky says stays readable above them
        if (fresh) Kit.To(this, OpacityProperty, 1, 80); return o;
    }
    /// Gone at once, before anything is clicked. It gets tiny first and is hidden a moment later, so the old numbers can't flash up the next time.
    public void Away() { if (!Up) return; Up = false; BeginAnimation(OpacityProperty, null); Opacity = 0; plates.Set([], area); Native.SetWindowPos(h, 0, 0, 0, 1, 1, 0x14); On.After(.12, () => { if (!Up && IsVisible) Hide(); }); }

    sealed class Plates : FrameworkElement {
        static readonly Brush dark = Kit.Of(Kit.Hex(0x18181B, .94)); static readonly Pen rim = Thin(); static Pen Thin() { var p = new Pen(Kit.White(.34), .8); p.Freeze(); return p; }          // the light edge shows on dark pages, the dark plate on light ones
        IReadOnlyList<Badges.Badge> all = []; Box at; public void Set(IReadOnlyList<Badges.Badge> l, Box a) { all = l; at = a; InvalidateVisual(); }
        protected override void OnRender(DrawingContext d) {
            double k = VisualTreeHelper.GetDpi(this).DpiScaleX; foreach (var b in all) { var r = new Rect((b.X - at.X) / k, (b.Y - at.Y) / k, b.W / k, b.H / k); d.DrawRoundedRectangle(dark, rim, r, 5, 5); var t = Kit.Ink(this, b.Number.ToString(), 11, Brushes.White, FontWeights.SemiBold); d.DrawText(t, new(r.X + (r.Width - t.Width) / 2, r.Y + (r.Height - t.Height) / 2)); }
        }
    }
}
