import AppKit
import CoreGraphics
import ApplicationServices
import ServiceManagement

let ice = NSColor(srgbRed: 0.43, green: 0.86, blue: 1, alpha: 1)
let graphite = NSColor(srgbRed: 0.08, green: 0.095, blue: 0.12, alpha: 1)
let prefs = UserDefaults.standard
let systems = ["Ekranı Kilitle", "Sesi Kapat/Aç", "Ekran Görüntüsü"]
let keys = ["lock", "mute", "capture"]
enum Kind: String, Codable, CaseIterable {
    case app = "Uygulama", web = "Web Linki", system = "Sistem Aksiyonu"
}
private let captureQueue = DispatchQueue(label:"com.skyeso.carkgec.capture")
private func captureScreen() {
    captureQueue.async {
        let location = UserDefaults(suiteName:"com.apple.screencapture")?.string(forKey:"location") ?? ""
        let folder = ((location.isEmpty ? "~/Desktop" : location) as NSString).expandingTildeInPath
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = "Ekran Resmi " + formatter.string(from:Date())
        let directory = URL(fileURLWithPath:folder,isDirectory:true)
        var destination = directory.appendingPathComponent(base + ".png")
        var suffix = 2
        while FileManager.default.fileExists(atPath:destination.path) {
            destination = directory.appendingPathComponent(base + " (\(suffix)).png")
            suffix += 1
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath:"/usr/sbin/screencapture")
        task.arguments = ["-i",destination.path]
        do {
            try task.run()
            task.waitUntilExit()
        } catch { DispatchQueue.main.async { NSSound.beep() } }
    }
}

struct Slice: Codable {
    var title: String
    var kind: Kind
    var target: String
    init(_ title: String, _ kind: Kind, _ target: String) {
        self.title = title
        self.kind = kind
        self.target = target
    }
    static let defaults = [
        Slice("Finder", .app, "com.apple.finder"),
        Slice("Terminal", .app, "com.apple.Terminal"),
        Slice("Tarayıcı", .app, "browser"),
        Slice(systems[0], .system, keys[0]),
        Slice(systems[1], .system, keys[1]),
        Slice(systems[2], .system, keys[2])
    ]
    var symbol: String {
        switch kind {
        case .web: return "link"
        case .app:
            switch target {
            case "com.apple.finder": return "folder"
            case "com.apple.Terminal": return "terminal"
            case "browser": return "globe"
            default: return "app"
            }
        case .system:
            return ["lock":"lock", "mute":"speaker.slash", "capture":"viewfinder"][target] ?? "gear"
        }
    }
    var appURL: URL? {
        let ws = NSWorkspace.shared
        if target == "browser" {
            return ws.urlForApplication(toOpen: URL(string:"https://example.com")!)
                ?? ws.urlForApplication(withBundleIdentifier:"com.apple.Safari")
        }
        if target.hasPrefix("/") { return URL(fileURLWithPath: target) }
        return ws.urlForApplication(withBundleIdentifier: target)
    }
    func run() {
        let ws = NSWorkspace.shared
        switch kind {
        case .app:
            guard let url = appURL else { NSSound.beep(); return }
            ws.openApplication(at: url, configuration: .init()) { _, error in
                if error != nil { DispatchQueue.main.async { NSSound.beep() } }
            }
        case .web:
            let raw = target.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: raw.contains("://") ? raw : "https://" + raw),
                  ["https","http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host?.isEmpty == false, ws.open(url) else { NSSound.beep(); return }
        case .system:
            let task = Process()
            switch target {
            case "lock":
                task.executableURL = URL(fileURLWithPath:"/usr/bin/pmset")
                task.arguments = ["displaysleepnow"]
            case "mute":
                task.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
                task.arguments = ["-e", "set volume output muted (not (output muted of (get volume settings)))"]
            case "capture":
                captureScreen()
                return
            default: return
            }
            do { try task.run() } catch { NSSound.beep() }
        }
    }
}
final class Wheel: NSView {
    var slices = Slice.defaults { didSet { needsDisplay = true } }
    var selected: Int? { didSet { if oldValue != selected { needsDisplay = true } } }
    let centerPoint = NSPoint(x:140,y:140)
    func track(_ p: NSPoint) {
        let x = p.x - 140, y = p.y - 140
        selected = hypot(x,y) <= 32 ? nil : (Int((atan2(x,y) * 3 / .pi).rounded()) + 6) % 6
    }
    private lazy var sectors: [NSBezierPath] = (0..<6).map { i in
            let a = CGFloat(90 - i * 60)
            let path = NSBezierPath()
            path.appendArc(withCenter:self.centerPoint, radius:137, startAngle:a-29.4, endAngle:a+29.4)
            path.appendArc(withCenter:self.centerPoint, radius:52, startAngle:a+29, endAngle:a-29, clockwise:true)
            path.close()
            return path
    }
    func hover(_ point: NSPoint) {
        selected = sectors.firstIndex { $0.contains(point) }
    }
    override func draw(_ dirtyRect: NSRect) {
        for i in slices.indices {
            let a = CGFloat(90 - i * 60)
            let path = sectors[i]
            let active = i == selected
            (active ? ice : graphite.withAlphaComponent(0.94)).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(active ? 0.7 : 0.19).setStroke()
            path.stroke()
            let angle = a * .pi / 180
            let config = NSImage.SymbolConfiguration(pointSize:23, weight:.medium)
                .applying(.init(paletteColors:[active ? graphite : .white]))
            if let icon = NSImage(systemSymbolName:slices[i].symbol, accessibilityDescription:nil)?
                .withSymbolConfiguration(config) {
                icon.draw(at:NSPoint(x:140+96*cos(angle)-icon.size.width/2,
                                     y:140+96*sin(angle)-icon.size.height/2),
                          from:.zero, operation:.sourceOver, fraction:1)
            }
        }
        let hub = NSBezierPath(ovalIn:bounds.insetBy(dx:90,dy:90))
        graphite.setFill()
        hub.fill()
        ice.withAlphaComponent(0.4).setStroke()
        hub.stroke()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byCharWrapping
        let title = selected.map { slices[$0].title } ?? "Çarkgeç"
        let label = NSAttributedString(string:title, attributes:[
            .font:NSFont.systemFont(ofSize:13,weight:.semibold),
            .foregroundColor:ice, .paragraphStyle:style])
        let height = min(54,ceil(label.boundingRect(with:NSSize(width:84,height:1000),
                                                   options:.usesLineFragmentOrigin).height))
        label.draw(with:NSRect(x:98,y:140-height/2,width:84,height:height),
                   options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine])
    }
}

final class Controller: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSPopoverDelegate {
    let wheel = Wheel(frame:NSRect(x:0,y:0,width:280,height:280))
    let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:280,height:280),
                        styleMask:[.borderless,.nonactivatingPanel], backing:.buffered, defer:false)
    let statusItem = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    let popover = NSPopover()
    var tap: CFMachPort?
    var motion: CFMachPort?
    var held: CGEventType?
    var visible = false
    var holdMode = prefs.bool(forKey:"holdMode")
    var consumeLeftUp = false
    var outsideMonitor: Any?
    var resignObserver: NSObjectProtocol?
    let mode = NSSegmentedControl(labels:["Tek Tık (Aç/Kapa)","Basılı Tut"],trackingMode:.selectOne,target:nil,action:nil)
    var middle = prefs.bool(forKey:"middle")
    let trigger = NSSegmentedControl(labels:["⌥Space","Orta Fare Tuşu"],trackingMode:.selectOne,target:nil,action:nil)
    let slot = NSPopUpButton()
    let kind = NSPopUpButton()
    let title = NSTextField()
    let link = NSTextField()
    let system = NSPopUpButton()
    let login = NSButton(checkboxWithTitle:"Oturumda Başlat",target:nil,action:nil)
    let warning = NSTextField(wrappingLabelWithString:"")
    let note = NSTextField(wrappingLabelWithString:"")
    var permission: NSButton!
    var choose: NSButton!
    var index = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let data = prefs.data(forKey:"slices"),
           let stored = try? JSONDecoder().decode([Slice].self,from:data), stored.count == 6 {
            wheel.slices = stored
        }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        panel.contentView = wheel
        statusItem.autosaveName = "com.skyeso.carkgec.statusItem"
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName:"circle.hexagongrid",accessibilityDescription:"Çarkgeç")
                ?? NSImage(systemSymbolName:"circle.grid.hex",accessibilityDescription:"Çarkgeç")
            b.image?.isTemplate = true
            b.toolTip = "Çarkgeç"
            b.target = self
            b.action = #selector(toggle)
        }
        setup()
        refresh()
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        if permission != nil { refresh() }
    }
    func install(_ types: [CGEventType]) -> CFMachPort? {
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap, place:.headInsertEventTap,
            options:.defaultTap, eventsOfInterest:mask, callback:{ _, type, event, ptr in
                let owner = Unmanaged<Controller>.fromOpaque(ptr!).takeUnretainedValue()
                return owner.handle(type,event) ? nil : Unmanaged.passUnretained(event)
            },userInfo:Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(),CFMachPortCreateRunLoopSource(nil,port,0),.commonModes)
        return port
    }
    func refresh() {
        let trusted = AXIsProcessTrusted()
        if trusted && tap == nil {
            motion = install([.mouseMoved,.otherMouseDragged,.leftMouseDragged,.rightMouseDragged,.leftMouseDown,.rightMouseDown])
            if let motion {
                CGEvent.tapEnable(tap:motion,enable:false)
                tap = install([.keyDown,.keyUp,.flagsChanged,.otherMouseDown,.otherMouseUp,.leftMouseUp])
                if tap == nil { CFMachPortInvalidate(motion); self.motion = nil }
            }
        }
        if !trusted {
            finish(false)
            held = nil
            if let tap { CFMachPortInvalidate(tap); self.tap = nil }
            if let motion { CFMachPortInvalidate(motion); self.motion = nil }
        }
        warning.stringValue = trusted ? "Kısayol etkinleştirilemedi. İzni kontrol edip Çarkgeç’i yeniden başlatın." :
            "Çarkı kullanmak için Çarkgeç’e Erişilebilirlik izni verin."
        warning.isHidden = tap != nil
        permission.isHidden = tap != nil
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
    func begin(_ type: CGEventType) {
        let point = NSEvent.mouseLocation
        guard let frame = NSScreen.screens.first(where:{$0.frame.contains(point)})?.frame else { return }
        held = type
        if visible { finish(false); return }
        if popover.isShown { popover.performClose(nil) }
        visible = true
        wheel.selected = nil
        panel.setFrameOrigin(NSPoint(x:max(frame.minX,min(frame.maxX-280,point.x-140)),
                                     y:max(frame.minY,min(frame.maxY-280,point.y-140))))
        panel.orderFrontRegardless()
        if let motion { CGEvent.tapEnable(tap:motion,enable:true) }
    }
    func finish(_ execute: Bool) {
        guard visible else { return }
        visible = false
        if let motion { CGEvent.tapEnable(tap:motion,enable:false) }
        panel.orderOut(nil)
        if execute, let i = wheel.selected {
            let action = wheel.slices[i]
            DispatchQueue.main.async { action.run() }
        }
    }
    func pointInWheel(_ event: CGEvent) -> NSPoint {
        let p = event.location
        let origin = panel.frame.origin
        return NSPoint(x:p.x-origin.x,y:CGDisplayBounds(CGMainDisplayID()).height-p.y-origin.y)
    }
    func handle(_ type: CGEventType,_ e: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout,.tapDisabledByUserInput:
            finish(false)
            held = nil
            if let tap { CGEvent.tapEnable(tap:tap,enable:true) }
        case .leftMouseUp:
            if consumeLeftUp { consumeLeftUp = false; return true }
        case .leftMouseDown,.rightMouseDown:
            guard visible && !holdMode else { return false }
            wheel.hover(pointInWheel(e))
            let left = type == .leftMouseDown
            consumeLeftUp = left
            finish(left)
            return left
        case .mouseMoved,.otherMouseDragged,.leftMouseDragged,.rightMouseDragged:
            if visible {
                let p = pointInWheel(e)
                if holdMode { wheel.track(p) }
                else { wheel.hover(p) }
            }
        case .flagsChanged:
            if holdMode && held == .keyDown && !e.flags.contains(.maskAlternate) { finish(true) }
        case .keyDown,.keyUp:
            let code = e.getIntegerValueField(.keyboardEventKeycode)
            if code == 53 && visible && type == .keyDown { finish(false); return true }
            guard code == 49 else { return false }
            if held == .keyDown {
                if type == .keyUp { if holdMode { finish(true) }; held = nil }
                return true
            }
            if held == nil && !middle && type == .keyDown && e.flags.contains(.maskAlternate)
                && e.flags.intersection([.maskControl,.maskCommand,.maskShift]).isEmpty
                && e.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                begin(type)
                return true
            }
        case .otherMouseDown,.otherMouseUp:
            guard e.getIntegerValueField(.mouseEventButtonNumber) == 2 else { return false }
            if held == .otherMouseDown {
                if type == .otherMouseUp { if holdMode { finish(true) }; held = nil }
                return true
            }
            if middle && held == nil && type == .otherMouseDown { begin(type); return true }
        default: break
        }
        return false
    }
    func button(_ name:String,_ action:Selector) -> NSButton {
        let b = NSButton(title:name,target:self,action:action)
        b.bezelStyle = .rounded
        return b
    }
    let stack = NSStackView()
    func setup() {
        let vc = NSViewController()
        let view = NSView(frame:NSRect(x:0,y:0,width:340,height:460))
        vc.view = view
        view.appearance = NSAppearance(named:.darkAqua)
        view.wantsLayer = true
        view.layer?.backgroundColor = graphite.cgColor
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:18),
            stack.topAnchor.constraint(equalTo:view.topAnchor,constant:18),
            stack.widthAnchor.constraint(equalToConstant:304)])
        func add(_ v:NSView) {
            stack.addArrangedSubview(v)
            v.widthAnchor.constraint(equalToConstant:304).isActive = true
        }
        func caption(_ text:String, _ size:CGFloat = 12) -> NSTextField {
            let t = NSTextField(labelWithString:text)
            t.font = .systemFont(ofSize:size,weight:.semibold)
            t.textColor = ice
            return t
        }
        func row(_ text:String,_ control:NSControl) {
            let label = NSTextField(labelWithString:text)
            label.widthAnchor.constraint(equalToConstant:58).isActive = true
            control.setContentHuggingPriority(.defaultLow,for:.horizontal)
            control.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
            add(NSStackView(views:[label,control]))
        }
        warning.textColor = .systemOrange
        warning.preferredMaxLayoutWidth = 304
        permission = button("Erişilebilirlik İznini Aç",#selector(settings))
        add(warning)
        add(permission)
        add(caption("Çarkgeç",21))
        trigger.target = self
        trigger.action = #selector(changeTrigger)
        trigger.segmentDistribution = .fillEqually
        add(trigger)
        add(caption("Açma Modu"))
        mode.target = self
        mode.action = #selector(changeMode)
        mode.segmentDistribution = .fillProportionally
        add(mode)
        add(caption("Dilimler · Üstten saat yönünde"))
        slot.target = self
        slot.action = #selector(selectSlot)
        add(slot)
        title.delegate = self
        link.delegate = self
        title.placeholderString = "Aksiyon adı"
        link.placeholderString = "https://…"
        row("Başlık",title)
        kind.addItems(withTitles:Kind.allCases.map(\.rawValue))
        kind.target = self
        kind.action = #selector(changeKind)
        row("Tür",kind)
        add(caption("Hedef"))
        choose = button("Uygulama seç…",#selector(pick))
        choose.cell?.lineBreakMode = .byTruncatingMiddle
        system.addItems(withTitles:systems)
        system.target = self
        system.action = #selector(changeSystem)
        add(choose)
        add(link)
        add(system)
        note.font = .systemFont(ofSize:11)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 304
        add(note)
        let line = NSBox()
        line.boxType = .separator
        add(line)
        login.target = self
        login.action = #selector(changeLogin)
        stack.addArrangedSubview(login)
        add(NSStackView(views:[button("Varsayılanlara Sıfırla",#selector(reset)),
                               NSView(),button("Çıkış",#selector(quit))]))
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = false
        popover.contentViewController = vc
        loadSlot()
    }
    func resize() {
        popover.contentSize = NSSize(width:340,height:ceil(stack.fittingSize.height)+36)
    }
    func popoverDidShow(_ notification: Notification) {
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            self?.popover.performClose(nil)
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName:NSApplication.didResignActiveNotification,object:NSApp,queue:.main
        ) { [weak self] _ in self?.popover.performClose(nil) }
    }
    func popoverDidClose(_ notification: Notification) {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        outsideMonitor = nil
        resignObserver = nil
    }
    @objc func changeMode() {
        holdMode = mode.selectedSegment == 1
        prefs.set(holdMode,forKey:"holdMode")
    }
    @objc func toggle() {
        if popover.isShown { popover.performClose(nil); return }
        guard let b = statusItem.button else { return }
        refresh()
        resize()
        NSApp.activate(ignoringOtherApps:true)
        popover.show(relativeTo:b.bounds,of:b,preferredEdge:.minY)
        popover.contentViewController?.view.window?.makeKey()
    }
    @objc func settings() {
        popover.performClose(nil)
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc func changeTrigger() {
        middle = trigger.selectedSegment == 1
        prefs.set(middle,forKey:"middle")
    }
    func save() {
        prefs.set(try? JSONEncoder().encode(wheel.slices),forKey:"slices")
        slot.item(at:index)?.title = "\(index+1)  ·  " + wheel.slices[index].title
        slot.synchronizeTitleAndSelectedItem()
    }
    func loadSlot() {
        mode.selectedSegment = holdMode ? 1 : 0
        trigger.selectedSegment = middle ? 1 : 0
        slot.removeAllItems()
        for (i,s) in wheel.slices.enumerated() { slot.addItem(withTitle:"\(i+1)  ·  " + s.title) }
        slot.selectItem(at:index)
        let s = wheel.slices[index]
        title.stringValue = s.title
        kind.selectItem(withTitle:s.kind.rawValue)
        choose.isHidden = s.kind != .app
        system.isHidden = s.kind != .system
        link.isHidden = s.kind != .web
        link.stringValue = s.kind == .web ? s.target : ""
        if s.kind == .app {
            let name = s.target == "browser" ? "Varsayılan tarayıcı" : s.appURL?.deletingPathExtension().lastPathComponent ?? "Uygulama"
            choose.title = name + "  ·  Seç…"
        }
        system.selectItem(at:keys.firstIndex(of:s.target) ?? 0)
        note.stringValue = s.target == "lock" && s.kind == .system ?
            "Ekranı uyutur. Kilit için parola isteme süresini Hemen olarak ayarlayın." :
            "Değişiklikler otomatik kaydedilir."
        resize()
    }
    @objc func selectSlot() {
        index = slot.indexOfSelectedItem
        loadSlot()
    }
    func controlTextDidChange(_ obj:Notification) {
        if obj.object as? NSTextField === title { wheel.slices[index].title = title.stringValue }
        else { wheel.slices[index].target = link.stringValue }
        save()
    }
    @objc func changeKind() {
        let k = Kind.allCases[kind.indexOfSelectedItem]
        guard wheel.slices[index].kind != k else { return }
        wheel.slices[index] = Slice(title.stringValue,k,k == .system ? keys[0] : k == .app ? "browser" : "")
        save()
        loadSlot()
    }
    @objc func changeSystem() {
        wheel.slices[index].target = keys[system.indexOfSelectedItem]
        save()
        loadSlot()
    }
    @objc func pick() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.allowsMultipleSelection = false
        picker.canChooseDirectories = false
        popover.behavior = .applicationDefined
        defer { popover.behavior = .transient }
        if picker.runModal() == .OK, let url = picker.url {
            wheel.slices[index].target = url.path
            save()
            loadSlot()
        }
    }
    @objc func reset() {
        wheel.slices = Slice.defaults
        holdMode = false
        prefs.removeObject(forKey:"holdMode")
        middle = false
        prefs.removeObject(forKey:"middle")
        prefs.removeObject(forKey:"slices")
        index = 0
        loadSlot()
    }
    @objc func changeLogin() {
        let service = SMAppService.mainApp
        do {
            if login.state == .on {
                if service.status != .requiresApproval { try service.register() }
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            } else { try service.unregister() }
        } catch {
            note.stringValue = error.localizedDescription
            resize()
        }
        login.state = service.status == .enabled ? .on : .off
    }
    @objc func quit() { NSApp.terminate(nil) }
}
let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
