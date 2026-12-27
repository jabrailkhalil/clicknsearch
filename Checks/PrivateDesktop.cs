using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;

// Separate Win32 desktop, never switched into view. Refuse to run on the
// interactive desktop, even if the child test script is invoked directly.
public static class SearchTestDesktop {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Startup {
        public int cb;
        public string reserved, desktop, title;
        public int x, y, cx, cy, xc, yc, fill, flags;
        public short show, cb2;
        public IntPtr p2, input, output, error;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct Info { public IntPtr process, thread; public int pid, tid; }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateDesktop(string n, IntPtr d, IntPtr dm, int f, uint mask, IntPtr sa);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcess(string app, StringBuilder cmd, IntPtr at, IntPtr th, bool inherit,
        uint flags, IntPtr env, string cwd, ref Startup si, out Info pi);
    [DllImport("kernel32.dll")] static extern int WaitForSingleObject(IntPtr h, int time);
    [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h, out int code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(uint id);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool GetUserObjectInformationW(IntPtr obj, int kind, StringBuilder text, int count, out int needed);

    public static bool IsPrivate(string name) {
        var current = new StringBuilder(256);
        int size;
        return name.StartsWith("ClickNSearchQA", StringComparison.Ordinal) &&
            GetUserObjectInformationW(GetThreadDesktop(GetCurrentThreadId()), 2, current, 512, out size) &&
            current.ToString() == name;
    }

    public static int Run(string name, string app, string command, string directory) {
        IntPtr desktop = CreateDesktop(name, IntPtr.Zero, IntPtr.Zero, 0, 0x1ff, IntPtr.Zero);
        if (desktop == IntPtr.Zero) throw new Win32Exception();
        try {
            var startup = new Startup { cb = Marshal.SizeOf(typeof(Startup)), desktop = @"WinSta0\" + name };
            Info child;
            if (!CreateProcess(app, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, false,
                0x08000000, IntPtr.Zero, directory, ref startup, out child)) throw new Win32Exception();
            CloseHandle(child.thread);
            try {
                if (WaitForSingleObject(child.process, 180000) != 0) throw new TimeoutException("UI runner timed out.");
                int code;
                if (!GetExitCodeProcess(child.process, out code)) throw new Win32Exception();
                return code;
            } finally { CloseHandle(child.process); }
        } finally { CloseDesktop(desktop); }
    }
}
