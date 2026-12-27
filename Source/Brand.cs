using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Runtime.InteropServices;
using Icon=System.Drawing.Icon;

namespace Clicknwin {
    internal static class Brand {
        internal const string SearchName="Click’n’Search";
        internal const string DisplayName=SearchName;
        [DllImport("user32.dll")]static extern IntPtr SendMessage(IntPtr h,int m,IntPtr wp,IntPtr lp);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)]
        static extern uint PrivateExtractIcons(string file,int index,int x,int y,out IntPtr icon,out uint id,uint n,uint flags);
        [DllImport("user32.dll")]static extern bool DestroyIcon(IntPtr icon);
        // Select the frame in physical pixels instead of stretching the default 32 px shell icon.
        static Icon Frame(int pixels){
            IntPtr h;uint id;
            if(PrivateExtractIcons(Platform.Exe,0,pixels,pixels,out h,out id,1,0)!=1||h==IntPtr.Zero)
                return Icon.ExtractAssociatedIcon(Platform.Exe);
            try{using(var temp=Icon.FromHandle(h))return (Icon)temp.Clone();}
            finally{DestroyIcon(h);}
        }
        internal static void Attach(Window window){
            Icon small=null,large=null;
            Action refresh=()=>{
                var hwnd=new WindowInteropHelper(window).Handle;
                if(hwnd==IntPtr.Zero)return;
                double dpi=VisualTreeHelper.GetDpi(window).DpiScaleX;
                var s=Frame((int)Math.Round(16*dpi));var l=Frame((int)Math.Round(32*dpi));
                SendMessage(hwnd,0x80,IntPtr.Zero,s.Handle);SendMessage(hwnd,0x80,new IntPtr(1),l.Handle);
                if(small!=null)small.Dispose();if(large!=null)large.Dispose();small=s;large=l;
            };
            window.SourceInitialized+=(s,e)=>refresh();
            window.DpiChanged+=(s,e)=>window.Dispatcher.BeginInvoke(new Action(()=>{if(window.IsVisible)refresh();}));
            window.Closed+=(s,e)=>{if(small!=null)small.Dispose();if(large!=null)large.Dispose();};
        }
    }
}
