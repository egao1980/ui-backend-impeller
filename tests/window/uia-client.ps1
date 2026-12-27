#!/usr/bin/env pwsh
# The UI Automation client of the window's tests: a second process that reads one
# window of the test process through Windows' own UI Automation.
#
#   pwsh -NoProfile -MTA -File tests/window/uia-client.ps1
#
# It reads commands from standard input, one a line, fields between tabs, and
# answers each with one line, a Lisp form: (:ok VALUE) or (:error "WHAT").
#
# "attach HWND PID" comes first. It refuses a window that is not the process
# PID's, and every later command starts from that window's element: never from
# the desktop's root, never from the element with the focus, and it registers no
# handler. Other windows of the desktop hold private text.
#
# It can take the focus of its desktop, so it runs on a private one only and refuses
# to start on any other (cl-stack-accesskit/desktop makes them). UI Automation brings
# the window of an element to the front before Invoke, Expand, SetValue and the like, a
# hidden one too. This COM client turns that off with AutoSetFocus, which .NET's client
# cannot, and "attach" fails when it is not off. That is not enough: the focus was once
# taken with it off, and the cause is not known. There is no command for
# IUIAutomationElement::SetFocus, which always asks for the focus.
$ErrorActionPreference = "Stop"
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
Add-Type -TypeDefinition @'
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;

// Only the methods up to the last one used are declared; X.. hold a place in the table.
[ComImport, Guid("34723AFF-0C9D-49D0-9896-7AB52DF8CD8A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAutomation2 {
  void X00(); void X01(); void X02();
  IElement ElementFromHandle(IntPtr hwnd);
  void X04(); void X05(); void X06(); void X07(); void X08(); void X09(); void X10(); void X11(); void X12();
  IWalker RawViewWalker();
  void X14(); void X15(); void X16(); void X17(); void X18(); void X19(); void X20(); void X21(); void X22(); void X23();
  void X24(); void X25(); void X26(); void X27(); void X28(); void X29(); void X30(); void X31(); void X32(); void X33();
  void X34(); void X35(); void X36(); void X37(); void X38(); void X39(); void X40(); void X41(); void X42(); void X43();
  void X44(); void X45(); void X46(); void X47(); void X48(); void X49(); void X50(); void X51(); void X52(); void X53(); void X54();
  int GetAutoSetFocus();
  void PutAutoSetFocus(int on);
}
[ComImport, Guid("D22108AA-8AC5-49A5-837B-37BBB3D7591E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IElement {
  void X0SetFocus(); void X1(); void X2(); void X3(); void X4(); void X5(); void X6();
  [return: MarshalAs(UnmanagedType.Struct)] object GetCurrentPropertyValue(int property);
  void X8(); void X9(); void X10(); void X11(); void X12();
  [return: MarshalAs(UnmanagedType.IUnknown)] object GetCurrentPattern(int pattern);
}
[ComImport, Guid("4042C624-389C-4AFC-A630-9DF854A541FC"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IWalker { void X0(); IElement FirstChild(IElement e); void X2(); IElement NextSibling(IElement e); }
[ComImport, Guid("FB377FBE-8EA6-46D5-9C73-6499642D3059"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IInvoke { void Invoke(); }
[ComImport, Guid("B488300F-D015-4F19-9C29-BB595E3645EF"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IScrollItem { void ScrollIntoView(); }
[ComImport, Guid("619BE086-1F4E-4EE4-BAFA-210128738730"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IExpandCollapse { void Expand(); void Collapse(); }
[ComImport, Guid("59213F4F-7346-49E5-B120-80555987A148"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IRangeValue { void SetValue(double value); }
[ComImport, Guid("A94CD8B1-0844-4CD6-9D2D-640537AB39E9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IValue { void SetValue([MarshalAs(UnmanagedType.BStr)] string value); }
[ComImport, Guid("94CF8058-9B8D-4AB9-8BFD-4CD0A33C8C70"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IToggle { void Toggle(); }
[ComImport, Guid("A8EFA66A-0FDA-421A-9194-38021F3578EA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISelectionItem { void Select(); }
[ComImport, Guid("32EBA289-3583-42C9-9C59-3B6D9A1E9B6A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IText { void X0(); void X1(); IRanges GetSelection(); void X3(); IRange DocumentRange(); }
[ComImport, Guid("CE4AE76A-E717-4C98-81EA-47371D028EB6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IRanges { int Length(); IRange Get(int index); }
[ComImport, Guid("A543CC6A-F4AE-494B-8239-C814481187A8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IRange {
  IRange Clone(); void X1(); void X2();
  void ExpandToEnclosingUnit(int unit);
  void X4(); void X5(); void X6(); void X7(); void X8();
  [return: MarshalAs(UnmanagedType.BStr)] string GetText(int max);
  int Move(int unit, int count);
  int MoveEndpointByUnit(int endpoint, int unit, int count);
  void MoveEndpointByRange(int endpoint, IRange other, int otherEndpoint);
  void Select(); void X14(); void X15();
  void ScrollIntoView(int top);
}

public static class Client {
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);

  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(uint thread);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern bool GetUserObjectInformationW(IntPtr handle, int index, System.Text.StringBuilder text, int size, out int needed);

  // The desktops cl-stack-accesskit/desktop makes are called so.
  static void RequirePrivateDesktop() {
    var name = new System.Text.StringBuilder(256);
    if (GetUserObjectInformationW(GetThreadDesktop(GetCurrentThreadId()), 2, name, 512, out _)
        && name.ToString().StartsWith("cl-stack-accesskit-", StringComparison.Ordinal)) return;
    Console.Error.WriteLine("refused: this client runs on a private desktop only, and this one is \"" + name + "\"");
    Environment.Exit(3);
  }

  static readonly string[] Kinds = ("Button Calendar CheckBox ComboBox Edit Hyperlink Image ListItem List Menu MenuBar MenuItem ProgressBar " +
    "RadioButton ScrollBar Slider Spinner StatusBar Tab TabItem Text ToolBar ToolTip Tree TreeItem Custom Group Thumb DataGrid DataItem " +
    "Document SplitButton Window Pane Header HeaderItem Table TitleBar Separator SemanticZoom AppBar").Split(' ');
  static readonly Dictionary<string, int> Properties = new Dictionary<string, int> {
    {"BoundingRectangle", 30001}, {"Name", 30005}, {"HasKeyboardFocus", 30008}, {"IsKeyboardFocusable", 30009}, {"IsEnabled", 30010},
    {"HelpText", 30013}, {"IsPassword", 30019}, {"Value", 30045}, {"ValueIsReadOnly", 30046}, {"RangeValue", 30047}, {"Minimum", 30049},
    {"Maximum", 30050}, {"ExpandCollapseState", 30070}, {"IsSelected", 30079}, {"ToggleState", 30086} };
  static readonly SortedDictionary<string, int> Patterns = new SortedDictionary<string, int>(StringComparer.Ordinal) {
    {"Invoke", 10000}, {"Selection", 10001}, {"Value", 10002}, {"RangeValue", 10003}, {"ExpandCollapse", 10005}, {"SelectionItem", 10010},
    {"Text", 10014}, {"Toggle", 10015}, {"ScrollItem", 10017} };
  const int Start = 0, End = 1, Character = 0;

  static IAutomation2 automation;
  static IWalker walker;
  static IElement root;
  static Dictionary<string, IElement> vars = new Dictionary<string, IElement>();

  static string Form(object value) {
    if (value == null) return "nil";
    if (value is bool b) return b ? "t" : "nil";
    if (value is string s) return "\"" + s.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
    if (value is double d) return double.IsFinite(d) ? d.ToString("0.0###############", CultureInfo.InvariantCulture) + "d0" : "\"" + d + "\"";
    if (value is IEnumerable list) { var parts = new List<string>(); foreach (var one in list) parts.Add(Form(one)); return "(" + string.Join(" ", parts) + ")"; }
    if (value is IFormattable f) return f.ToString(null, CultureInfo.InvariantCulture);
    return "\"" + value.GetType().Name + "\"";
  }

  static string Kind(IElement e) { int kind = (int)e.GetCurrentPropertyValue(30003) - 50000; return kind >= 0 && kind < Kinds.Length ? Kinds[kind] : "" + kind; }
  static string Name(IElement e) => e.GetCurrentPropertyValue(30005) as string ?? "";
  static IEnumerable<IElement> Children(IElement e) { for (var c = walker.FirstChild(e); c != null; c = walker.NextSibling(c)) yield return c; }

  // (KIND NAME CHILD...) of an element in the raw view.
  static object Dump(IElement e) {
    var parts = new List<object> { Kind(e), Name(e) };
    foreach (var child in Children(e)) parts.Add(Dump(child));
    return parts;
  }
  // The first element of KIND, and with NAME when it is not "*", in the order of the tree.
  static IElement Find(IElement e, string kind, string name) {
    if (Kind(e) == kind && (name == "*" || Name(e) == name)) return e;
    foreach (var child in Children(e)) { var found = Find(child, kind, name); if (found != null) return found; }
    return null;
  }
  static void AddTexts(object value, List<object> texts) {
    if (value is string s) texts.Add(s);
    else if (value is IEnumerable list) foreach (var one in list) AddTexts(one, texts);
    else if (value is double || value is int) texts.Add(((IFormattable)value).ToString(null, CultureInfo.InvariantCulture));
  }
  // Every text and number of an element and what is below it: all properties of all
  // patterns UI Automation has, the text of its document and its selection.
  static void Texts(IElement e, List<object> texts) {
    for (int property = 30000; property < 30170; property++) {
      object value = null;
      try { value = e.GetCurrentPropertyValue(property); } catch (ArgumentException) { }
      AddTexts(value, texts);
    }
    if (e.GetCurrentPattern(Patterns["Text"]) is IText text) {
      texts.Add(text.DocumentRange().GetText(-1));
      var ranges = text.GetSelection();
      for (int i = 0; i < ranges.Length(); i++) texts.Add(ranges.Get(i).GetText(-1));
    }
    foreach (var child in Children(e)) Texts(child, texts);
  }

  static IElement Element(string name) => name == "root" ? root : vars[name];
  static T Pattern<T>(string element, string pattern) where T : class =>
    Element(element).GetCurrentPattern(Patterns[pattern]) as T ?? throw new Refusal("no pattern " + pattern);
  static IText Text(string element) => Pattern<IText>(element, "Text");
  static double Number(string text) => double.Parse(text, CultureInfo.InvariantCulture);
  static IRange Characters(string element, int start, int end) {
    var range = Text(element).DocumentRange();
    range.MoveEndpointByRange(End, range, Start);
    range.MoveEndpointByUnit(End, Character, end);
    range.MoveEndpointByUnit(Start, Character, start);
    return range;
  }

  class Refusal : Exception { public Refusal(string text) : base(text) { } }

  static object Run(string[] f) {
    switch (f[0]) {
      case "attach": {
        vars.Clear(); root = null;
        var hwnd = new IntPtr(long.Parse(f[1]));
        GetWindowThreadProcessId(hwnd, out uint owner);
        if (owner == 0 || owner != uint.Parse(f[2])) throw new Refusal("not a window of the process");
        if (automation.GetAutoSetFocus() != 0) throw new Refusal("AutoSetFocus is on");
        root = automation.ElementFromHandle(hwnd);
        return true;
      }
      // find VARIABLE KIND NAME: keep the element under VARIABLE.
      case "find": { var found = Find(root, f[2], f[3]); if (found == null) vars.Remove(f[1]); else vars[f[1]] = found; return found != null; }
      case "dump": return Dump(Element(f[1]));
      case "texts": { var texts = new List<object>(); Texts(Element(f[1]), texts); return texts; }
      // get VARIABLE PROPERTY: asked for now.
      case "get": return Element(f[1]).GetCurrentPropertyValue(Properties[f[2]]);
      case "patterns": { var names = new List<object>(); foreach (var p in Patterns) if (Element(f[1]).GetCurrentPattern(p.Value) != null) names.Add(p.Key); return names; }
      case "invoke": Pattern<IInvoke>(f[1], "Invoke").Invoke(); return true;
      case "toggle": Pattern<IToggle>(f[1], "Toggle").Toggle(); return true;
      case "expand": Pattern<IExpandCollapse>(f[1], "ExpandCollapse").Expand(); return true;
      case "collapse": Pattern<IExpandCollapse>(f[1], "ExpandCollapse").Collapse(); return true;
      case "select": Pattern<ISelectionItem>(f[1], "SelectionItem").Select(); return true;
      case "into-view": Pattern<IScrollItem>(f[1], "ScrollItem").ScrollIntoView(); return true;
      case "set-value": Pattern<IValue>(f[1], "Value").SetValue(f[2]); return true;
      case "set-number": Pattern<IRangeValue>(f[1], "RangeValue").SetValue(Number(f[2])); return true;
      // flood VARIABLE COUNT: put the caret before character I modulo 7, for I from 1 to COUNT, as fast as
      // it goes. UI Automation waits up to seconds before Invoke and the like while the window's thread is busy.
      case "flood": { int n = int.Parse(f[2]); for (int i = 1; i <= n; i++) Characters(f[1], i % 7, i % 7).Select(); return n; }
      case "text": return Text(f[1]).DocumentRange().GetText(-1);
      case "selected-text": { var all = new List<object>(); var r = Text(f[1]).GetSelection(); for (int i = 0; i < r.Length(); i++) all.Add(r.Get(i).GetText(-1)); return all; }
      // unit-at-caret VARIABLE UNIT: 0 the character, 2 the word, 3 the line at the end of the selection.
      case "unit-at-caret": {
        var range = Text(f[1]).GetSelection().Get(0).Clone();
        range.MoveEndpointByRange(Start, range, End);
        range.ExpandToEnclosingUnit(int.Parse(f[2]));
        return range.GetText(-1);
      }
      // select-text VARIABLE START END: characters from the start of the document.
      case "select-text": { var range = Characters(f[1], int.Parse(f[2]), int.Parse(f[3])); range.Select(); return range.GetText(-1); }
      case "text-into-view": Characters(f[1], int.Parse(f[2]), int.Parse(f[2])).ScrollIntoView(1); return true;
      // storm VARIABLE COUNT: read the element COUNT times; how many reads answered.
      case "storm": {
        var e = Element(f[1]); int good = 0;
        for (int i = 0; i < int.Parse(f[2]); i++) try { e.GetCurrentPropertyValue(30005); good++; } catch (COMException) { }
        return good;
      }
      default: throw new Refusal("unknown command " + f[0]);
    }
  }

  static string What(Exception e) {
    if (e is Refusal) return e.Message;
    switch (unchecked((uint)e.HResult)) {
      case 0x80040200: return "ElementNotEnabled";
      case 0x80040201: return "ElementNotAvailable";
      case 0x80131509: return "InvalidOperation";
      default: return e.GetType().Name + " " + ((uint)e.HResult).ToString("X8");
    }
  }

  public static void Main() {
    RequirePrivateDesktop();
    // places come in the pixels of the screen, as the window has them
    SetProcessDpiAwarenessContext(new IntPtr(-4));
    automation = (IAutomation2)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("E22AD333-B25F-460C-83D0-0581107395C9")));
    automation.PutAutoSetFocus(0);
    walker = automation.RawViewWalker();
    for (string line; (line = Console.In.ReadLine()) != null;) {
      string answer;
      try { var value = Run(line.Split('\t')); answer = "(:ok " + Form(value) + ")"; }
      catch (Exception e) { answer = "(:error " + Form(What(e)) + ")"; }
      // one line an answer: a line break inside a text comes as U+2028
      Console.Out.WriteLine(answer.Replace("\r", "").Replace('\n', '\u2028'));
      Console.Out.Flush();
    }
  }
}
'@
[Client]::Main()
