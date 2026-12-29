using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Windows.Media.Imaging;
using Microsoft.Win32;

namespace Clicknwin {
    internal static class Platform {
        internal static class Windows {
            internal static readonly bool IsWindows11=Environment.OSVersion.Version.Build>=22000;
        }
        internal const string Personalize = @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
        internal static readonly string Win = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        internal static readonly string AppDir=Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
        internal static readonly bool Portable=File.Exists(Path.Combine(AppDir,"portable.txt"));
        internal static readonly string UserStore=Portable?Path.Combine(AppDir,"Data"):Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"clicknsearch");
        internal static readonly string Exe = Assembly.GetExecutingAssembly().Location;
        internal static bool Admin { get { using(var id=WindowsIdentity.GetCurrent()) return new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator); } }
        internal static string Quote(string value) {
            if(value.IndexOf('"')>=0) throw new ArgumentException(L.T("Недопустимый символ в пути."));
            int trailing=value.Length-value.TrimEnd('\\').Length;
            return "\""+value+new string('\\',trailing)+"\"";
        }
        internal static void Open(string target,string args=null) {
            Process.Start(new ProcessStartInfo(target,args ?? "") {UseShellExecute=true});
        }
        internal static void EnsureNormal(string path) {
            for(string current=Path.GetFullPath(path); current!=null; current=Path.GetDirectoryName(current)){
                if((File.Exists(current)||Directory.Exists(current)) && (File.GetAttributes(current)&FileAttributes.ReparsePoint)!=0)
                    throw new IOException(L.T("Путь проходит через ссылку или точку подключения: ")+current);
            }
        }
        internal static void AtomicWrite(string path, byte[] bytes) {
            EnsureNormal(path);
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string temp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
            try {
                using(var f=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){f.Write(bytes,0,bytes.Length);f.Flush(true);}
                if(File.Exists(path))File.Replace(temp,path,null);
                else File.Move(temp,path);
            }finally{if(File.Exists(temp))File.Delete(temp);}
        }
        internal static byte[] Resource(string name) {
            using(var src=Assembly.GetExecutingAssembly().GetManifestResourceStream(name)){
                if(src==null)throw new FileNotFoundException(L.T("Ресурс сборки не найден: ")+name);
                using(var dest=new MemoryStream()){src.CopyTo(dest);return dest.ToArray();}
            }
        }
        internal static string Size(long bytes) {
            string[] units={L.T("Б"),L.T("КБ"),L.T("МБ"),L.T("ГБ"),L.T("ТБ")};
            double n=bytes; int i=0;
            while(n>=1024 && i<units.Length-1){n/=1024;i++;}
            return n.ToString(i==0?"0":"0.#")+" "+units[i];
        }
        internal static int Dword(string path,string name,int fallback) {
            object obj=Registry.GetValue(@"HKEY_CURRENT_USER\"+path,name,null);
            return obj==null?fallback:Convert.ToInt32(obj);
        }
        internal static BitmapSource AssetIcon(string key,int pixels=96) {
            using(var s=new MemoryStream(Resource(key+".ico"))){
                var decoder=new IconBitmapDecoder(s,BitmapCreateOptions.PreservePixelFormat,BitmapCacheOption.OnLoad);
                var frame=decoder.Frames.OrderBy(f=>Math.Abs(f.PixelWidth-pixels)).ThenByDescending(f=>f.Format.BitsPerPixel).First();
                frame.Freeze();return frame;
            }
        }
        [DllImport("shell32.dll",CharSet=CharSet.Unicode)] internal static extern void SHChangeNotify(int change,uint flags,string path,IntPtr other);
    }
}
