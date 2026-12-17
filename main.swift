import Carbon
import Cocoa
import IOKit

typealias ID = CGDirectDisplayID
let prefs = UserDefaults.standard
func symbol<T>(_ name: String, _ type: T.Type) -> T? {
  guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
  return unsafeBitCast(address, to: type)
}
let uuidFor = symbol(
  "CGDisplayCreateUUIDFromDisplayID", (@convention(c) (ID) -> Unmanaged<CFUUID>?).self)
let setEnabled = symbol(
  "CGSConfigureDisplayEnabled", (@convention(c) (CGDisplayConfigRef, ID, Int32) -> Int32).self)
func uuid(_ id: ID) -> String? {
  guard let u = uuidFor?(id)?.takeRetainedValue() else { return nil }
  return CFUUIDCreateString(nil, u) as String
}
func properties(_ cls: String) -> [[String: Any]] {
  var it: io_iterator_t = 0
  guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &it) == 0 else {
    return []
  }
  defer { IOObjectRelease(it) }
  var result = [[String: Any]]()
  while true {
    let s = IOIteratorNext(it)
    if s == 0 { break }
    defer { IOObjectRelease(s) }
    var props: Unmanaged<CFMutableDictionary>?
    if IORegistryEntryCreateCFProperties(s, &props, kCFAllocatorDefault, 0) == 0,
      let p = props?.takeRetainedValue() as? [String: Any]
    {
      result.append(p)
    }
  }
  return result
}
func watts() -> Int {
  guard let b = properties("AppleSmartBattery").first, b["ExternalConnected"] as? Bool == true
  else { return 0 }
  return (b["AdapterDetails"] as? [String: Any])?["Watts"] as? Int ?? 0
}
func online() -> [ID] {
  var ids = [ID](repeating: 0, count: 16)
  var count: UInt32 = 0
  guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return [] }
  return Array(ids.prefix(Int(count)))
}
func studio(_ i: ID) -> Bool {
  i != 0 && CGDisplayIsBuiltin(i) == 0 && CGDisplayVendorNumber(i) == 0x610
    && CGDisplayModelNumber(i) == 0xae3a
}
func connected() -> Bool {
  properties("IOHIDDevice").contains {
    $0["VendorID"] as? Int == 0x05ac && $0["ProductID"] as? Int == 0x1114
  }
}
struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ s: String) { errorDescription = s }
}
struct Layout: Codable {
  var id: ID
  var identity: String
  var laptop: CGPoint
  var desktop: CGPoint
  static var saved: Layout? {
    guard let data = prefs.data(forKey: "layout") else { return nil }
    return try? JSONDecoder().decode(Layout.self, from: data)
  }
  func save() throws { prefs.set(try JSONEncoder().encode(self), forKey: "layout") }
}
struct Pair {
  let laptop: ID, desktop: ID
  let on: Bool
  init() throws {
    let ids = online()
    guard
      let built = ids.first(where: { CGDisplayIsBuiltin($0) != 0 && CGDisplayIsActive($0) != 0 })
    else { throw Failure("请先打开 MacBook 内屏") }
    guard connected() else { throw Failure("未检测到 Studio Display，请检查雷雳线") }
    let others = ids.filter { $0 != built }
    guard others.count <= 1, others.allSatisfy(studio), CGDisplayIsInMirrorSet(built) == 0 else {
      throw Failure("仅支持内屏与一台扩展的 Studio Display")
    }
    guard let external = others.first ?? Layout.saved?.id, studio(external) else {
      throw Failure("无法确认外屏编号，请重新插拔雷雳线")
    }
    laptop = built
    desktop = external
    on = CGDisplayIsActive(external) != 0
  }
  func apply(_ enable: Bool) throws {
    guard on != enable else { return }
    guard let setEnabled else { throw Failure("当前系统不提供显示切换接口") }
    if !enable {
      guard let u = uuid(desktop) else { throw Failure("无法保存外屏标识") }
      try Layout(
        id: desktop, identity: u, laptop: CGDisplayBounds(laptop).origin,
        desktop: CGDisplayBounds(desktop).origin
      ).save()
    }
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success, let cfg = config else {
      throw Failure("无法创建显示配置")
    }
    var submitted = false
    defer { if !submitted { CGCancelDisplayConfiguration(cfg) } }
    guard setEnabled(cfg, desktop, enable ? 1 : 0) == 0 else { throw Failure("系统拒绝切换外屏") }
    func move(_ i: ID, _ p: CGPoint) throws {
      guard CGConfigureDisplayOrigin(cfg, i, Int32(p.x), Int32(p.y)) == .success else {
        throw Failure("系统拒绝调整屏幕位置")
      }
    }
    if !enable { try move(laptop, .zero) }
    submitted = true
    guard CGCompleteDisplayConfiguration(cfg, .forSession) == .success else {
      throw Failure("无法应用配置，请重新插拔雷雳线")
    }
  }
}
func arrange() throws {
  let p = try Pair()
  guard p.on, let l = Layout.saved, uuid(p.desktop) == l.identity else { return }
  if CGDisplayBounds(p.laptop).origin == l.laptop && CGDisplayBounds(p.desktop).origin == l.desktop
  {
    return
  }
  var config: CGDisplayConfigRef?
  guard CGBeginDisplayConfiguration(&config) == .success, let cfg = config else {
    throw Failure("无法开始恢复布局")
  }
  for (id, point) in [(p.desktop, l.desktop), (p.laptop, l.laptop)] {
    if CGConfigureDisplayOrigin(cfg, id, Int32(point.x), Int32(point.y)) != .success {
      CGCancelDisplayConfiguration(cfg)
      throw Failure("无法恢复布局")
    }
  }
  guard CGCompleteDisplayConfiguration(cfg, .forSession) == .success else {
    throw Failure("无法恢复布局")
  }
}
func verify(_ enable: Bool, _ previousWatts: Int) throws {
  let pair = try Pair()
  guard pair.on == enable else { throw Failure("显示状态未切换，请重新插拔雷雳线") }
  if enable, let l = Layout.saved, uuid(pair.desktop) == l.identity {
    guard CGDisplayBounds(pair.laptop).origin == l.laptop,
      CGDisplayBounds(pair.desktop).origin == l.desktop
    else { throw Failure("外屏已开启，屏幕排列有变化，请在系统设置中检查") }
  }
  if previousWatts > 0 && watts() == 0 { throw Failure("未检测到外部供电，请检查雷雳线") }
  prefs.set(enable ? "on" : "off", forKey: "mode")
}
func status() {
  print(
    "online", online(), "physical", connected(), "watts", watts(), "mode",
    prefs.string(forKey: "mode") ?? "-")
  for i in online() {
    print(i, CGDisplayBounds(i), CGDisplayIsMain(i), CGDisplayCopyDisplayMode(i)?.pixelWidth ?? 0)
  }
  do {
    let p = try Pair()
    print("SD", p.desktop, p.on)
  } catch { print(error.localizedDescription) }
}
if CommandLine.arguments.count == 2,
  ["--status", "--on", "--off"].contains(CommandLine.arguments[1])
{
  do {
    let cmd = CommandLine.arguments[1]
    if cmd == "--on" || cmd == "--off" {
      let target = cmd == "--on"
      let w = watts()
      try Pair().apply(target)
      Thread.sleep(forTimeInterval: 3)
      if target {
        try arrange()
        Thread.sleep(forTimeInterval: 0.5)
      }
      try verify(target, w)
    }
    status()
    exit(0)
  } catch {
    status()
    print(error.localizedDescription)
    exit(1)
  }
}
let keys = Array("ASDFHGZXCVBQWERTYUIOPLJKMN")
let codes: [UInt32] = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 37, 38, 40, 46, 45,
]
let combos: [(String, Int)] = [
  ("⌃⌥⌘", controlKey | optionKey | cmdKey), ("⌃⌥", controlKey | optionKey),
  ("⇧⌥⌘", shiftKey | optionKey | cmdKey), ("⌃⇧⌘", controlKey | shiftKey | cmdKey),
]
class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  let menu = NSMenu()
  var hot: EventHotKeyRef?
  var busy = false
  var key = prefs.string(forKey: "key") ?? "⌃⌥⌘D"
  var auto: Bool { prefs.bool(forKey: "auto") }
  var msg = ""
  func applicationDidFinishLaunching(_ note: Notification) {
    item.menu = menu
    menu.delegate = self
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let installed = InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, _ in
        DispatchQueue.main.async { if NSApp.modalWindow == nil { delegate.toggle() } }
        return noErr
      }, 1, &spec, nil, nil)
    if installed != noErr || !bind(key) { msg = "快捷键被占用，请重新设置" }
    refresh()
    NotificationCenter.default.addObserver(
      self, selector: #selector(changed), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(changed), name: NSWorkspace.didWakeNotification, object: nil)
    #if UI_TEST
      menuNeedsUpdate(menu)
      print(menu.items.map { $0.title }, msg)
      guard hot != nil, item.button?.image != nil, msg.isEmpty, (try? Pair().on) == false else {
        exit(2)
      }
      guard bind("⌃⌥⌘J"), bind(key) else { exit(3) }
      toggle()
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
        status()
        guard !self.busy, (try? Pair().on) == true else { exit(4) }
        self.toggle()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
          status()
          exit(!self.busy && (try? Pair().on) == false && watts() > 0 ? 0 : 5)
        }
      }
    #else
      changed()
    #endif
  }
  func bind(_ name: String) -> Bool {
    if name == "关闭" {
      if let h = hot { UnregisterEventHotKey(h) }
      hot = nil
      return true
    }
    guard let c = name.last, let i = keys.firstIndex(of: c),
      let m = combos.first(where: { $0.0 == String(name.dropLast()) })
    else { return false }
    var next: EventHotKeyRef?
    guard
      RegisterEventHotKey(
        codes[i], UInt32(m.1), EventHotKeyID(signature: 0x5344_5357, id: 1),
        GetApplicationEventTarget(), 0, &next) == noErr
    else { return false }
    if let old = hot { UnregisterEventHotKey(old) }
    hot = next
    return true
  }
  var task: DispatchWorkItem?
  @objc func changed() {
    task?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self, !self.busy else { return }
      self.refresh()
      if self.auto, self.msg.isEmpty, let mode = prefs.string(forKey: "mode"), let p = try? Pair(),
        p.on != (mode == "on")
      {
        self.toggle()
      }
    }
    task = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
  }
  func refresh() {
    let p = try? Pair()
    let title = busy ? "切换中…" : p == nil ? "不可用" : p!.on ? "双屏模式" : "仅供电模式"
    if let p, !busy {
      item.button?.image = MenuIcon.image(dual: p.on, title: title)
    } else {
      item.button?.image = NSImage(systemSymbolName: busy ? "ellipsis.circle" : "display",
                                   accessibilityDescription: title)
    }
    item.button?.toolTip = "StudioSwitch · " + title
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    refresh()
    menu.removeAllItems()
    @discardableResult func add(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
      let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
      row.target = self
      return row
    }
    let w = watts()
    add("Studio Display   ·   " + (w > 0 ? "电源 \(w) W" : "电池供电"))
    if busy {
      add("正在切换…")
    } else {
      do {
        let p = try Pair()
        add(p.on ? "当前为双屏模式" : "当前为仅供电模式")
        menu.addItem(.separator())
        add(p.on ? "关闭外屏，保留供电" : "恢复双屏布局", #selector(toggle))
      } catch { add(error.localizedDescription) }
    }
    if !msg.isEmpty { add(msg) }
    menu.addItem(.separator())
    add("切换快捷键    " + key, #selector(shortcut))
    add("启动或重连时恢复上次模式", #selector(remember)).state = auto ? .on : .off
    menu.addItem(.separator())
    add("退出 StudioSwitch", busy ? nil : #selector(quit))
  }
  @objc func remember() {
    if !auto, let pair = try? Pair() { prefs.set(pair.on ? "on" : "off", forKey: "mode") }
    prefs.set(!auto, forKey: "auto")
  }
  @objc func shortcut() {
    let a = NSAlert()
    a.messageText = "切换显示模式的快捷键"
    let box = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 240, height: 28))
    box.addItem(withTitle: "关闭")
    for m in combos { box.addItems(withTitles: keys.sorted().map { m.0 + String($0) }) }
    box.selectItem(withTitle: key)
    a.accessoryView = box
    a.addButton(withTitle: "保存")
    a.addButton(withTitle: "取消")
    NSApp.activate(ignoringOtherApps: true)
    guard a.runModal() == .alertFirstButtonReturn, let name = box.titleOfSelectedItem,
      name != key || hot == nil
    else { return }
    if bind(name) {
      key = name
      prefs.set(name, forKey: "key")
      msg = ""
    } else {
      alert("该快捷键已被占用，原设置未改变。")
    }
  }
  func alert(_ s: String) {
    let a = NSAlert()
    a.messageText = "StudioSwitch"
    a.informativeText = s
    NSApp.activate(ignoringOtherApps: true)
    a.runModal()
  }
  @objc func toggle() {
    guard !busy else { return }
    do {
      let pair = try Pair()
      let w = watts()
      let target = !pair.on
      busy = true
      msg = ""
      refresh()
      try pair.apply(target)
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
        do {
          if target { try arrange() }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            do {
              try verify(target, w)
              self.busy = false
              self.refresh()
            } catch { self.fail(error) }
          }
        } catch { self.fail(error) }
      }
    } catch { fail(error) }
  }
  func fail(_ e: Error) {
    busy = false
    msg = e.localizedDescription
    refresh()
    #if UI_TEST
      print(msg)
      exit(6)
    #else
      alert(msg)
    #endif
  }
  @objc func quit() { NSApp.terminate(nil) }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
