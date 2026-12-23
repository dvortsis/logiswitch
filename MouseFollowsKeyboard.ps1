<#
.SYNOPSIS
  Press Easy-Switch 1, 2 or 3 on a Logitech keyboard and the mouse goes to the same slot.

.DESCRIPTION
  Uses only what ships with Windows (Windows PowerShell 5.1).
  Run it on every computer you switch AWAY from. The same file works on all of them.
  The keyboard and mouse must use the same slot number for each computer.

  Connections: Bluetooth, or a Logitech Unifying or Bolt USB receiver, in any mix.
  Mice: any Logitech mouse or trackball with Easy-Switch.
  Keyboards: any that tell the computer about their Easy-Switch keys. -Check shows which kind yours is:
    "full control"  The script switches the mouse, then the keyboard (K860, K780, K850, Craft, MX Keys).
    "reports"       The keyboard switches by itself and the script sends the mouse after it
                    (MX Keys Mini, MX Keys S, MX Mechanical, POP Keys).
    "not usable"    The keyboard keeps its Easy-Switch keys to itself (K380).

  Nothing is stored on the keyboard. Its keys go back to normal when the script stops cleanly
  or the keyboard reconnects.

.EXAMPLE
  .\MouseFollowsKeyboard.ps1 -Check       Show the devices found. Changes nothing.
  .\MouseFollowsKeyboard.ps1 -DryRun      Log key presses without switching. Ctrl+C to stop.
                                          (A "reports" keyboard still switches by itself.)
  .\MouseFollowsKeyboard.ps1              Run in this window. Ctrl+C to stop.
  .\MouseFollowsKeyboard.ps1 -Install     Start now and at every sign-in, in the background.
  .\MouseFollowsKeyboard.ps1 -Stop        Stop the background copy (do this before re-pairing).
  .\MouseFollowsKeyboard.ps1 -Uninstall   Stop it and remove it from sign-in.
#>
[CmdletBinding(DefaultParameterSetName = 'Run')]
param(
    [Parameter(ParameterSetName = 'Check')]     [switch]$Check,
    [Parameter(ParameterSetName = 'Run')]       [switch]$DryRun,
    [Parameter(ParameterSetName = 'Install')]   [switch]$Install,
    [Parameter(ParameterSetName = 'Stop')]      [switch]$Stop,
    [Parameter(ParameterSetName = 'Uninstall')] [switch]$Uninstall,
    # Use only devices whose name contains this text, as shown by -Check. Default: all of them.
    [ValidatePattern('^[^"]*$')] [string]$Keyboard = '',
    [ValidatePattern('^[^"]*$')] [string]$Mouse = '',
    # For testing: treat every keyboard as one that only reports its keys
    [switch]$ReportOnly
)

$ErrorActionPreference = 'Stop'
$installDir = Join-Path $env:USERPROFILE 'MouseFollowsKeyboard'
$shortcut = Join-Path ([Environment]::GetFolderPath('Startup')) 'MouseFollowsKeyboard.lnk'
$stopEvent = 'Local\MouseFollowsKeyboard.Stop'

function Stop-Follower {
    $handle = $null
    if (-not [Threading.EventWaitHandle]::TryOpenExisting($stopEvent, [ref]$handle)) { return $false }
    [void]$handle.Set()
    $handle.Dispose()
    # The event disappears once the running copy has released the keys and exited
    for ($i = 0; $i -lt 50; $i++) {
        Start-Sleep -Milliseconds 200
        $handle = $null
        if (-not [Threading.EventWaitHandle]::TryOpenExisting($stopEvent, [ref]$handle)) { return $true }
        $handle.Dispose()
    }
    throw 'The running copy did not stop within 10 seconds.'
}

if ($Stop) {
    if (Stop-Follower) { 'Stopped. The Easy-Switch keys work normally again.' } else { 'It was not running.' }
    return
}

if ($Uninstall) {
    [void](Stop-Follower)
    if (Test-Path -LiteralPath $shortcut) { Remove-Item -LiteralPath $shortcut }
    "Stopped and removed from sign-in. You can delete $installDir if you no longer want it."
    return
}

if ($Install) {
    [void](Stop-Follower)
    [void](New-Item -ItemType Directory -Force -Path $installDir)
    $target = Join-Path $installDir 'MouseFollowsKeyboard.ps1'
    if ($PSCommandPath -ne $target) { Copy-Item -LiteralPath $PSCommandPath -Destination $target -Force }
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
    $link.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $link.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $target
    if ($Keyboard) { $link.Arguments += ' -Keyboard "{0}"' -f $Keyboard }
    if ($Mouse) { $link.Arguments += ' -Mouse "{0}"' -f $Mouse }
    if ($ReportOnly) { $link.Arguments += ' -ReportOnly' }
    $link.WorkingDirectory = $installDir
    $link.WindowStyle = 7
    $link.Save()
    Start-Process -FilePath $shortcut
    "Running now and at every sign-in. Log: $(Join-Path $installDir 'MouseFollowsKeyboard.log')"
    return
}

# C# 5 only: this has to compile in Windows PowerShell 5.1
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

public static class EasySwitchFollower
{
    // ---- Windows HID access ----
    [StructLayout(LayoutKind.Sequential)]
    struct InterfaceData { public int Size; public Guid Class; public int Flags; public IntPtr Reserved; }
    [StructLayout(LayoutKind.Sequential)]
    struct Caps
    {
        public ushort Usage, UsagePage, InLen, OutLen, FeatureLen;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 27)] public ushort[] Rest;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct LastInput { public uint Size; public uint Tick; }

    [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out Guid g);
    [DllImport("hid.dll")] [return: MarshalAs(UnmanagedType.U1)] static extern bool HidD_GetPreparsedData(SafeFileHandle h, out IntPtr p);
    [DllImport("hid.dll")] [return: MarshalAs(UnmanagedType.U1)] static extern bool HidD_FreePreparsedData(IntPtr p);
    [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr p, out Caps c);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern IntPtr SetupDiGetClassDevs(ref Guid g, IntPtr e, IntPtr w, int flags);
    [DllImport("setupapi.dll")] static extern bool SetupDiEnumDeviceInterfaces(IntPtr s, IntPtr d, ref Guid g, int i, ref InterfaceData o);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr s, ref InterfaceData i, IntPtr d, int n, out int needed, IntPtr x);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr s);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sa, uint mode, uint flags, IntPtr t);
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LastInput i);

    static List<string> RawPaths()
    {
        var found = new List<string>();
        Guid g; HidD_GetHidGuid(out g);
        IntPtr set = SetupDiGetClassDevs(ref g, IntPtr.Zero, IntPtr.Zero, 0x12);
        try
        {
            for (int i = 0; ; i++)
            {
                var d = new InterfaceData(); d.Size = Marshal.SizeOf(typeof(InterfaceData));
                if (!SetupDiEnumDeviceInterfaces(set, IntPtr.Zero, ref g, i, ref d)) break;
                int n; SetupDiGetDeviceInterfaceDetail(set, ref d, IntPtr.Zero, 0, out n, IntPtr.Zero);
                IntPtr buf = Marshal.AllocHGlobal(n);
                try
                {
                    Marshal.WriteInt32(buf, IntPtr.Size == 8 ? 8 : 6);
                    if (SetupDiGetDeviceInterfaceDetail(set, ref d, buf, n, out n, IntPtr.Zero))
                        found.Add(Marshal.PtrToStringUni(new IntPtr(buf.ToInt64() + 4)));
                }
                finally { Marshal.FreeHGlobal(buf); }
            }
        }
        finally { SetupDiDestroyDeviceInfoList(set); }
        return found;
    }

    static bool IsPresent(string path)
    {
        using (var h = CreateFile(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) return !h.IsInvalid;
    }

    // Is this the interface that carries Logitech's 20-byte HID++ messages? Null = could not tell.
    static bool? IsHidPlusPlus(string path)
    {
        using (var h = CreateFile(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
        {
            IntPtr pp;
            if (h.IsInvalid || !HidD_GetPreparsedData(h, out pp)) return null;
            Caps c; HidP_GetCaps(pp, out c); HidD_FreePreparsedData(pp);
            return (c.UsagePage == 0xFF43 || c.UsagePage == 0xFF00) && c.InLen == 20 && c.OutLen == 20;
        }
    }

    static Stream OpenStream(string path)
    {
        var h = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero);
        if (h.IsInvalid) { h.Dispose(); return null; }
        return new FileStream(h, FileAccess.ReadWrite, 1, true);
    }

    enum Link { None, Bluetooth, Receiver }

    // Bluetooth LE paths contain vid&02046d, classic Bluetooth vid&0002046d.
    // Receivers: C52B and C532 are Unifying, C548 is Bolt.
    static readonly Regex bluetooth = new Regex("vid&(00)?02046d", RegexOptions.IgnoreCase);
    static readonly Regex receiver = new Regex("vid_046d&pid_(c52b|c532|c548)", RegexOptions.IgnoreCase);
    static readonly Dictionary<string, Link> links = new Dictionary<string, Link>();

    // Only called from one thread
    static List<KeyValuePair<string, Link>> Channels()
    {
        var found = new List<KeyValuePair<string, Link>>();
        foreach (var path in RawPaths())
        {
            Link link;
            if (!links.TryGetValue(path, out link))
            {
                link = bluetooth.IsMatch(path) ? Link.Bluetooth : receiver.IsMatch(path) ? Link.Receiver : Link.None;
                if (link != Link.None)
                {
                    bool? ok = IsHidPlusPlus(path);
                    if (ok == null) continue;
                    if (ok == false) link = Link.None;
                }
                links[path] = link;
            }
            if (link != Link.None) found.Add(new KeyValuePair<string, Link>(path, link));
        }
        return found;
    }

    // ---- Logitech HID++ 2.0 ----
    const int DeviceName = 0x0005, ChangeHost = 0x1814, SpecialKeys = 0x1B04, WirelessStatus = 0x1D4B;
    const int FirstKey = 0x00D1;        // control IDs D1, D2, D3 = Easy-Switch 1, 2, 3

    // Capture: the keyboard hands the key press to us and we switch both devices.
    // Report:  the keyboard only tells us about the press and switches by itself. We send the mouse.
    enum Mode { None, Capture, Report }

    class Info
    {
        public string Path, Name = "(unnamed)";
        public Link Link;
        public byte Index;              // FF = direct Bluetooth, 1-6 = place on the receiver
        public int Type, Slots;
        public byte HostFeature, KeyFeature, StatusFeature;
        public Mode Mode;
        public List<byte> Keys = new List<byte>();
        public string Id { get { return Path + "|" + Index; } }
        public bool IsKeyboard { get { return Type == 0; } }
        public bool IsPointer { get { return Type >= 3 && Type <= 5; } }     // mouse, touchpad, trackball
        public string Via { get { return Link == Link.Receiver ? "USB receiver" : "Bluetooth"; } }
    }

    class NoReply : IOException { public NoReply() : base("no reply from device") { } }

    class Device : IDisposable
    {
        public readonly Info Info;
        readonly Stream stream;
        readonly byte[] buffer = new byte[20];
        readonly Queue<byte[]> events = new Queue<byte[]>();
        Task<int> pending;
        // Tags our requests so that replies meant for Options+ are ignored. It changes with every
        // attempt, so a late reply to an earlier request is not mistaken for the current one.
        int tagCounter = Guid.NewGuid().GetHashCode() & 0xFF;

        Device(Stream s, Info i) { stream = s; Info = i; }

        public static Device Open(Info i)
        {
            var s = OpenStream(i.Path);
            return s == null ? null : new Device(s, i);
        }

        public void Dispose() { try { stream.Dispose(); } catch (IOException) { } }

        // One read stays pending across calls. .NET Framework cannot cancel a HID read.
        byte[] Read(int ms)
        {
            if (pending == null) pending = stream.ReadAsync(buffer, 0, buffer.Length);
            bool done;
            try { done = pending.Wait(ms); }
            catch (AggregateException e) { throw new IOException(e.InnerException.Message, e.InnerException); }
            if (!done) return null;
            int n = pending.Result; pending = null;
            if (n == 0) throw new IOException("device closed");
            if (n != 20 || buffer[0] != 0x11) return null;
            // Everything on a receiver shares one channel
            if (Info.Link == Link.Receiver && buffer[1] != Info.Index) return null;
            return (byte[])buffer.Clone();
        }

        // Messages the device sends on its own carry tag 0
        bool IsEvent(byte[] r)
        {
            return (r[3] & 0x0F) == 0 && r[2] != 0 &&
                ((r[2] == Info.KeyFeature && (r[3] == 0x00 || r[3] == 0x20)) || (r[2] == Info.StatusFeature && r[3] == 0x00));
        }

        public byte[] NextEvent(int ms)
        {
            if (events.Count > 0) return events.Dequeue();
            var r = Read(ms);
            return r != null && IsEvent(r) ? r : null;
        }

        byte Send(byte feature, int function, byte[] args)
        {
            var o = new byte[20];
            o[0] = 0x11; o[1] = Info.Index; o[2] = feature;
            o[3] = (byte)((function << 4) | (0x0C + (tagCounter++ & 3)));
            Array.Copy(args, 0, o, 4, args.Length);
            stream.Write(o, 0, o.Length);
            stream.Flush();
            return o[3];
        }

        // Returns the 16 reply bytes, or null if nothing came back
        byte[] TryAsk(int tries, int ms, byte feature, int function, params byte[] args)
        {
            for (int t = 0; t < tries; t++)
            {
                byte tag = Send(feature, function, args);
                var until = DateTime.UtcNow.AddMilliseconds(ms);
                while (DateTime.UtcNow < until)
                {
                    var r = Read(50);
                    if (r == null) continue;
                    if (IsEvent(r)) { events.Enqueue(r); continue; }
                    if (r[2] == 0xFF && r[3] == feature && r[4] == tag)
                    {
                        if (r[5] == 8) break;       // busy: try again
                        throw new InvalidOperationException("device returned error " + r[5]);
                    }
                    if (r[2] != feature || r[3] != tag) continue;
                    var reply = new byte[16]; Array.Copy(r, 4, reply, 0, 16);
                    return reply;
                }
            }
            return null;
        }

        byte[] Ask(byte feature, int function, params byte[] args)
        {
            var r = TryAsk(3, 600, feature, function, args);
            if (r == null) throw new NoReply();
            return r;
        }

        public bool Ping() { return TryAsk(1, 300, 0, 1, 0, 0, 0x5A) != null; }

        public byte FeatureIndex(int id) { return Ask(0, 0, (byte)(id >> 8), (byte)id)[0]; }

        public void Probe(bool reportOnly)
        {
            var i = Info;
            byte f = FeatureIndex(DeviceName);
            if (f != 0)
            {
                int len = Ask(f, 0)[0]; var name = new StringBuilder();
                while (name.Length < len)
                {
                    var part = Ask(f, 1, (byte)name.Length);
                    name.Append(Encoding.ASCII.GetString(part, 0, Math.Min(16, len - name.Length)));
                }
                i.Name = name.ToString().Trim('\0', ' ');
                i.Type = Ask(f, 2)[0];
            }
            else i.Type = -1;
            i.HostFeature = FeatureIndex(ChangeHost);
            if (i.HostFeature != 0) i.Slots = Ask(i.HostFeature, 0)[0];
            if (!i.IsKeyboard) return;

            i.KeyFeature = FeatureIndex(SpecialKeys);
            i.StatusFeature = FeatureIndex(WirelessStatus);
            if (i.KeyFeature == 0) return;
            var capture = new List<byte>(); var report = new List<byte>();
            int count = Ask(i.KeyFeature, 0)[0];
            for (int k = 0; k < count; k++)
            {
                var c = Ask(i.KeyFeature, 1, (byte)k);
                int id = (c[0] << 8) | c[1];
                if (id < FirstKey || id >= FirstKey + 3) continue;
                if ((c[4] & 0x20) != 0) capture.Add((byte)id);
                if ((c[8] & 0x04) != 0) report.Add((byte)id);
            }
            if (capture.Count > 0 && i.HostFeature != 0 && !reportOnly) { i.Mode = Mode.Capture; i.Keys = capture; }
            else if (report.Count > 0) { i.Mode = Mode.Report; i.Keys = report; }
        }

        public int CurrentSlot() { return Ask(Info.HostFeature, 0)[1] + 1; }

        // No reply expected: the device leaves at once
        public void SwitchTo(int slot) { Send(Info.HostFeature, 1, new[] { (byte)(slot - 1) }); }

        // In each flag byte, bit 0 is the setting and bit 1 says "bit 0 is valid".
        // The persistent bits are never set, so a restarted keyboard is always back to normal.
        public void WatchKeys(bool on)
        {
            byte v = (byte)(on ? 3 : 2);
            foreach (byte k in Info.Keys)
                if (Info.Mode == Mode.Capture) Ask(Info.KeyFeature, 3, 0, k, v, 0, 0);
                else Ask(Info.KeyFeature, 3, 0, k, 0, 0, 0, v);
        }

        public bool KeysWatched()
        {
            foreach (byte k in Info.Keys)
                if ((Ask(Info.KeyFeature, 2, 0, k)[Info.Mode == Mode.Capture ? 2 : 5] & 1) == 0) return false;
            return true;
        }
    }

    // ---- Settings and log ----
    static string logPath, keyboardName, mouseName;
    static bool dryRun, reportOnly;
    static EventWaitHandle stop;
    static readonly object logLock = new object();

    static void Log(string text)
    {
        string line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff ") + text;
        lock (logLock)
        {
            Console.WriteLine(line);
            try
            {
                var f = new FileInfo(logPath);
                if (f.Exists && f.Length > 200000) f.Delete();
                File.AppendAllText(logPath, line + Environment.NewLine);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }

    static double IdleSeconds()
    {
        var i = new LastInput(); i.Size = (uint)Marshal.SizeOf(typeof(LastInput));
        return GetLastInputInfo(ref i) ? unchecked((uint)Environment.TickCount - i.Tick) / 1000.0 : 0;
    }

    static bool Matches(Info i, string name) { return i.Name.IndexOf(name, StringComparison.OrdinalIgnoreCase) >= 0; }

    // ---- Finding devices ----
    static readonly Dictionary<string, Info> known = new Dictionary<string, Info>();    // lock before use
    static readonly Dictionary<string, DateTime> nextReceiverScan = new Dictionary<string, DateTime>();

    static void Forget(Info i) { lock (known) known.Remove(i.Id); }

    // Identifies devices we have not met yet. Known ones cost nothing.
    static List<Info> FindNew(List<string> problems)
    {
        var found = new List<Info>();
        foreach (var channel in Channels())
        {
            bool isReceiver = channel.Value == Link.Receiver;
            if (isReceiver)
            {
                DateTime next;
                if (nextReceiverScan.TryGetValue(channel.Key, out next) && DateTime.UtcNow < next) continue;
                nextReceiverScan[channel.Key] = DateTime.UtcNow.AddSeconds(10);
            }
            for (int index = isReceiver ? 1 : 0xFF; index <= (isReceiver ? 6 : 0xFF); index++)
            {
                var i = new Info(); i.Path = channel.Key; i.Link = channel.Value; i.Index = (byte)index;
                lock (known) if (known.ContainsKey(i.Id)) continue;
                try
                {
                    using (var d = Device.Open(i))
                    {
                        if (d == null || (isReceiver && !d.Ping())) continue;   // empty, asleep or elsewhere
                        d.Probe(reportOnly);
                    }
                    lock (known) known[i.Id] = i;
                    found.Add(i);
                }
                catch (IOException e) { if (problems != null) problems.Add("A " + i.Via + " device did not answer: " + e.Message.Trim()); }
                catch (InvalidOperationException e) { if (problems != null) problems.Add("A " + i.Via + " device could not be read: " + e.Message); }
            }
        }
        return found;
    }

    public static string[] Check(string keyboard, string mouse, bool reportMode)
    {
        reportOnly = reportMode;
        var lines = new List<string>(); int keyboardSlot = 0; bool haveMouse = false, mismatch = false;
        var devices = FindNew(lines);
        devices.Sort((a, b) => a.IsKeyboard == b.IsKeyboard ? 0 : a.IsKeyboard ? -1 : 1);
        foreach (var i in devices)
        {
            string s = i.Name + " (" + i.Via + "): ";
            try
            {
                using (var d = Device.Open(i))
                {
                    if (d == null) continue;
                    if (i.HostFeature == 0) { lines.Add(s + "not usable, it cannot be switched by software"); continue; }
                    int slot = d.CurrentSlot();
                    s += "slot " + slot + " of " + i.Slots;
                    if (i.IsKeyboard && i.Mode == Mode.None) s += ", not usable, it does not tell the computer about its Easy-Switch keys";
                    else if (i.IsKeyboard)
                    {
                        s += i.Mode == Mode.Capture ? ", full control of its Easy-Switch keys" : ", reports its Easy-Switch keys";
                        s += d.KeysWatched() ? " (being watched now)" : " (not being watched)";
                        if (Matches(i, keyboard)) { keyboardSlot = slot; s += "  <- keyboard"; }
                    }
                    else if (i.IsPointer && Matches(i, mouse))
                    {
                        haveMouse = true; s += "  <- mouse";
                        if (keyboardSlot != 0 && slot != keyboardSlot) mismatch = true;
                    }
                    lines.Add(s);
                }
            }
            catch (IOException e) { lines.Add(s + e.Message.Trim()); }
            catch (InvalidOperationException e) { lines.Add(s + e.Message); }
        }
        if (keyboardSlot == 0) lines.Add("No usable keyboard is connected. Press a key to wake it, then try again.");
        if (!haveMouse) lines.Add("No usable mouse is connected. Move it to wake it, then try again.");
        if (mismatch) lines.Add("WARNING: this computer is on different slot numbers on the keyboard and mouse. Pair both to the same number.");
        return lines.ToArray();
    }

    // ---- The follower ----
    static void SendMice(int slot)
    {
        var mice = new List<Info>(); int sent = 0;
        lock (known) foreach (var i in known.Values) if (i.IsPointer && i.HostFeature != 0 && Matches(i, mouseName)) mice.Add(i);
        foreach (var i in mice)
        {
            try
            {
                using (var d = Device.Open(i))
                {
                    if (d == null) continue;
                    if (i.Link == Link.Receiver)
                    {
                        // Its place on the receiver may be empty, or taken by another device since
                        if (!d.Ping()) continue;
                        if (d.FeatureIndex(ChangeHost) != i.HostFeature) { Forget(i); continue; }
                    }
                    if (slot > i.Slots) { Log(i.Name + " has no slot " + slot + ", so it stays here."); sent++; continue; }
                    if (!dryRun) d.SwitchTo(slot);
                    Log((dryRun ? "Dry run, would send: " : "") + i.Name + " -> slot " + slot);
                    sent++;
                }
            }
            catch (IOException e) { Log(i.Name + " did not take the command: " + e.Message.Trim()); }
            catch (InvalidOperationException e) { Log(i.Name + " did not take the command: " + e.Message); }
        }
        if (sent == 0) Log("No mouse is connected here (asleep or already elsewhere). Only the keyboard switches.");
    }

    class Watcher
    {
        readonly Info info;
        bool present;           // answered last time we asked
        bool announced;         // "connected" already logged for this visit
        bool? alreadyOn;        // reporting was on before we started, so leave it on when we stop
        int here;               // slot number of this computer

        public Watcher(Info i) { info = i; }

        public void Run()
        {
            while (!stop.WaitOne(0))
            {
                int wait = 1000;
                try
                {
                    using (var d = Device.Open(info))
                        if (d != null && !Session(d, ref wait)) return;
                }
                catch (IOException) { if (announced) Log(info.Name + " disconnected."); announced = false; }
                catch (Exception e) { Log(info.Name + ": " + e.Message + ". Looking for it again."); Forget(info); return; }
                present = false;
                stop.WaitOne(wait);
            }
        }

        // Returns false when this device is gone for good and must be looked up again
        bool Session(Device d, ref int wait)
        {
            bool isReceiver = info.Link == Link.Receiver;
            int held = 0;
            DateTime heldSince = DateTime.MinValue, nextContact = DateTime.UtcNow, nextPresence = DateTime.UtcNow, quietUntil = DateTime.MinValue;

            while (!stop.WaitOne(0))
            {
                var now = DateTime.UtcNow;

                // Windows removes the interface when a Bluetooth device leaves. A receiver stays.
                if (!isReceiver && now >= nextPresence)
                {
                    if (!IsPresent(info.Path)) throw new IOException("gone");
                    nextPresence = now.AddSeconds(2);
                }

                if (held == 0 && now >= nextContact)
                {
                    try { if (!Contact(d, isReceiver)) return false; }
                    catch (NoReply) { present = false; }        // asleep or busy: keep listening
                    nextContact = DateTime.UtcNow.AddSeconds(!present ? 1 : isReceiver ? 3 : 30);
                }

                int target = 0;
                var r = d.NextEvent(held != 0 ? 50 : 200);
                if (r != null && r[2] == info.StatusFeature)
                {
                    // The keyboard has just (re)connected and lost its settings
                    if (r[5] == 1) { present = false; nextContact = DateTime.UtcNow; }
                }
                else if (r != null && info.Mode == Mode.Report && r[3] == 0x20)
                {
                    for (int i = 4; i + 2 < 20 && target == 0; i += 3) target = KeyNumber(r[i], r[i + 1]);
                    if (DateTime.UtcNow < quietUntil) target = 0;       // press and release are both reported
                    if (target != 0) quietUntil = DateTime.UtcNow.AddSeconds(1);
                }
                else if (r != null && info.Mode == Mode.Capture && r[3] == 0x00)
                {
                    int down = 0;
                    for (int i = 4; i < 12 && down == 0; i += 2) down = KeyNumber(r[i], r[i + 1]);
                    if (held == 0 && down != 0) { held = down; heldSince = DateTime.UtcNow; }
                    else if (held != 0 && down != held) { target = held; held = 0; }
                }
                // Switching while the key is still down can pull the keyboard back, so wait for
                // the release, but no longer than a second.
                if (held != 0 && (DateTime.UtcNow - heldSince).TotalSeconds > 1) { target = held; held = 0; }
                if (target == 0) continue;

                Log(info.Name + ": Easy-Switch " + target + " pressed");
                if (target == here) { Log("Already on slot " + target + ", nothing to do."); continue; }
                SendMice(target);
                if (info.Mode == Mode.Report) Log(info.Name + " switches to slot " + target + " by itself.");
                else if (dryRun) { Log("Dry run, would send: " + info.Name + " -> slot " + target); continue; }
                else { d.SwitchTo(target); Log(info.Name + " -> slot " + target); }

                // Leave the keyboard alone for a moment: talking to it can pull it back
                present = announced = false;
                if (!isReceiver) { wait = 3000; return true; }
                nextContact = DateTime.UtcNow.AddSeconds(3);
            }
            Release(d);
            return true;
        }

        static int KeyNumber(byte hi, byte lo) { return hi == 0 && lo >= FirstKey && lo < FirstKey + 3 ? lo - FirstKey + 1 : 0; }

        bool Contact(Device d, bool isReceiver)
        {
            if (present)
            {
                // Something else can reset the keys. Skip this while the PC is idle so the keyboard can sleep.
                if (IdleSeconds() > 60) return true;
                if (isReceiver && !d.Ping()) { present = false; return true; }
                if (!d.KeysWatched()) { d.WatchKeys(true); Log(info.Name + ": its keys had been reset. Watching them again."); }
                return true;
            }
            if (isReceiver)
            {
                if (!d.Ping()) return true;
                if (d.FeatureIndex(SpecialKeys) != info.KeyFeature) { Forget(info); return false; }     // another device took its place
            }
            here = info.HostFeature != 0 ? d.CurrentSlot() : 0;
            if (alreadyOn == null) alreadyOn = info.Mode == Mode.Report && d.KeysWatched();
            d.WatchKeys(true);
            present = true;
            if (!announced)
            {
                announced = true;
                Log(info.Name + " connected on slot " + here + " (" + info.Via + "). " +
                    (info.Mode == Mode.Capture ? "Watching its Easy-Switch keys" : "Listening for its Easy-Switch keys") + (dryRun ? " (dry run)." : "."));
            }
            return true;
        }

        void Release(Device d)
        {
            if (alreadyOn == null) return;      // never touched it
            try
            {
                if (alreadyOn == false) d.WatchKeys(false);
                Log("Stopped. " + info.Name + ": Easy-Switch keys are back to normal.");
            }
            catch (IOException) { Log("Stopped. " + info.Name + " did not answer. Its keys go back to normal when it reconnects."); }
            catch (InvalidOperationException e) { Log("Stopped. " + info.Name + ": " + e.Message); }
        }
    }

    static void Loop()
    {
        var watchers = new List<Thread>();
        Log("Started" + (dryRun ? " (dry run)." : "."));
        while (!stop.WaitOne(0))
        {
            try
            {
                foreach (var i in FindNew(null))
                {
                    if (i.IsPointer && Matches(i, mouseName))
                        Log("Found " + i.Name + " (" + i.Via + ")" + (i.HostFeature != 0 ? "." : ", but it cannot be switched by software."));
                    if (!i.IsKeyboard || !Matches(i, keyboardName)) continue;
                    if (i.Mode == Mode.None) { Log("Found " + i.Name + ", but it does not tell the computer about its Easy-Switch keys, so it cannot be used."); continue; }
                    var t = new Thread(new Watcher(i).Run); t.IsBackground = true; t.Start();
                    watchers.Add(t);
                }
            }
            catch (Exception e) { Log("Unexpected: " + e); }
            stop.WaitOne(3000);
        }
        foreach (var t in watchers) t.Join(6000);
    }

    // Returns null if another copy is already running
    public static Thread Start(string keyboard, string mouse, bool dry, bool reportMode, string log, string stopName)
    {
        bool isNew;
        stop = new EventWaitHandle(false, EventResetMode.ManualReset, stopName, out isNew);
        if (!isNew) { stop.Dispose(); return null; }
        keyboardName = keyboard; mouseName = mouse; dryRun = dry; reportOnly = reportMode; logPath = log;
        var t = new Thread(Loop); t.IsBackground = true; t.Start();
        return t;
    }
    public static void Stop() { stop.Set(); }
}
'@

if ($Check) {
    [EasySwitchFollower]::Check($Keyboard, $Mouse, [bool]$ReportOnly)
    return
}

$log = Join-Path $PSScriptRoot 'MouseFollowsKeyboard.log'
$thread = [EasySwitchFollower]::Start($Keyboard, $Mouse, [bool]$DryRun, [bool]$ReportOnly, $log, $stopEvent)
if (-not $thread) { throw 'It is already running. Use -Stop first.' }
try { while ($thread.IsAlive) { Start-Sleep -Milliseconds 200 } }
finally {
    # Also runs on Ctrl+C, so the keys are always handed back
    [EasySwitchFollower]::Stop()
    [void]$thread.Join(8000)
}
