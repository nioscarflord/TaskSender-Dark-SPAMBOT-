@echo off
setlocal DisableDelayedExpansion
set "TASKSENDER_FILE=%~f0"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -Command "$ErrorActionPreference='Stop'; try { $s=[IO.File]::ReadAllText($env:TASKSENDER_FILE,[Text.Encoding]::UTF8); $i=$s.LastIndexOf('// TaskSender source'); if($i -lt 0){throw 'Incomplete BAT file'}; Add-Type -TypeDefinition ($s.Substring($i)) -Language CSharp -ReferencedAssemblies 'System.dll','System.Core.dll','System.Drawing.dll','System.Windows.Forms.dll'; [TaskSender.Program]::Run($env:TASKSENDER_FILE) } catch { Write-Host $_.Exception.ToString(); exit 1 }"
if errorlevel 1 pause
exit /b
// TaskSender source
using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Drawing;
using System.Globalization;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.ComponentModel;
using System.Threading;
using System.Windows.Forms;
using Timer = System.Windows.Forms.Timer;

namespace TaskSender {
public static class Program {
 [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
 public static void Run(string file) {
  try { SetProcessDPIAware(); } catch(EntryPointNotFoundException) {}
  Application.EnableVisualStyles();
  Application.SetCompatibleTextRenderingDefault(false);
  using(var gui=new Main(Path.GetDirectoryName(file))) Application.Run(gui);
 }
}

internal class Document {
 public string Text, EncodingName;
 public static readonly string[] Names={"Авто","UTF-8","UTF-16 LE","UTF-16 BE","Windows-1251","DOS-866","KOI8-R","Windows-1252","UTF-32 LE","UTF-32 BE"};
 static readonly int[] Codes={0,65001,1200,1201,1251,866,20866,1252,12000,12001};
 static int Guess(byte[] b) {
  foreach(int i in new[]{8,9,1,2,3}){
   byte[] bom=Encoding.GetEncoding(Codes[i]).GetPreamble();
   if(bom.Length>0 && b.Take(bom.Length).SequenceEqual(bom)) return i;
  }
  if(b.Length>=4 && b.Length%2==0){
   int le=0,be=0, n=Math.Min(4096,b.Length/2);
   for(int j=0;j<n;j++){
    if(b[2*j+1]==0 || b[2*j+1]==4) le++;
    if(b[2*j]==0 || b[2*j]==4) be++;
   }
   if(le>n*.65 && be<n*.25)return 2;
   if(be>n*.65 && le<n*.25)return 3;
  }
  try {new UTF8Encoding(false,true).GetCharCount(b);return 1;}
  catch(DecoderFallbackException){return 4;}
 }
 public static Document Read(byte[] b,int index){
  if(index==0)index=Guess(b);
  var enc=Encoding.GetEncoding(Codes[index],EncoderFallback.ExceptionFallback,DecoderFallback.ExceptionFallback);
  var pre=enc.GetPreamble();
  int pos=b.Take(pre.Length).SequenceEqual(pre)?pre.Length:0;
  string text;
  try{text=enc.GetString(b,pos,b.Length-pos);}
  catch(DecoderFallbackException){throw new InvalidDataException("Кодировка не подходит. Выберите другую и откройте TXT снова.");}
  if(text.IndexOf('\0')>=0)throw new InvalidDataException("Обнаружены нулевые символы. Проверьте кодировку и формат TXT.");
  return new Document{Text=Lines(text).Replace("\n","\r\n"),EncodingName=Names[index]};
 }
 public static string Lines(string input){return input.Replace("\r\n","\n").Replace('\r','\n');}
}

internal class Plan {
 public List<string> Rows=new List<string>();
 public int Total,Empty,Repeated;
 public Plan(string input,bool omit,bool distinct){
  var visited=new HashSet<string>(StringComparer.Ordinal);
  using(var reader=new StringReader(input)){
   string line;
   while((line=reader.ReadLine())!=null){
    Total++;
    if(String.IsNullOrWhiteSpace(line)){Empty++;if(omit)continue;}
    else if(!visited.Add(line)){Repeated++;if(distinct)continue;}
    Rows.Add(line);
   }
  }
 }
}

internal class Prefs {
 public bool Pin,Distinct,Skip=true;
 public decimal Delay=2m;
 public int Codepage,Mode;
 readonly string path;
 public Prefs(string folder){path=Path.Combine(folder,"TaskSender.settings.ini");}
 public void Read(){
  if(!File.Exists(path))return;
  foreach(string line in File.ReadAllLines(path)){
   var pair=line.Split('=');if(pair.Length!=2)continue;
   string v=pair[1];decimal d;int i;
   switch(pair[0]){
    case "pin":Pin=v=="1";break;
    case "unique":Distinct=v=="1";break;
    case "skip":Skip=v=="1";break;
    case "delay":if(decimal.TryParse(v,NumberStyles.AllowDecimalPoint,CultureInfo.InvariantCulture,out d)&&d>=0.3m&&d<=3600m) Delay=d;break;
    case "mode":Mode=v=="1"?1:0;break;
    case "encoding":if(int.TryParse(v,out i)&&i>=0&&i<Document.Names.Length)Codepage=i;break;
   }
  }
 }
 public void Save(){
  string temp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
  try{
   File.WriteAllLines(temp,new[]{"pin="+(Pin?1:0),"unique="+(Distinct?1:0),"skip="+(Skip?1:0),
    "delay="+Delay.ToString(CultureInfo.InvariantCulture),"encoding="+Codepage,"mode="+Mode});
   if(File.Exists(path))File.Replace(temp,path,null);else File.Move(temp,path);
  }finally{if(File.Exists(temp))File.Delete(temp);}
 }
}
// Background primitives from the supplied TaskSender-Dark.bat.
public class WinApi {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int l, t, r, b; }
    [StructLayout(LayoutKind.Sequential)] public struct GUITHREADINFO {
        public int cbSize; public int flags; public IntPtr hwndActive; public IntPtr hwndFocus;
        public IntPtr hwndCapture; public IntPtr hwndMenuOwner; public IntPtr hwndMoveSize;
        public IntPtr hwndCaret; public RECT rcCaret;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool GetGUIThreadInfo(uint idThread, ref GUITHREADINFO lpgui);

    // Находит внутри окна то поле, куда сейчас "смотрит" курсор (поле ввода сообщения)
    public static IntPtr FocusOf(IntPtr top) {
        uint pid; uint tid = GetWindowThreadProcessId(top, out pid);
        GUITHREADINFO i = new GUITHREADINFO();
        i.cbSize = Marshal.SizeOf(typeof(GUITHREADINFO));
        if (GetGUIThreadInfo(tid, ref i) && i.hwndFocus != IntPtr.Zero) return i.hwndFocus;
        return top;
    }
    // Отправляет буквы прямо в окно, не трогая клавиатуру пользователя
    public static void TypeText(IntPtr h, string s) {
        foreach (char c in s) PostMessageW(h, 0x0102, (IntPtr)c, (IntPtr)1);
    }
    public static void PressEnter(IntPtr h) {
        PostMessageW(h, 0x0100, (IntPtr)0x0D, (IntPtr)0x001C0001);
        PostMessageW(h, 0x0101, (IntPtr)0x0D, new IntPtr(unchecked((int)0xC01C0001)));
    }
}

internal class WindowRef {
 public IntPtr Handle;
 public uint Pid,ThreadId;
 public string Title,App,Kind;
 public bool SameWindow(WindowRef other){
  return other!=null&&Handle==other.Handle&&Pid==other.Pid&&ThreadId==other.ThreadId&&Kind==other.Kind;
 }
 public override string ToString(){return App+"  —  "+Title;}
}
internal interface ITextDocument {
 string Read();
 void Append(string text,CancellationToken cancel);
}
internal sealed class Target : ITextDocument {
 const int ReadOnly=0x800, Password=0x20, Multiline=4;
 const uint Flags=0x23; // BLOCK | ABORTIFHUNG | ERRORONEXIT
 const int MaxChars=4194304;
 const string Unsupported="Быстрый режим недоступен. ";
 delegate bool Visit(IntPtr h,IntPtr data);
 [DllImport("user32.dll")] static extern bool EnumWindows(Visit proc,IntPtr data);
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h,Visit proc,IntPtr data);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowUnicode(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h,uint which);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder name,int len);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder name,int len);
 [DllImport("user32.dll",EntryPoint="GetWindowLongW")] static extern int WindowStyle(IntPtr h,int index);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",SetLastError=true,ExactSpelling=true)]
 static extern IntPtr Query(IntPtr h,uint msg,IntPtr w,IntPtr l,uint flags,uint timeout,out UIntPtr result);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",SetLastError=true,ExactSpelling=true,CharSet=CharSet.Unicode)]
 static extern IntPtr ReadText(IntPtr h,uint msg,IntPtr w,[Out] StringBuilder buffer,uint flags,uint timeout,out UIntPtr result);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",SetLastError=true,ExactSpelling=true,CharSet=CharSet.Unicode)]
 static extern IntPtr ReplaceSelection(IntPtr h,uint msg,IntPtr w,string text,uint flags,uint timeout,out UIntPtr result);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",SetLastError=true,ExactSpelling=true)]
 static extern IntPtr Selection(IntPtr h,uint msg,out int start,out int end,uint flags,uint timeout,out UIntPtr result);
 static string Caption(IntPtr h){var b=new StringBuilder(1024);GetWindowText(h,b,b.Capacity);return b.ToString();}
 static string ClassName(IntPtr h){var b=new StringBuilder(256);GetClassName(h,b,b.Capacity);return b.ToString();}
 public static List<WindowRef> All(){
  int self=Process.GetCurrentProcess().Id;
  var items=new List<WindowRef>();
  EnumWindows(delegate(IntPtr h,IntPtr ctx){
   uint pid;uint tid=GetWindowThreadProcessId(h,out pid);
   if(pid==0||tid==0||pid==self||!IsWindowVisible(h))return true;
   string title=Caption(h);
   if(String.IsNullOrWhiteSpace(title)||title=="Program Manager")return true;
   try{using(var p=Process.GetProcessById((int)pid))
    items.Add(new WindowRef{Handle=h,Pid=pid,ThreadId=tid,Kind=ClassName(h),App=p.ProcessName,Title=title});}
   catch(ArgumentException){} catch(Win32Exception){} catch(InvalidOperationException){}
   return true;
  },IntPtr.Zero);
  return items.OrderBy(x=>x.App).ThenBy(x=>x.Title).ToList();
 }
 static void VerifyWindow(WindowRef top){
  uint pid;
  if(top==null||top.Handle==IntPtr.Zero||top.ThreadId==0||
     GetWindowThreadProcessId(top.Handle,out pid)!=top.ThreadId||pid!=top.Pid||ClassName(top.Handle)!=top.Kind)
   throw new InvalidOperationException("Выбранное окно закрыто или создано заново. Обновите список и выберите окно.");
  if(!IsWindowVisible(top.Handle))
   throw new InvalidOperationException("Окно скрыто. Разверните его из трея и повторите запуск.");
  if(!IsWindowEnabled(top.Handle))
   throw new InvalidOperationException("Окно временно заблокировано. Закройте диалог в выбранном приложении и повторите запуск.");
 }
 internal static bool Accepted(string name,int style){
  bool edit=name=="EDIT"||name=="RICHEDIT20W"||name=="RICHEDIT50W"||name=="RICHEDITD2DPT"||name=="RICHEDITD2D"||name.StartsWith("WINDOWSFORMS10.EDIT.",StringComparison.Ordinal);
  return edit && (style&(ReadOnly|Password|Multiline))==Multiline;
 }
 static bool Usable(WindowRef top,IntPtr child){
  uint pid;
  return IsWindowVisible(child)&&IsWindowEnabled(child)&&IsWindowUnicode(child)&&GetAncestor(child,2)==top.Handle
   &&GetWindowThreadProcessId(child,out pid)!=0&&pid==top.Pid&&Accepted(ClassName(child).ToUpperInvariant(),WindowStyle(child,-16));
 }
 public static void BackgroundLine(WindowRef top,string line,CancellationToken cancel){
  VerifyWindow(top);
  IntPtr target=WinApi.FocusOf(top.Handle);
  // A single GUI thread may own several unrelated top-level windows.
  // Never send to a sibling window if it happens to have focus.
  if(target!=top.Handle&&GetAncestor(target,2)!=top.Handle)target=top.Handle;
  cancel.ThrowIfCancellationRequested();
  WinApi.TypeText(target,line);
  Thread.Sleep(80);
  VerifyWindow(top);
  if(target!=top.Handle&&GetAncestor(target,2)!=top.Handle)
   throw new InvalidOperationException("Поле ввода закрыто. Проверьте последнюю строку.");
  WinApi.PressEnter(target);
 }
 public static Target Open(WindowRef top){
  VerifyWindow(top);
  var list=new List<IntPtr>();
  EnumChildWindows(top.Handle,delegate(IntPtr h,IntPtr data){
   if(Usable(top,h))list.Add(h);return list.Count<2;
  },IntPtr.Zero);
  if(list.Count==0)throw new InvalidOperationException(Unsupported+"Нет доступного многострочного поля Edit или RichEdit.");
  if(list.Count>1)throw new InvalidOperationException(Unsupported+"Найдено несколько подходящих полей. Оставьте одно.");
  return new Target(top,list[0]);
 }
 readonly WindowRef window;
 readonly IntPtr field;
 readonly uint fieldThread;
 int minimumEnd;
 readonly string kind;
 Target(WindowRef selected,IntPtr editor){
  window=selected;field=editor;kind=ClassName(field);
  uint pid;fieldThread=GetWindowThreadProcessId(field,out pid);
  Validate();
 }
 void Validate(){
  uint pid;
  VerifyWindow(window);
  if(!Usable(window,field)||fieldThread==0||GetWindowThreadProcessId(field,out pid)!=fieldThread||ClassName(field)!=kind)
   throw new InvalidOperationException("Исходное поле больше недоступно. Другое окно не выбрано.");
 }
 static void Check(IntPtr ok){
  if(ok==IntPtr.Zero)throw new InvalidOperationException(Marshal.GetLastWin32Error()==5?
   Unsupported+"Windows отклонила доступ.":Unsupported+"Поле не ответило вовремя. Проверьте текст перед повтором.");
 }
 int Size(){
  UIntPtr value;
  Check(Query(field,14,IntPtr.Zero,IntPtr.Zero,Flags,800,out value));
  if(value.ToUInt64()>MaxChars)throw new InvalidOperationException("Документ слишком велик для проверки. Откройте новый документ.");
  return (int)value.ToUInt64();
 }
 public string Read(){
  Validate();
  int n=Size();
  var result=new StringBuilder(n+2);UIntPtr count;
  Check(ReadText(field,13,(IntPtr)result.Capacity,result,Flags,800,out count));
  if(count.ToUInt64()!=(ulong)result.Length||result.Length>n||Size()!=n||(n>0&&result.Length==0))
   throw new InvalidOperationException("Не удалось проверить содержимое документа. Проверьте выбранное окно.");
  string verified=Document.Lines(result.ToString());
  minimumEnd=verified.Length;
  return verified;
 }
 public void Append(string text,CancellationToken cancel){
  Validate();
  int length=Size();
  if(text.Length>MaxChars-length)throw new InvalidOperationException("Не хватает места для безопасной проверки документа.");
  UIntPtr ret;
  cancel.ThrowIfCancellationRequested();
  Check(Query(field,0xB1,(IntPtr)length,(IntPtr)length,Flags,800,out ret));
  int start,end;
  Check(Selection(field,0xB0,out start,out end,Flags,800,out ret));
  if(start!=end||start<minimumEnd||start>length||Size()!=length)
   throw new InvalidOperationException("Не удалось установить курсор в конец документа.");
  Validate();cancel.ThrowIfCancellationRequested();
  Check(ReplaceSelection(field,0xC2,(IntPtr)1,text,Flags,1000,out ret));
 }
}

internal sealed class Writer {
 readonly ITextDocument doc;
 string expected;
 public Writer(ITextDocument target){doc=target;}
 public void Add(string chunk,CancellationToken cancel){
  cancel.ThrowIfCancellationRequested();
  string before=doc.Read();
  if(expected!=null&&!String.Equals(before,expected,StringComparison.Ordinal))
   throw new InvalidOperationException("Содержимое документа изменилось. Проверьте выбранную вкладку и текст.");
  string prefix=before.Length>0&&!before.EndsWith("\n",StringComparison.Ordinal)?"\n":"";
  string added=prefix+Document.Lines(chunk)+"\n";
  cancel.ThrowIfCancellationRequested();
  doc.Append(added.Replace("\n","\r\n"),cancel);
  expected=before+added;
  if(doc.Read()!=expected)throw new InvalidOperationException("Запись не подтверждена. Проверьте последнюю строку вручную.");
 }
}
internal sealed class FlatAction:Button {
 protected override void OnPaint(PaintEventArgs e){
  if(Enabled){base.OnPaint(e);return;}
  e.Graphics.Clear(Color.FromArgb(36,43,56));
  TextRenderer.DrawText(e.Graphics,Text,Font,ClientRectangle,Color.FromArgb(154,165,184),
   TextFormatFlags.HorizontalCenter|TextFormatFlags.VerticalCenter|TextFormatFlags.SingleLine|TextFormatFlags.NoPrefix);
 }
}
internal class Progress : Control {
 public double Ratio;
 public Progress(){DoubleBuffered=true;}
 protected override void OnPaint(PaintEventArgs e){
  e.Graphics.Clear(Color.FromArgb(49,60,78));
  using(var b=new SolidBrush(Color.FromArgb(63,205,172)))
    e.Graphics.FillRectangle(b,0,0,(int)(Width*Ratio),Height);
 }
}

internal class Main : Form {
 static Color Bg=Color.FromArgb(20,24,32), Hue=Color.FromArgb(53,99,215), Soft=Color.FromArgb(40,49,65),
  Ink=Color.FromArgb(238,242,251), Muted=Color.FromArgb(178,192,212), Area=Color.FromArgb(30,37,49),
  Green=Color.FromArgb(102,222,193), Alert=Color.FromArgb(255,169,166);
 readonly Panel canvas=new Panel();
 readonly ToolTip help=new ToolTip{AutoPopDelay=9000};
 readonly Prefs prefs;
 readonly Timer debounce=new Timer{Interval=180};
 readonly List<string> errors=new List<string>();
 readonly Progress progress=new Progress();
 readonly NotifyIcon icon=new NotifyIcon();
 readonly bool windows=Environment.OSVersion.Platform==PlatformID.Win32NT;
 Label title,dot,appLabel,fileLabel,filename,statistics,intervalLabel,modeLabel,signal,counter;
 Button tray,refresh,browse,save,log,start,stop,pause;
 ComboBox targets,enc,mode;
 CheckBox pin,skip,unique;
 TextBox editor,journal;
 NumericUpDown seconds;
 string path="",codec="";
 int previousEncoding;
 bool dirty,internalChange,filling,active,waiting,hotkey,closing,initialized,showLog;
 float scale;
 Plan plan;
 CancellationTokenSource cancel;
 readonly ManualResetEventSlim gate=new ManualResetEventSlim(true);
 int done,total;
 string hotHint="";
 [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h,int id,uint mod,uint key);
 [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h,int id);
 const int KeyId=1541;
 int Px(int n){return (int)Math.Round(n*scale);}
 Font StyleFont(int n,bool bold){return new Font("Segoe UI",n*scale,bold?FontStyle.Bold:FontStyle.Regular,GraphicsUnit.Pixel);}
 T Put<T>(T c,string tip) where T:Control{
  canvas.Controls.Add(c);
  if(!String.IsNullOrEmpty(tip))help.SetToolTip(c,tip);
  return c;
 }
 Label LabelOf(string t,Color color,int size,bool bold){
  return Put(new Label{AutoSize=false,AutoEllipsis=true,TextAlign=ContentAlignment.MiddleLeft,Font=StyleFont(size,bold),Text=t,ForeColor=color,UseMnemonic=false},null);
 }
 Button Btn(string t,Color bg,string tip,Action action){
  var c=Put(new FlatAction{FlatStyle=FlatStyle.Flat,BackColor=bg,ForeColor=Ink,UseVisualStyleBackColor=false,
    AutoEllipsis=true,Cursor=Cursors.Hand,Text=t,UseMnemonic=false,TabStop=true},tip);
  c.FlatAppearance.BorderSize=0;
  c.FlatAppearance.MouseOverBackColor=ControlPaint.Light(bg,.13f);
  c.Click+=delegate{action();};return c;
 }
 CheckBox Tick(string t,bool value,string tip){
  return Put(new CheckBox{FlatStyle=FlatStyle.Flat,ForeColor=Ink,BackColor=Bg,Text=t,Checked=value,AutoSize=false,UseMnemonic=false},tip);
 }
 ComboBox ListOf(string tip){
  var c=Put(new ComboBox{DropDownStyle=ComboBoxStyle.DropDownList,FlatStyle=FlatStyle.Flat,IntegralHeight=true,
   MaxDropDownItems=10,DrawMode=DrawMode.OwnerDrawFixed,ItemHeight=Px(25),BackColor=Soft,ForeColor=Ink},tip);
  c.DrawItem+=delegate(object sender,DrawItemEventArgs e){
   bool sel=(e.State&DrawItemState.Selected)!=0&&(e.State&DrawItemState.ComboBoxEdit)==0;
   using(var b=new SolidBrush(sel?Hue:Soft))e.Graphics.FillRectangle(b,e.Bounds);
   var r=e.Bounds;r.Inflate(-Px(5),0);
   string val=e.Index>=0&&e.Index<c.Items.Count?c.Items[e.Index].ToString():"Выберите окно…";
   TextRenderer.DrawText(e.Graphics,val,c.Font,r,Ink,TextFormatFlags.NoPrefix|TextFormatFlags.EndEllipsis|TextFormatFlags.SingleLine|TextFormatFlags.VerticalCenter);
  };
  return c;
 }
 TextBox Box(){
  return Put(new TextBox{Multiline=true,AcceptsReturn=true,MaxLength=0,ScrollBars=ScrollBars.Vertical,
    WordWrap=true,BorderStyle=BorderStyle.FixedSingle,BackColor=Area,ForeColor=Ink,Font=StyleFont(15,false)},null);
 }
 public Main(string dir){
  AutoScaleMode=AutoScaleMode.None;
  using(var g=CreateGraphics()) scale=Math.Max(1f,g.DpiX/96f);
  Font=StyleFont(14,false);Text="TaskSender Dark";BackColor=Bg;ForeColor=Ink;KeyPreview=true;
  AutoScroll=true;StartPosition=FormStartPosition.CenterScreen;
  var screen=Screen.FromControl(this).WorkingArea;
  MinimumSize=new Size(Math.Min(Px(440),screen.Width),Math.Min(Px(420),screen.Height));
  ClientSize=new Size(Math.Min(Px(668),screen.Width-Px(28)),Math.Min(Px(686),screen.Height-Px(54)));
  canvas.BackColor=Bg;Controls.Add(canvas);
  prefs=new Prefs(dir);
  string issue=null;
  try{prefs.Read();}catch(Exception e){issue=e.Message;}
  dot=LabelOf("",Green,21,true);
  dot.Paint+=delegate(object sender,PaintEventArgs e){
   using(var brush=new SolidBrush(Green)){
    for(int k=0;k<3;k++) e.Graphics.FillRectangle(brush,Px(1),Px(8+7*k),Px(20-k*4),Px(4));
   }
  };
  title=LabelOf("TaskSender",Ink,23,true);
  pin=Tick("Поверх окон",prefs.Pin,"Закрепить окно поверх остальных");
  TopMost=pin.Checked;
  pin.CheckedChanged+=delegate{TopMost=pin.Checked;Store();};
  tray=Btn("В трей",Soft,"Вернуть окно можно двойным щелчком по значку",HideToTray);
  appLabel=LabelOf("Окно для отправки",Muted,13,true);
  targets=ListOf("Выберите окно. Для фоновой отправки щёлкните в нужном поле ввода.");
  targets.SelectionChangeCommitted+=delegate{
   help.SetToolTip(targets,targets.Text);SetStatus(mode.SelectedIndex==0?"Щёлкните в поле ввода выбранного окна. После каждой строки — Enter.":"Текст будет добавлен в конец документа.",false);
  };
  refresh=Btn("Обновить",Soft,"Перечитать список открытых окон",RefreshWindows);
  fileLabel=LabelOf("Текстовый файл",Muted,13,true);
  filename=LabelOf("Перетащите TXT сюда",Muted,14,false);filename.BackColor=Area;filename.Padding=new Padding(Px(8),0,0,0);
  filename.Cursor=Cursors.Hand;filename.Click+=delegate{Browse();};
  enc=ListOf("Кодировка TXT. При изменении файл будет прочитан заново.");
  enc.Items.AddRange(Document.Names);enc.SelectedIndex=previousEncoding=prefs.Codepage;
  enc.SelectionChangeCommitted+=delegate{ChangeCodepage();};
  browse=Btn("Выбрать TXT",Soft,"Открыть текстовый файл  •  Ctrl+O",Browse);
  statistics=LabelOf("Строк 0",Muted,13,false);
  save=Btn("Сохранить как…",Soft,"Сохранить текст редактора в UTF-8  •  Ctrl+Shift+S",SaveText);
  editor=Box();editor.TextChanged+=delegate{
   if(internalChange)return;
   dirty=true;UpdateFile();debounce.Stop();debounce.Start();
  };
  journal=Box();journal.ReadOnly=true;journal.Visible=false;journal.ForeColor=Alert;
  skip=Tick("Без пустых строк",prefs.Skip,"Пропустить пустые и пробельные строки");
  unique=Tick("Без повторов",prefs.Distinct,"Оставить первое вхождение каждой непустой строки. Регистр важен.");
  skip.CheckedChanged+=delegate{Recount();Store();};unique.CheckedChanged+=delegate{Recount();Store();};
  log=Btn("Журнал (0)",Soft,"Ошибки текущего сеанса без текста документа",ToggleLog);
  modeLabel=LabelOf("Режим отправки",Muted,13,true);
  mode=ListOf("Фоновый отправляет каждую строку и Enter без переключения окна. Быстрый добавляет блок текста в редактор Edit или RichEdit.");
  mode.Items.AddRange(new string[]{"Фоновый · строка + Enter","Быстрый · одним блоком"});mode.SelectedIndex=prefs.Mode;
  intervalLabel=LabelOf("Интервал, сек",Muted,13,true);
  seconds=Put(new NumericUpDown{Minimum=.3m,Maximum=3600m,Increment=.5m,DecimalPlaces=1,Value=prefs.Delay,
   BackColor=Soft,ForeColor=Ink,BorderStyle=BorderStyle.FixedSingle,Font=StyleFont(16,false)},"Пауза после Enter перед следующей строкой");
  seconds.ValueChanged+=delegate{Store();};
  mode.SelectedIndexChanged+=delegate{seconds.Enabled=mode.SelectedIndex==0;Store();SetStatus(mode.SelectedIndex==0?
    "Старт через 3 секунды. После каждой строки — Enter.":"Через 3 секунды все строки будут добавлены одним блоком.",false);};
  counter=LabelOf("0 / 0",Green,14,true);counter.TextAlign=ContentAlignment.MiddleRight;
  Put(progress,null);
  signal=LabelOf("",Muted,13,false);
  start=Btn("Старт",Hue,"Начать отправку в выбранное окно через 3 секунды",BeginRun);
  start.Font=StyleFont(15,true);
  pause=Btn("Пауза",Soft,"Приостановить или продолжить",TogglePause);
  stop=Btn("Стоп",Color.FromArgb(162,52,75),"Остановить отправку  •  Ctrl+Alt+S",StopRun);
  AllowDrop=true;editor.AllowDrop=true;filename.AllowDrop=true;
  foreach(Control c in new Control[]{this,editor,filename}){
   c.DragEnter+=delegate(object o,DragEventArgs e){e.Effect=!active&&e.Data.GetDataPresent(DataFormats.FileDrop)?DragDropEffects.Copy:DragDropEffects.None;};
   c.DragDrop+=delegate(object o,DragEventArgs e){
    if(active)return;var files=e.Data.GetData(DataFormats.FileDrop) as string[];
    if(files==null||files.Length!=1){Problem("Перетащите один TXT-файл.");return;}
    LoadFile(files[0],enc.SelectedIndex);
   };
  }
  debounce.Tick+=delegate{Recount();};
  SetStatus("Выберите окно и откройте TXT или введите текст в редактор.",false);
  initialized=true;
  Arrange();EnableInputs();Recount();
  if(issue!=null)Problem("Настройки не прочитаны. "+issue);
 }
 void Place(Control c,int x,int y,int w,int h){
  c.SetBounds(Px(x),Px(y),Px(w),Px(h));
 }
 void Arrange(){
  if(!initialized)return;
  int minHeight=584,minWidth=564;
  int client=(int)(ClientSize.Width/scale);
  int height=(int)(ClientSize.Height/scale);
  if(height<minHeight)client-=20;
  if(client<minWidth)height-=20;
  int width=Math.Max(minWidth,client), h=Math.Max(minHeight,height);
  int w=width-40, bottom=h-205;
  canvas.SuspendLayout();
  canvas.Size=new Size(Px(width),Px(h));
  Place(dot,20,11,26,34);Place(title,48,10,205,36);
  Place(pin,width-238,13,125,32);Place(tray,width-104,13,84,31);
  Place(appLabel,20,56,w,20);Place(targets,20,80,w-131,33);Place(refresh,width-141,80,121,33);
  targets.DropDownWidth=Math.Max(targets.Width,Math.Min(Px(790),Screen.FromControl(this).WorkingArea.Width-Px(40)));
  Place(fileLabel,20,123,w,20);
  Place(filename,20,147,w-297,33);Place(enc,width-306,147,155,33);Place(browse,width-141,147,121,33);
  Place(statistics,20,192,w-152,30);Place(save,width-164,192,144,30);
  Place(editor,20,231,w,bottom-240);Place(journal,20,231,w,bottom-240);
  Place(skip,20,bottom,167,30);Place(unique,190,bottom,144,30);Place(log,width-164,bottom,144,30);
  int ww=Math.Min(w-250,365);
  Place(modeLabel,20,bottom+38,ww,21);Place(mode,20,bottom+62,ww,34);
  Place(intervalLabel,34+ww,bottom+38,127,21);Place(seconds,34+ww,bottom+65,110,32);
  Place(counter,150+ww,bottom+60,w-ww-130,34);
  Place(progress,20,h-99,w,6);Place(signal,20,h-89,w,29);
  int third=(w-20)/3;
  Place(start,20,h-56,third,39);Place(pause,30+third,h-56,third,39);Place(stop,40+2*third,h-56,w-20-2*third,39);
  canvas.ResumeLayout(false);
 }
 protected override void OnResize(EventArgs e){
  base.OnResize(e);
  if(initialized&&WindowState!=FormWindowState.Minimized)Arrange();
 }
 protected override void OnShown(EventArgs e){
  base.OnShown(e);
  if(!windows)return;
  icon.Icon=SystemIcons.Application;icon.Text="TaskSender Dark";
  icon.DoubleClick+=delegate{Restore();};
  var menu=new ContextMenuStrip();
  menu.Items.Add("Развернуть",null,delegate{Restore();});
  menu.Items.Add("Стоп",null,delegate{StopRun();});
  menu.Items.Add("Выход",null,delegate{Close();});
  icon.ContextMenuStrip=menu;
  RefreshWindows();
 }
 void HideToTray(){
  if(!windows)return;
  try{icon.Visible=true;Hide();}
  catch(Exception e){Show();Problem("Не удалось свернуть окно. "+e.Message);}
 }
 void Restore(){Show();WindowState=FormWindowState.Normal;Activate();if(!active)icon.Visible=false;}
 void Store(){
  if(!initialized)return;
  prefs.Mode=mode.SelectedIndex;prefs.Delay=seconds.Value;prefs.Pin=pin.Checked;prefs.Distinct=unique.Checked;prefs.Skip=skip.Checked;prefs.Codepage=enc.SelectedIndex;
  try{prefs.Save();}catch(Exception e){Problem("Не удалось сохранить настройки. "+e.Message);}
 }
 void RefreshWindows(){
  if(active||filling)return;
  filling=true;
  try{
   var old=targets.SelectedItem as WindowRef;
   var all=Target.All();
   targets.BeginUpdate();
   try{
    targets.Items.Clear();
    foreach(var item in all)targets.Items.Add(item);
    targets.SelectedIndex=old==null?-1:all.FindIndex(old.SameWindow);
   }finally{targets.EndUpdate();}
   if(targets.SelectedIndex<0)help.SetToolTip(targets,"Выберите окно для отправки");
   if(all.Count==0)SetStatus("Откройте нужное окно и нажмите «Обновить».",false);
   else if(old!=null&&targets.SelectedIndex<0)SetStatus("Выбранное окно изменилось. Выберите его заново.",false);
  }catch(Exception e){Problem("Ошибка списка окон. "+e.Message);}
  finally{filling=false;}
 }
 void UpdateFile(){
  filename.Text=(dirty?"●  ":"")+(path!=""?Path.GetFileName(path):dirty?"Текст из редактора":"Перетащите TXT сюда");
  filename.ForeColor=(dirty||path!="")?Ink:Muted;
  help.SetToolTip(filename,path==""?"Нажмите для выбора TXT":path);
 }
 void Recount(){
  debounce.Stop();
  if(active)return;
  plan=new Plan(editor.Text,skip.Checked,unique.Checked);
  statistics.Text=String.Format("Строк {0}   ·   Пустых {1}   ·   Повторов {2}{3}",plan.Total,plan.Empty,plan.Repeated,codec.Length==0?"":"   ·   "+codec);
  help.SetToolTip(statistics,statistics.Text);
  total=plan.Rows.Count;UpdateCounter(0);
 }
 void UpdateCounter(int current){
  done=current;
  counter.Text=done+" / "+total;
  help.SetToolTip(counter,"Обработано "+done+" из "+total+" строк");
  progress.Ratio=total==0?0:(double)done/total;
  progress.Invalidate();
 }
 void SetStatus(string text,bool issue){
  signal.Text=text;signal.ForeColor=issue?Alert:Muted;
  help.SetToolTip(signal,text);
 }
 void Problem(string text){
  SetStatus(text,true);
  errors.Insert(0,DateTime.Now.ToString("HH:mm:ss")+"   "+text);
  if(errors.Count>100)errors.RemoveAt(errors.Count-1);
  log.Text=showLog?"К тексту":"Журнал ("+errors.Count+")";
  journal.Text=String.Join("\r\n\r\n",errors.ToArray());
  journal.SelectionStart=0;journal.ScrollToCaret();
 }
 void ToggleLog(){
  bool show=showLog=!showLog;
  if(show&&errors.Count==0)journal.Text="Ошибок за этот сеанс нет.";
  editor.Visible=!show;journal.Visible=show;
  log.Text=show?"К тексту":"Журнал ("+errors.Count+")";
  save.Enabled=!show&&!active;
  start.Enabled=!show&&!active;
 }
 bool Discard(){
  return !dirty||MessageBox.Show(this,"В редакторе есть несохранённый текст. Продолжить без сохранения?",
    "TaskSender",MessageBoxButtons.YesNo,MessageBoxIcon.Warning,MessageBoxDefaultButton.Button2)==DialogResult.Yes;
 }
 void Browse(){
  if(active)return;
  using(var dlg=new OpenFileDialog{Title="Открыть текстовый файл",Filter="Текстовые файлы (*.txt)|*.txt",CheckFileExists=true,RestoreDirectory=true})
   if(dlg.ShowDialog(this)==DialogResult.OK)LoadFile(dlg.FileName,enc.SelectedIndex);
 }
 bool LoadFile(string file,int code){
  if(active)return false;
  try{
   if(!file.EndsWith(".txt",StringComparison.OrdinalIgnoreCase))throw new InvalidDataException("Выберите файл с расширением .txt.");
   var doc=Document.Read(File.ReadAllBytes(file),code);
   if(!Discard())return false;
   if(showLog)ToggleLog();
   internalChange=true;
   try{editor.Text=doc.Text;editor.ClearUndo();editor.Select(0,0);editor.ScrollToCaret();}finally{internalChange=false;}
   path=file;codec=doc.EncodingName;dirty=false;
   UpdateFile();Recount();
   SetStatus(total>0?"Проверьте текст и выберите окно для отправки.":"В файле нет подходящих строк.",false);
   return true;
  }catch(Exception e){Problem("TXT не загружен. "+e.Message);return false;}
 }
 void ChangeCodepage(){
  if(path!=""&&!LoadFile(path,enc.SelectedIndex)){enc.SelectedIndex=previousEncoding;return;}
  previousEncoding=enc.SelectedIndex;Store();
 }
 void SaveText(){
  if(active||showLog)return;
  using(var d=new SaveFileDialog{Title="Сохранить текст редактора",DefaultExt="txt",Filter="Текстовый файл|*.txt",RestoreDirectory=true,
   FileName=path.Length>0?Path.GetFileNameWithoutExtension(path)+"-edit.txt":"TaskSender.txt",OverwritePrompt=true}){
   if(d.ShowDialog(this)!=DialogResult.OK)return;
   try{
    File.WriteAllText(d.FileName,editor.Text,new UTF8Encoding(true,true));
    dirty=false;path=d.FileName;codec="UTF-8";previousEncoding=enc.SelectedIndex=0;
    UpdateFile();Recount();SetStatus("Текст сохранён в UTF-8.",false);
   }catch(Exception e){Problem("Сохранение не удалось. "+e.Message);}
  }
 }
 void EnableInputs(){
  foreach(Control c in new Control[]{targets,refresh,browse,filename,enc,mode,skip,unique})c.Enabled=!active;
  editor.ReadOnly=active;editor.BackColor=Area;
  save.Enabled=start.Enabled=!active&&!showLog;
  seconds.Enabled=!active&&mode.SelectedIndex==0;
  stop.Enabled=active;pause.Enabled=active&&mode.SelectedIndex==0;
  pause.Text=waiting?"Продолжить":"Пауза";
 }
 protected override bool ProcessCmdKey(ref Message msg,Keys key){
  if(key==Keys.Escape&&active){StopRun();return true;}
  if(key==(Keys.Control|Keys.O)){Browse();return true;}
  if(key==(Keys.Control|Keys.Shift|Keys.S)){SaveText();return true;}
  if(key==(Keys.Control|Keys.A)&&editor.Focused){editor.SelectAll();return true;}
  return base.ProcessCmdKey(ref msg,key);
 }
 protected override void WndProc(ref Message msg){
  if(msg.Msg==0x312&&msg.WParam==(IntPtr)KeyId){StopRun();return;}
  base.WndProc(ref msg);
 }
 const int DelayBeforeStart=3000;
 int countdown;
 void ShowCountdown(int left){
  countdown=left;
  if(waiting||cancel.IsCancellationRequested)return;
  SetStatus((left>0?"Старт через "+left+" с.  ":"Проверка окна.  ")+hotHint,false);
 }
 void BeginRun(){
  if(active||showLog)return;
  Recount();
  var target=targets.SelectedItem as WindowRef;
  if(target==null){Problem("Сначала выберите окно для отправки.");targets.Focus();return;}
  if(total==0){Problem("Введите текст или добавьте непустой TXT.");return;}
  bool batch=mode.SelectedIndex==1;
  int interval=(int)(seconds.Value*1000m);
  var rows=plan.Rows.ToArray();
  if(batch)rows=new[]{String.Join("\n",rows)};
  cancel=new CancellationTokenSource();
  active=true;waiting=false;gate.Set();
  EnableInputs();
  hotkey=windows&&RegisterHotKey(Handle,KeyId,0x4003,0x53);
  hotHint=hotkey?"Стоп — Ctrl+Alt+S":"Ctrl+Alt+S занято. Стоп — Esc в TaskSender";
  if(!hotkey)Problem(hotHint);
  ShowCountdown(DelayBeforeStart/1000);
  if(windows)icon.Visible=true;
  var token=cancel.Token;
  var worker=new BackgroundWorker();
  worker.DoWork+=delegate(object obj,DoWorkEventArgs args){
   // Never resolve the destination from the foreground window.
   var clock=Stopwatch.StartNew();
   int shown=DelayBeforeStart/1000;
   while(clock.ElapsedMilliseconds<DelayBeforeStart){
    if(!gate.IsSet){clock.Stop();gate.Wait(token);clock.Start();}
    token.ThrowIfCancellationRequested();
    int left=Math.Max(0,DelayBeforeStart-(int)clock.ElapsedMilliseconds);
    int number=(left+999)/1000;
    if(number!=shown){
     shown=number;
     BeginInvoke(new Action(delegate{if(active&&cancel!=null&&cancel.Token==token)ShowCountdown(number);}));
    }
    if(token.WaitHandle.WaitOne(Math.Min(left,40)))token.ThrowIfCancellationRequested();
   }
   gate.Wait(token);token.ThrowIfCancellationRequested();
   BeginInvoke(new Action(delegate{if(active&&cancel!=null&&cancel.Token==token)ShowCountdown(0);}));
   // Only the block editor mode requires a readable multiline Edit/RichEdit.
   Writer writer=batch?new Writer(Target.Open(target)):null;
   for(int i=0;i<rows.Length;i++){
    gate.Wait(token);token.ThrowIfCancellationRequested();
    if(batch)writer.Add(rows[i],token);
    else Target.BackgroundLine(target,rows[i],token);
    int completed=batch?total:i+1;
    BeginInvoke(new Action(delegate{
     UpdateCounter(completed);
     if(!waiting&&!token.IsCancellationRequested)
      SetStatus((batch?"Записано и проверено ":"Обработано ")+done+" из "+total+".  "+hotHint,false);
    }));
    if(i<rows.Length-1){
     var remaining=interval;
     while(remaining>0){
      gate.Wait(token);token.ThrowIfCancellationRequested();
      int step=Math.Min(remaining,50);
      if(token.WaitHandle.WaitOne(step))token.ThrowIfCancellationRequested();
      remaining-=step;
     }
    }
   }
  };
  worker.RunWorkerCompleted+=delegate(object obj,RunWorkerCompletedEventArgs e){
   // Finish on the UI queue, after all posted progress and stop events.
   BeginInvoke(new Action(delegate{
   bool stopped=token.IsCancellationRequested;
   if(hotkey){UnregisterHotKey(Handle,KeyId);hotkey=false;}
   cancel.Dispose();cancel=null;active=waiting=false;gate.Set();EnableInputs();worker.Dispose();
   string result;
   bool failure=e.Error!=null&&!(e.Error is OperationCanceledException);
   if(failure){
    result=e.Error.Message;Problem(result);
   }else if(stopped&&done<total){
    result="Остановлено. Обработано строк "+done+" из "+total+".";SetStatus(result,false);
   }else{
    UpdateCounter(total);
    result=batch?"Готово. Записано и проверено строк "+total+".":
      "Обработано строк "+total+". Подтверждение доставки недоступно.";
    SetStatus(result,false);
   }
   if(closing){Close();return;}
   if(windows&&icon.Visible){
    if(!Visible||WindowState==FormWindowState.Minimized||Form.ActiveForm!=this)
     icon.ShowBalloonTip(3500,"TaskSender",result,failure?ToolTipIcon.Warning:ToolTipIcon.Info);
    else icon.Visible=false;
   }
   if(failure&&Visible&&WindowState!=FormWindowState.Minimized)
     MessageBox.Show(this,result,"TaskSender",MessageBoxButtons.OK,MessageBoxIcon.Warning);
   }));
  };
  worker.RunWorkerAsync();
 }
 void StopRun(){
  if(!active)return;
  cancel.Cancel();gate.Set();pause.Enabled=false;stop.Enabled=false;
  SetStatus("Завершение текущей операции…",false);
 }
 void TogglePause(){
  if(!active||cancel.IsCancellationRequested)return;
  waiting=!waiting;
  if(waiting)gate.Reset();else gate.Set();
  pause.Text=waiting?"Продолжить":"Пауза";
  if(!waiting&&countdown>0)ShowCountdown(countdown);
  else SetStatus((waiting?"Пауза. ":"Отправка. ")+hotHint,false);
 }
 protected override void OnFormClosing(FormClosingEventArgs e){
  if(active){e.Cancel=true;closing=true;StopRun();return;}
  if(dirty&&!Visible)Restore();
  if(!Discard()){closing=false;e.Cancel=true;return;}
  if(hotkey)UnregisterHotKey(Handle,KeyId);
  icon.Visible=false;icon.Dispose();debounce.Dispose();help.Dispose();gate.Dispose();
  base.OnFormClosing(e);
 }
}
}
