// LapLogoff 2: signs out whoever is at the console when the laptop's lid closes.
//
// Runs as SYSTEM in session 0, started at boot by the scheduled task \LapLogoff\Lid close sign-out
// (see Install.ps1). It registers a hidden message-only window for the lid-switch power
// notification (GUID_LIDSWITCH_STATE_CHANGE). When the lid closes (state 0) and someone is signed
// in at the console, it signs that session out with WTSLogoffSession. That sign-out doesn't wait
// for apps to agree, so there is no "apps are preventing sign-out" screen left for the next person
// to cancel. Remote sessions are never touched: only the console session is.
//
// Install.ps1 compiles this on the device with the .NET Framework's own csc.exe, which only knows
// C# 5: no string interpolation, ?. or nameof.
//
// Usage: LapLogoff.exe [--dry-run] [<log file>]
//   --dry-run   log what would happen on lid close, but never sign anyone out
//   <log file>  default C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\LapLogoff-Activity.log

using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("LapLogoff")]
[assembly: AssemblyDescription("Signs out the console user when the laptop lid closes")]
[assembly: AssemblyProduct("LapLogoff")]
[assembly: AssemblyVersion("2.0.0.0")]
[assembly: AssemblyFileVersion("2.0.0.0")]
[assembly: AssemblyInformationalVersion("2.0.0")]

namespace LapLogoff
{
    static class Program
    {
        public static readonly Guid LidSwitchGuid = new Guid("BA3E0F4D-B817-4094-A2D1-D56379E6A0F3");
        const string DefaultLog = @"C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\LapLogoff-Activity.log";
        const long MaxLogBytes = 1024 * 1024;
        const uint NoSession = 0xFFFFFFFF;
        const int WTSUserName = 5;
        const int DEVICE_NOTIFY_WINDOW_HANDLE = 0;

        static string logPath = DefaultLog;
        static bool dryRun;
        static readonly object logLock = new object();

        [DllImport("user32.dll", SetLastError = true)]
        static extern IntPtr RegisterPowerSettingNotification(IntPtr recipient, ref Guid powerSettingGuid, int flags);

        [DllImport("kernel32.dll")]
        static extern uint WTSGetActiveConsoleSessionId();

        [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool WTSQuerySessionInformation(IntPtr server, uint sessionId, int infoClass, out IntPtr buffer, out int bytesReturned);

        [DllImport("wtsapi32.dll")]
        static extern void WTSFreeMemory(IntPtr memory);

        [DllImport("wtsapi32.dll", SetLastError = true)]
        static extern bool WTSLogoffSession(IntPtr server, uint sessionId, bool wait);

        [STAThread]
        static int Main(string[] args)
        {
            foreach (string arg in args)
            {
                if (string.Equals(arg, "--dry-run", StringComparison.OrdinalIgnoreCase)) dryRun = true;
                else logPath = arg;
            }

            bool firstInstance;
            Mutex mutex = new Mutex(true, dryRun ? @"Global\LapLogoff-DryRun" : @"Global\LapLogoff", out firstInstance);
            if (!firstInstance)
            {
                Log("LapLogoff is already running; this copy exits.");
                return 0;
            }

            try
            {
                // An error in the window procedure ends the process (and the scheduled task starts
                // it again) instead of showing an error dialog nobody can see in session 0.
                Application.SetUnhandledExceptionMode(UnhandledExceptionMode.ThrowException);

                Process self = Process.GetCurrentProcess();
                Log("LapLogoff " + Application.ProductVersion + " starting: process " + self.Id + ", session " +
                    self.SessionId + ", " + Environment.UserName + (dryRun ? ", DRY RUN (never signs out)" : ""));

                LidWindow window = new LidWindow();
                Guid lid = LidSwitchGuid;
                if (RegisterPowerSettingNotification(window.Handle, ref lid, DEVICE_NOTIFY_WINDOW_HANDLE) == IntPtr.Zero)
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "Registering for the lid switch notification failed");
                Log("Listening for the lid switch.");

                Application.Run();
                GC.KeepAlive(window);
                Log("LapLogoff stopping.");
                return 0;
            }
            catch (Exception e)
            {
                Log("LapLogoff stopped by an error: " + e);
                return 1;
            }
            finally
            {
                GC.KeepAlive(mutex);
            }
        }

        // state: 0 = closed, 1 = open. Windows also sends the current state right after registering.
        public static void OnLidSwitch(int state)
        {
            if (state != 0)
            {
                Log("Lid open.");
                return;
            }

            uint session = WTSGetActiveConsoleSessionId();
            if (session == NoSession || session == 0)
            {
                Log("Lid closed; no session is attached to the console.");
                return;
            }
            string user = SessionUserName(session);
            if (string.IsNullOrEmpty(user))
            {
                Log("Lid closed; nobody is signed in at the console (session " + session + ").");
                return;
            }
            if (IsWindowsSignInAccount(user))
            {
                Log("Lid closed; console session " + session + " is Windows' own sign-in session (" + user +
                    "), not a person's: leaving it alone.");
                return;
            }
            if (dryRun)
            {
                Log("Lid closed; DRY RUN: would sign out console session " + session + ".");
                return;
            }
            if (WTSLogoffSession(IntPtr.Zero, session, false))
                Log("Lid closed; signing out console session " + session + ".");
            else
                Log("Lid closed; signing out console session " + session + " FAILED: " +
                    new Win32Exception(Marshal.GetLastWin32Error()).Message);
        }

        // Windows 11 24H2 and later sign in the local account WsiAccount ("used by the system for Web
        // Sign-in scenarios") at boot and after each sign-out when Fast First Sign-in is on, so the
        // console session at the sign-in screen belongs to it. Signing that session out would
        // interfere with the next person's sign-in.
        static bool IsWindowsSignInAccount(string user)
        {
            return string.Equals(user, "WsiAccount", StringComparison.OrdinalIgnoreCase);
        }

        // The session's user name, or "" at the sign-in screen. People's names are never logged.
        static string SessionUserName(uint session)
        {
            IntPtr buffer;
            int bytes;
            if (!WTSQuerySessionInformation(IntPtr.Zero, session, WTSUserName, out buffer, out bytes))
            {
                Log("Can't read session " + session + ": " + new Win32Exception(Marshal.GetLastWin32Error()).Message);
                return "";
            }
            try
            {
                return Marshal.PtrToStringUni(buffer) ?? "";
            }
            finally
            {
                WTSFreeMemory(buffer);
            }
        }

        public static void Log(string message)
        {
            lock (logLock)
            {
                try
                {
                    Directory.CreateDirectory(Path.GetDirectoryName(logPath));
                    FileInfo info = new FileInfo(logPath);
                    if (info.Exists && info.Length > MaxLogBytes)
                    {
                        string old = Path.ChangeExtension(logPath, ".old.log");
                        File.Delete(old);
                        File.Move(logPath, old);
                    }
                    File.AppendAllText(logPath, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff") + "  " + message + Environment.NewLine);
                }
                catch (Exception)
                {
                    // Logging must never stop the sign-out.
                }
            }
        }
    }

    // A hidden message-only window: the recipient for the lid switch notification.
    class LidWindow : NativeWindow
    {
        const int WM_POWERBROADCAST = 0x0218;
        const int PBT_POWERSETTINGCHANGE = 0x8013;
        static readonly IntPtr HWND_MESSAGE = new IntPtr(-3);

        public LidWindow()
        {
            CreateParams cp = new CreateParams();
            cp.Parent = HWND_MESSAGE;
            CreateHandle(cp);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_POWERBROADCAST && m.WParam.ToInt64() == PBT_POWERSETTINGCHANGE)
            {
                // POWERBROADCAST_SETTING: GUID PowerSetting (16 bytes), DWORD DataLength, then Data.
                Guid setting = (Guid)Marshal.PtrToStructure(m.LParam, typeof(Guid));
                if (setting == Program.LidSwitchGuid)
                {
                    int state = Marshal.ReadInt32(m.LParam, 20);
                    try
                    {
                        Program.OnLidSwitch(state);
                    }
                    catch (Exception e)
                    {
                        Program.Log("Error handling the lid switch: " + e);
                    }
                }
                m.Result = new IntPtr(1);
                return;
            }
            base.WndProc(ref m);
        }
    }
}
