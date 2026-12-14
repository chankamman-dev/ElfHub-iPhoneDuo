import UIKit
import GameController

final class Player: UIViewController {
    let launch: Launch
    var onFinish: ((String?) -> Void)?
    let surface = UIImageView()
    private let controls = UIView()
    private let pad = UIStackView()
    private let menu = UIButton(type:.system)
    private let spinner = UIActivityIndicatorView(style:.large)
    private var showPad = UserDefaults.standard.bool(forKey:"pad")
    private var swap = UserDefaults.standard.bool(forKey:"swap")
    private var source: CGSize
    private var lastRegions: Regions?
    private var link: CADisplayLink?
    private var quitting = false
    private var sleeping = false
    private var held = Set<Int>()
    private var repeatTime: [Int:CFTimeInterval] = [:]
    private var touch: UITouch?
    private var start = CGPoint.zero
    private var lastPixel = CGPoint.zero
    private var dragging = false
    private var multi = false
    private var blocked = false
    private var longPress: DispatchWorkItem?
    private var idleTimerDisabled = false
    private var started = false
    private var previousPad: Set<Int> = []
    private var speed = 1
    private var panelMode = -1
    private let keyNames = ["确认","取消","↑","↓","←","→","快进","空格","上翻","下翻","Shift","S","L"]
    private var customKeys: [Int] {
        get {
            let fallback = Array(keyNames.indices)
            guard let keys = UserDefaults.standard.array(forKey:"keys."+launch.game.id) as? [Int],
                  keys.count == fallback.count, keys.allSatisfy({ keyNames.indices.contains($0) }) else { return fallback }
            return keys
        }
        set { UserDefaults.standard.set(newValue,forKey:"keys."+launch.game.id) }
    }
    private var menuAtBottom = UserDefaults.standard.bool(forKey:"menuBottom")

    init(_ launch: Launch) {
        self.launch = launch
        source = CGSize(width:launch.game.width,height:launch.game.height)
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.isMultipleTouchEnabled = true
        surface.contentMode = .scaleToFill
        view.addSubview(surface)
        view.addSubview(controls)
        controls.layer.cornerRadius = 18
        controls.overrideUserInterfaceStyle = .dark
        pad.distribution = .fillEqually
        pad.spacing = 6
        controls.addSubview(pad)
        menu.setImage(UIImage(systemName:"ellipsis.circle.fill",withConfiguration:UIImage.SymbolConfiguration(pointSize:27)),for:.normal)
        menu.tintColor = .white
        menu.backgroundColor = UIColor.black.withAlphaComponent(0.54)
        menu.layer.cornerRadius = 22
        menu.accessibilityLabel = "游戏菜单"
        menu.showsMenuAsPrimaryAction = true
        controls.addSubview(menu)
        buildMenu()
        spinner.color = .white
        spinner.startAnimating()
        view.addSubview(spinner)
        NotificationCenter.default.addObserver(self,selector:#selector(suspendGame),name:UIApplication.willResignActiveNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(resumeGame),name:UIApplication.didBecomeActiveNotification,object:nil)
        view.addGestureRecognizer(UIHoverGestureRecognizer(target:self,action:#selector(hover(_:))))
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        becomeFirstResponder()
        idleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        elf_begin()
        let display = CADisplayLink(target:self,selector:#selector(frame))
        display.preferredFramesPerSecond = 60
        display.add(to:.main,forMode:.common)
        link = display
        let config = launch
        let worker = Thread { [weak self] in
            let log = Storage.documents.appendingPathComponent("ElfHub-last-error.txt")
            let font = Storage.assets.appendingPathComponent("CJK.otf")
            let status = elf_run(Int32(config.game.engine),config.files.path,config.saves.path,font.path,config.identifier,
                                 Int32(config.game.width),Int32(config.game.height),Int32(config.encoding),log.path)
            DispatchQueue.main.async { self?.finish(status) }
        }
        worker.stackSize = 12*1024*1024
        worker.qualityOfService = .userInitiated
        worker.start()
    }
    private func finish(_ status: Int32) {
        link?.invalidate()
        link = nil
        NotificationCenter.default.removeObserver(self)
        UIApplication.shared.isIdleTimerDisabled = idleTimerDisabled
        let error = status == 0 || quitting ? nil : "引擎未能继续运行（\(status)）。请检查游戏目录、版本和编码。详细信息可查看「文件」中 ElfHub 的错误日志。"
        let callback = onFinish
        presentingViewController?.dismiss(animated:true) { callback?(error) }
    }

    @objc private func suspendGame() {
        sleeping = true
        releaseInputs()
        elf_pause(1)
        link?.isPaused = true
    }
    @objc private func resumeGame() {
        sleeping = false
        elf_pause(0)
        link?.isPaused = false
        view.setNeedsLayout()
    }

    @objc private func frame() {
        if view.contentRegions != lastRegions { view.setNeedsLayout(); view.layoutIfNeeded() }
        if !quitting && !sleeping { pollController() }
        var w:Int32 = 0, h:Int32 = 0
        guard let raw = elf_frame(&w,&h) else { return }
        let data = Data(bytesNoCopy:raw,count:Int(w)*Int(h)*4,deallocator:.free)
        let format = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipFirst.rawValue))
        guard let provider = CGDataProvider(data:data as CFData),
              let image = CGImage(width:Int(w),height:Int(h),bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:Int(w)*4,
                                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:format,provider:provider,
                                  decode:nil,shouldInterpolate:true,intent:.defaultIntent) else { return }
        let newSize = CGSize(width:Int(w),height:Int(h))
        if source != newSize { source = newSize; view.setNeedsLayout() }
        surface.image = UIImage(cgImage:image)
        if !quitting { spinner.stopAnimating() }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let regions = view.contentRegions
        lastRegions = regions
        let (game,initialPanel,split) = regions.game(canvas:source,showPad:showPad,swap:swap)
        var panel = initialPanel
        if !split && menuAtBottom { panel.origin.y = regions.first.maxY - 44 }
        if surface.frame != game || controls.frame != panel {
            releaseInputs()
            surface.frame = game
            controls.frame = panel
            spinner.center = CGPoint(x:game.midX,y:game.midY)
            #if targetEnvironment(simulator)
            print("PLAYER \(regions) image=\(game) controls=\(panel)")
            #endif
        }
        controls.backgroundColor = split ? UIColor(white:0.09,alpha:1) : .clear
        pad.isHidden = !split
        let wide = panel.width >= 320 && panel.height < 230
        let mode = wide ? 1 : 0
        if split && mode != panelMode { createPad(wide:wide); panelMode = mode }
        let b = controls.bounds
        menu.frame = CGRect(x:b.width-44,y:0,width:44,height:44)
        if split {
            let maxW = min(wide ? b.width-56 : b.width-12,540)
            let maxH = min(wide ? b.height-12 : b.height-50,wide ? 154 : 260)
            pad.frame = CGRect(x:(b.width-maxW-(wide ? 44 : 0))/2,y:(b.height-maxH+(wide ? 0 : 44))/2,
                               width:max(0,maxW),height:max(0,maxH))
        }
    }

    private func createPad(wide: Bool) {
        for item in pad.arrangedSubviews { item.removeFromSuperview() }
        pad.axis = .vertical
        let rows = wide ? [[4,2,5,8,1,0],[6,3,7,9,11,12]] : [[8,2,9],[4,3,5],[6,7,1],[11,12,0]]
        let keys = customKeys
        for row in rows {
            let stack = UIStackView()
            stack.distribution = .fillEqually
            stack.spacing = 5
            for slot in row {
                let key = keys[slot]
                let btn = UIButton(type:.system)
                var style = UIButton.Configuration.filled()
                style.baseBackgroundColor = key == 0 ? .systemIndigo : UIColor(white:0.22,alpha:1)
                style.baseForegroundColor = .white
                style.contentInsets = NSDirectionalEdgeInsets(top:2,leading:2,bottom:2,trailing:2)
                style.title = keyNames[key]
                btn.configuration = style
                btn.titleLabel?.adjustsFontSizeToFitWidth = true
                btn.tag = key
                btn.addTarget(self,action:#selector(buttonDown(_:)),for:.touchDown)
                btn.addTarget(self,action:#selector(buttonUp(_:)),for:[.touchUpInside,.touchUpOutside,.touchCancel,.touchDragExit])
                stack.addArrangedSubview(btn)
            }
            pad.addArrangedSubview(stack)
        }
    }
    @objc private func buttonDown(_ btn: UIButton) { press(btn.tag,true) }
    @objc private func buttonUp(_ btn: UIButton) { press(btn.tag,false) }
    private func press(_ key:Int,_ down:Bool) {
        if down {
            guard held.insert(key).inserted else { return }
            repeatTime[key] = CACurrentMediaTime()+0.32
        } else {
            guard held.remove(key) != nil else { return }
            repeatTime.removeValue(forKey:key)
        }
        elf_input(3,Int32(key),down ? 1 : 0,0)
    }
    private func releaseInputs() {
        for k in held { press(k,false) }
        previousPad = []
        cancelTouch()
    }

    private func buildMenu() {
        func action(_ title:String,_ icon:String,_ perform:@escaping (Player)->Void) -> UIAction {
            UIAction(title:title,image:UIImage(systemName:icon)) { [weak self] _ in
                guard let self else { return }
                perform(self)
            }
        }
        func command(_ label:String,_ icon:String,_ index:Int32) -> UIAction {
            action(label,icon) { _ in elf_input(4,index,0,0) }
        }
        var commands: [UIMenuElement] = [command("快进开关","forward.fill",0)]
        if launch.game.engine == 6 {
            commands += [
                command("自动播放","play.circle",1),command("回看","text.book.closed",2),
                UIMenu(title:"存档与读档",image:UIImage(systemName:"archivebox"),children:[
                    command("存档","square.and.arrow.down",3),command("读档","square.and.arrow.up",4),
                    action("快速存档","bolt") { $0.confirm("写入快速存档？") { elf_input(4,5,0,0) } },
                    action("快速读档","clock") { $0.confirm("读取快速存档？当前未存档进度会丢失。") { elf_input(4,6,0,0) } }
                ]),
                UIMenu(title:"速度 · \(speed)×",children:(1...4).map { n in
                    action("\(n)×","speedometer") { p in p.speed = n; elf_input(4,9,Int32(n),0); p.buildMenu() }
                }),
                command("游戏设置","gear",7),
                action("返回标题","arrow.counterclockwise") { $0.confirm("返回标题？请先保存。") { elf_input(4,8,0,0) } }
            ]
        } else {
            commands.append(action("右键 / 取消","arrow.uturn.left") { p in p.press(1,true); p.press(1,false) })
        }
        let display: [UIMenuElement] = [
            action(showPad ? "自动布局" : "始终显示手柄","gamecontroller") { p in
                p.showPad.toggle(); UserDefaults.standard.set(p.showPad,forKey:"pad")
                p.view.setNeedsLayout(); p.buildMenu()
            },
            action("交换画面与按键位置","arrow.left.arrow.right") { p in
                p.swap.toggle(); UserDefaults.standard.set(p.swap,forKey:"swap")
                p.view.setNeedsLayout()
            },
            action(menuAtBottom ? "悬浮菜单移到上方" : "悬浮菜单移到底部","arrow.up.arrow.down") { p in
                p.menuAtBottom.toggle(); UserDefaults.standard.set(p.menuAtBottom,forKey:"menuBottom")
                p.view.setNeedsLayout(); p.buildMenu()
            },
            keyMenu(),
            action("保存截图","camera") { $0.capture() }
        ]
        let exit = action("返回游戏库","rectangle.portrait.and.arrow.right") { p in
            p.confirm("退出游戏？未存档的进度会丢失。") { [weak p] in p?.stop() }
        }
        exit.attributes = .destructive
        menu.menu = UIMenu(children:[UIMenu(options:.displayInline,children:commands),
                                     UIMenu(options:.displayInline,children:display),exit])
    }
    private func keyMenu() -> UIMenu {
        let current = customKeys
        var items: [UIMenuElement] = []
        for slot in [0,1,2,3,4,5,6,7,8,9,11,12] {
            let choices = keyNames.indices.map { key in
                UIAction(title:keyNames[key],state:current[slot] == key ? .on : .off) { [weak self] _ in
                    guard let self else { return }
                    self.releaseInputs()
                    self.customKeys[slot] = key
                    self.panelMode = -1
                    self.view.setNeedsLayout()
                    self.buildMenu()
                }
            }
            items.append(UIMenu(title:"\(keyNames[slot]) → \(keyNames[current[slot]])",children:choices))
        }
        items.append(UIAction(title:"恢复默认",image:UIImage(systemName:"arrow.counterclockwise")) { [weak self] _ in
            guard let self else { return }
            self.releaseInputs()
            self.customKeys = Array(self.keyNames.indices)
            self.panelMode = -1
            self.view.setNeedsLayout()
            self.buildMenu()
        })
        return UIMenu(title:"本作虚拟按键",image:UIImage(systemName:"square.grid.3x3"),children:items)
    }
    private func confirm(_ question:String, _ perform:@escaping () -> Void) {
        let alert = UIAlertController(title:question,message:nil,preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"取消",style:.cancel))
        alert.addAction(UIAlertAction(title:"继续",style:.default) { _ in perform() })
        present(alert,animated:true)
    }
    func stop() {
        guard !quitting else { return }
        quitting = true
        releaseInputs()
        spinner.startAnimating()
        elf_end()
    }
    private func capture() {
        guard let data = surface.image?.pngData() else { return }
        let path = Storage.folder("Screenshots",launch.game.id)
        var title = "已保存到「文件」中的 Screenshots"
        do {
            try Storage.create(path)
            try data.write(to:path.appendingPathComponent("\(UUID().uuidString).png"),options:.atomic)
        } catch { title = error.localizedDescription }
        let alert = UIAlertController(title:title,message:nil,preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"好",style:.default))
        present(alert,animated:true)
    }

    private func pollController() {
        var now = Set<Int>()
        for controller in GCController.controllers() {
            guard let p = controller.extendedGamepad else { continue }
            if p.buttonA.isPressed { now.insert(0) }
            if p.buttonB.isPressed { now.insert(1) }
            if p.buttonX.isPressed { now.insert(7) }
            if p.buttonY.isPressed { now.insert(6) }
            if p.leftShoulder.isPressed { now.insert(8) }
            if p.rightShoulder.isPressed { now.insert(9) }
            if p.dpad.up.isPressed || p.leftThumbstick.yAxis.value > 0.45 { now.insert(2) }
            if p.dpad.down.isPressed || p.leftThumbstick.yAxis.value < -0.45 { now.insert(3) }
            if p.dpad.left.isPressed || p.leftThumbstick.xAxis.value < -0.45 { now.insert(4) }
            if p.dpad.right.isPressed || p.leftThumbstick.xAxis.value > 0.45 { now.insert(5) }
        }
        for k in previousPad.subtracting(now) { press(k,false) }
        for k in now.subtracting(previousPad) { press(k,true) }
        previousPad = now
        if launch.game.engine == 6 {
            let time = CACurrentMediaTime()
            for k in held where (2...5).contains(k) && (repeatTime[k] ?? .infinity) < time {
                elf_input(3,Int32(k),1,0)
                repeatTime[k] = time+0.105
            }
        }
    }
    private func keyboard(_ keys:Set<UIPress>,_ down:Bool) {
        let map: [UIKeyboardHIDUsage:Int] = [.keyboardReturnOrEnter:0,.keyboardEscape:1,.keyboardUpArrow:2,.keyboardDownArrow:3,
            .keyboardLeftArrow:4,.keyboardRightArrow:5,.keyboardLeftControl:6,.keyboardSpacebar:7,.keyboardPageUp:8,
            .keyboardPageDown:9,.keyboardLeftShift:10,.keyboardS:11,.keyboardL:12]
        for key in keys {
            if let code = key.key?.keyCode, let k = map[code] { press(k,down) }
        }
    }
    override func pressesBegan(_ presses:Set<UIPress>,with event:UIPressesEvent?) { keyboard(presses,true) }
    override func pressesEnded(_ presses:Set<UIPress>,with event:UIPressesEvent?) { keyboard(presses,false) }
    override func pressesCancelled(_ presses:Set<UIPress>,with event:UIPressesEvent?) { keyboard(presses,false) }

    private func pixel(_ location:CGPoint) -> CGPoint? {
        Regions.pixel(location,frame:surface.frame,source:source)
    }
    private func send(_ kind:Int32,_ point:CGPoint,_ flag:Int32 = 0) {
        elf_input(kind,Int32(point.x),Int32(point.y),flag)
    }
    @objc private func hover(_ event:UIHoverGestureRecognizer) {
        if let p = pixel(event.location(in:view)) { send(0,p) }
    }
    private func cancelTouch() {
        longPress?.cancel()
        longPress = nil
        if dragging { send(2,lastPixel,-1) }
        touch = nil
        multi = false
        dragging = false
        blocked = false
    }
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard surface.image != nil, !quitting, !blocked else { return }
        for t in touches {
            let point = t.location(in:view)
            guard let p = pixel(point) else { continue }
            if touch == nil {
                start = point
                lastPixel = p
                touch = t
                send(0,p)
                let task = DispatchWorkItem { [weak self, weak t] in
                    guard let self, let t, self.touch === t, !self.multi, !self.dragging else { return }
                    self.send(1,self.lastPixel)
                    self.dragging = true
                }
                longPress = task
                DispatchQueue.main.asyncAfter(deadline:.now()+0.24,execute:task)
            } else if !multi {
                longPress?.cancel()
                if dragging { send(2,lastPixel,-1); dragging = false }
                multi = true
                if launch.game.engine == 6 { send(6,lastPixel) }
                else { press(1,true); press(1,false) }
            }
        }
    }
    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard !multi, let t = touch, touches.contains(t) else { return }
        let location = t.location(in:view)
        guard let p = pixel(location) else { cancelTouch(); return }
        if !dragging && hypot(location.x-start.x,location.y-start.y)>6 {
            send(1,lastPixel)
            dragging = true
        }
        lastPixel = p
        send(0,p)
    }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {
        if multi || blocked {
            blocked = event?.allTouches?.contains(where: { $0.phase == .stationary || $0.phase == .moved }) == true
            if !blocked { cancelTouch() }
            return
        }
        guard let t = touch, touches.contains(t) else { return }
        if let p = pixel(t.location(in:view)) {
            if !dragging { send(1,p) }
            send(2,p)
            dragging = false
        }
        cancelTouch()
    }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) { cancelTouch() }
}
