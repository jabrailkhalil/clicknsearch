using System;
using System.IO;
using System.Text;
using System.Runtime.InteropServices.ComTypes;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;

namespace Clicknwin {
    internal static class FindLink {
        const string Switch="--find";
        // Keep the standalone taskbar identity and always relaunch this executable.
        const string Identity="ClicknWin.Tools.FileSearch";
        internal static string Target {get{return typeof(Program).Assembly.Location;}}
        [DllImport("shell32.dll",CharSet=CharSet.Unicode,ExactSpelling=true)]
        static extern int SetCurrentProcessExplicitAppUserModelID(string id);
        [StructLayout(LayoutKind.Sequential,Pack=4)]
        struct PropertyKey {internal Guid Format;internal uint Id;}
        [StructLayout(LayoutKind.Explicit,Size=24)]
        struct Value {
            [FieldOffset(0)]internal ushort Type;
            [FieldOffset(8)]internal IntPtr Text;
        }
        [ComImport,Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPropertyStore {
            void GetCount(out uint count);
            void GetAt(uint index,out PropertyKey key);
            void GetValue(ref PropertyKey key,out Value value);
            void SetValue(ref PropertyKey key,ref Value value);
            void Commit();
        }
        [DllImport("ole32.dll")] static extern int PropVariantClear(ref Value value);
        static bool OurShortcut(string path,string command,string identity){
            var current=(StartupList.IShellLinkW)new StartupList.ShellLink();
            try{
                ((IPersistFile)current).Load(path,0);
                var args=new StringBuilder(32768);
                current.GetArguments(args,args.Capacity);
                if(args.ToString()!=command)return false;
                var key=new PropertyKey{Format=new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"),Id=5};
                Value value;
                ((IPropertyStore)current).GetValue(ref key,out value);
                try{return value.Type==31&&Marshal.PtrToStringUni(value.Text)==identity;}
                finally{PropVariantClear(ref value);}
            }finally{Marshal.FinalReleaseComObject(current);}
        }
        static void SetIdentity(object link,string identity){
            var properties=(IPropertyStore)link;
            SetProperty(properties,5,identity);properties.Commit();
        }
        static void SetProperty(IPropertyStore properties,uint id,string text){
            var key=new PropertyKey{Format=new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"),Id=id};
            var value=new Value{Type=31,Text=Marshal.StringToCoTaskMemUni(text)};
            try{properties.SetValue(ref key,ref value);}
            finally{Marshal.FreeCoTaskMem(value.Text);}
        }
        [DllImport("shell32.dll",ExactSpelling=true,PreserveSig=false)]
        static extern void SHGetPropertyStoreForWindow(IntPtr hwnd,ref Guid iid,[MarshalAs(UnmanagedType.Interface)]out IPropertyStore store);
        internal static void IdentifyWindow(Window window){
            // A warm index can be hosted by the tray process. Give this HWND
            // its own taskbar group and relaunch verb before the first Show.
            IPropertyStore store=null;
            try{
                var iid=typeof(IPropertyStore).GUID;
                SHGetPropertyStoreForWindow(new System.Windows.Interop.WindowInteropHelper(window).Handle,ref iid,out store);
                string exe=Target;
                SetProperty(store,2,Platform.Quote(exe)+" "+Switch);
                SetProperty(store,4,Brand.SearchName);
                SetProperty(store,3,exe+",0");
                SetProperty(store,5,Identity);
            }catch(COMException){}finally{if(store!=null)Marshal.FinalReleaseComObject(store);}
        }
        internal static async System.Threading.Tasks.Task<bool?> TryPin(){
            try{
                var taskbar=Windows.UI.Shell.TaskbarManager.GetDefault();
                if(taskbar==null||!taskbar.IsPinningAllowed)return null;
                if(await WinOperation.Wait(taskbar.IsCurrentAppPinnedAsync(),3000))return true;
                var window=Application.Current.MainWindow;
                if(window==null||!window.IsActive)return null;
                return await WinOperation.Wait(taskbar.RequestPinCurrentAppAsync(),120000);
            }catch(Exception){return null;} // Unavailable on some unpackaged or older Windows builds.
        }
        internal sealed class Session:IDisposable {
            // Match the suite's activation protocol only within this folder.
            static string ChannelFor(string directory){
                string path=Path.GetFullPath(directory).TrimEnd('\\').ToUpperInvariant();
                using(var hash=System.Security.Cryptography.SHA256.Create()){
                    string key=BitConverter.ToString(hash.ComputeHash(Encoding.UTF8.GetBytes(path)),0,16).Replace("-","");
                    return @"Local\ClickNWin.Find."+System.Security.Principal.WindowsIdentity.GetCurrent().User.Value+"."+key;
                }
            }
            static readonly string Channel=ChannelFor(Platform.AppDir);
            readonly EventWaitHandle signal,request;
            readonly RegisteredWaitHandle listener;
            bool disposed;
            internal readonly bool First;
            // A second hotkey or catalog click should not have to boot the
            // CLR and WPF in another process just to activate the first one.
            internal static bool Wake(bool pin){
                EventWaitHandle active,request;
                try{
                    if(!EventWaitHandle.TryOpenExisting(Channel,out active))return false;
                    using(active){
                        if(pin){
                            if(!EventWaitHandle.TryOpenExisting(Channel+".Pin",out request))return false;
                            using(request)request.Set();
                        }
                        return active.Set();
                    }
                }catch(UnauthorizedAccessException){return false;}
            }
            internal Session(Application app,bool pin,Action<bool> activate,bool notify=true){
                signal=new EventWaitHandle(false,EventResetMode.AutoReset,Channel,out First);
                request=new EventWaitHandle(false,EventResetMode.AutoReset,Channel+".Pin");
                if(!First){if(notify){if(pin)request.Set();signal.Set();}return;}
                listener=ThreadPool.RegisterWaitForSingleObject(signal,(state,timeout)=>{
                    if(!app.Dispatcher.HasShutdownStarted)app.Dispatcher.BeginInvoke(new Action(()=>{
                        if(!disposed&&!app.Dispatcher.HasShutdownStarted)activate(request.WaitOne(0));
                    }));
                },null,Timeout.Infinite,false);
            }
            public void Dispose(){
                if(disposed)return;
                disposed=true;if(listener!=null)listener.Unregister(null);
                request.Dispose();signal.Dispose();
            }
        }
        internal static int Run(Application app,bool pin=false){
            Marshal.ThrowExceptionForHR(SetCurrentProcessExplicitAppUserModelID(Identity));
            FindWindow win=null;
            using(var session=new Session(app,pin,activatePin=>{if(activatePin)win.PinSearch();else win.BringForward();})){
                if(!session.First)return 0;
                win=new FindWindow(null);
                if(pin){
                    EventHandler loaded=null;
                    loaded=(s,e)=>{win.ContentRendered-=loaded;win.PinSearch();};
                    win.ContentRendered+=loaded;
                }
                return app.Run(win);
            }
        }
        internal static string Create(string folder,string exe,string store){
            const string command=Switch;
            const string identity=Identity;
            string link=Path.Combine(folder,Brand.SearchName+".lnk");
            // Keep the icon next to local preferences. A user can move the app
            // and then refresh the link from the menu without replacing other links.
            string ico=Path.Combine(store,"Icons","FileSearch-v3.ico");
            Platform.EnsureNormal(link);Platform.EnsureNormal(ico);
            if(!File.Exists(exe)||!Directory.Exists(folder))throw new FileNotFoundException();
            string stage=Path.Combine(folder,Guid.NewGuid().ToString("N")+".lnk");
            try{
                // Keep a foreign or installer-owned shortcut intact. A legacy link
                // without the search AppUserModelID would pin the wrong window.
                if(File.Exists(link)&&!OurShortcut(link,command,identity)){
                    link=Path.Combine(folder,"Search ("+Brand.DisplayName+").lnk");
                    Platform.EnsureNormal(link);
                }
                bool update=File.Exists(link)&&(!IsLink(link,exe,ico,command)||!OurShortcut(link,command,identity));
                if(update&&!OurShortcut(link,command,identity))
                    throw new IOException(L.S("Уже есть другой ярлык с этим именем.","Another shortcut already uses this name.","已有同名快捷方式。"));
                Platform.AtomicWrite(ico,SpaceArt.IconBytes("search"));
                if(update||!File.Exists(link)){
                    var file=(StartupList.IShellLinkW)new StartupList.ShellLink();
                    try{
                        file.SetPath(exe);file.SetArguments(command);file.SetWorkingDirectory(Path.GetDirectoryName(exe));
                        file.SetIconLocation(ico,0);file.SetDescription(SpaceView.FindTitle);
                        SetIdentity(file,identity);
                        ((IPersistFile)file).Save(stage,true);
                    }finally{Marshal.FinalReleaseComObject(file);}
                    if(!IsLink(stage,exe,ico,command))throw new IOException(L.S("Не удалось проверить ярлык.","Could not verify the shortcut.","无法验证快捷方式。"));
                    if(update){
                        Platform.EnsureNormal(link);
                        if(!OurShortcut(link,command,identity))throw new IOException(L.S("Ярлык изменился.","The shortcut has changed.","快捷方式已更改。"));
                        File.Replace(stage,link,null);
                    }else File.Move(stage,link);
                }
                Platform.SHChangeNotify(0x2000,0x0005,link,IntPtr.Zero);
                return link;
            }finally{
                if(File.Exists(stage))File.Delete(stage);
            }
        }
        static bool IsLink(string file,string exe,string ico,string command){
            var current=(StartupList.IShellLinkW)new StartupList.ShellLink();
            try{
                ((IPersistFile)current).Load(file,0);
                var value=new StringBuilder(32768);
                current.GetPath(value,value.Capacity,IntPtr.Zero,4);
                if(!String.Equals(value.ToString(),exe,StringComparison.OrdinalIgnoreCase))return false;
                value.Clear();current.GetArguments(value,value.Capacity);
                if(value.ToString()!=command)return false;
                int index;
                value.Clear();current.GetIconLocation(value,value.Capacity,out index);
                return index==0&&String.Equals(value.ToString(),ico,StringComparison.OrdinalIgnoreCase);
            }finally{Marshal.FinalReleaseComObject(current);}
        }
    }
}
