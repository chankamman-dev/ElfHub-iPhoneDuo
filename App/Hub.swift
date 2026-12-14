import SwiftUI
import UniformTypeIdentifiers

private extension View {
    func occupy(_ frame: CGRect) -> some View {
        self.frame(width:max(frame.width,0),height:max(frame.height,0)).clipped()
            .position(x:frame.midX,y:frame.midY)
    }
}
struct Hub: View {
    @ObservedObject var model: Library
    @AppStorage("theme") var theme = 0
    @AppStorage("color") var color = 0
    @State private var showInfo = false
    @FocusState private var editing: Bool
    private var tint: Color { [Color.indigo,.teal,.pink,.orange][color % 4] }
    var body: some View {
        let panes = model.regions.library
        let compactDetail = panes.1 == nil && model.selection != nil
        ZStack(alignment:.topLeading) {
            Color(uiColor:.systemGroupedBackground)
            catalogue
                .occupy(panes.0)
                .opacity(compactDetail ? 0 : 1)
                .allowsHitTesting(!compactDetail)
                .accessibilityHidden(compactDetail)
            if let game = model.selection ?? (panes.1 != nil ? model.matches.first : nil) {
                Detail(model:model,game:game,compact:panes.1 == nil)
                    .id(game.id)
                    .occupy(panes.1 ?? panes.0)
            } else if let second = panes.1 {
                Text("选择作品以查看详情").foregroundStyle(.secondary).occupy(second)
            }
            if let busy = model.busy {
                Color.black.opacity(0.26)
                ProgressView(busy).padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:20)).occupy(panes.0)
            }
        }
        .ignoresSafeArea()
        .tint(tint)
        .preferredColorScheme(theme == 1 ? .light : theme == 2 ? .dark : nil)
        .alert("ElfHub",isPresented:Binding(get:{model.message != nil},set:{ if !$0 { model.message = nil } })) {
            Button("好") { model.message = nil }
        } message: { Text(model.message ?? "") }
        .sheet(isPresented:$showInfo) { About() }
    }
    private var options: some View {
        Menu {
            Picker("排序",selection:$model.order) {
                ForEach(["默认","最近游玩","发行年份","名称"],id:\.self) { Text($0) }
            }
            Picker("外观",selection:$theme) {
                Text("跟随系统").tag(0)
                Text("浅色").tag(1)
                Text("深色").tag(2)
            }
            Picker("强调色",selection:$color) {
                Text("靛蓝").tag(0)
                Text("青绿").tag(1)
                Text("粉红").tag(2)
                Text("橙色").tag(3)
            }
            Button("关于与开源许可") { showInfo = true }
        } label: {
            Image(systemName:"slider.horizontal.3").font(.title3).frame(width:44,height:44)
        }.accessibilityLabel("排序与设置")
    }
    private var catalogue: some View {
        let matches = model.matches
        let rect = model.regions.library.0
        let short = rect.height < 390
        let columns = max(1,Int((rect.width - 12) / 172))
        let selected = model.selection?.id ?? (model.regions.library.1 != nil ? matches.first?.id : nil)
        return VStack(spacing:6) {
            HStack(spacing:8) {
                if !short {
                    Text("ElfHub").font(.system(.title,design:.rounded,weight:.bold))
                    Spacer()
                    Text("\(matches.count) / \(Game.catalogue.count)").foregroundStyle(.secondary).font(.subheadline.monospacedDigit())
                } else { search }
                options
            }
            if !short { search }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:6) {
                    ForEach(["全部","已安装","收藏","AI6WIN","AI5WIN"],id:\.self) { item in
                        Button {
                            model.filter = item
                            if model.regions.library.1 != nil { model.selection = nil }
                        } label: {
                            Text(item).font(.subheadline.weight(.medium)).padding(.horizontal,13).padding(.vertical,8)
                                .foregroundStyle(model.filter == item ? Color.white : Color.primary)
                                .background(model.filter == item ? tint : Color(uiColor:.secondarySystemGroupedBackground),in:Capsule())
                                .frame(minHeight:44)
                        }
                    }
                }
            }
            ScrollView {
                if matches.isEmpty {
                    VStack(spacing:14) {
                        Image(systemName:"rectangle.stack").font(.largeTitle)
                        Text("这里还没有作品").font(.headline)
                        Text("在「全部」中选择作品，再导入本地游戏文件。")
                            .multilineTextAlignment(.center).font(.subheadline).foregroundStyle(.secondary)
                        Button("查看全部") { model.query = ""; model.filter = "全部" }
                    }.padding(.top,24)
                }
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12,alignment:.top),count:columns),spacing:16) {
                    ForEach(matches) { game in
                        Button {
                            editing = false
                            model.selection = game
                            model.backup = nil
                        } label: {
                            Tile(game:game,selected:game.id == selected,
                                 favorite:model.favorites.contains(game.id),installed:model.installed.contains(game.id))
                        }.buttonStyle(.plain)
                        .contextMenu { Button(model.favorites.contains(game.id) ? "取消收藏" : "收藏") { model.favorite(game) } }
                    }
                }.padding(.vertical,4).padding(.horizontal,2)
            }.scrollDismissesKeyboard(.immediately)
        }.padding(.horizontal,12)
    }
    private var search: some View {
        HStack {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索中文名、原名或标签",text:$model.query)
                .focused($editing).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            if !model.query.isEmpty {
                Button { model.query = "" } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }
                    .accessibilityLabel("清空")
            }
        }.padding(.horizontal,12).frame(minHeight:44).background(.thinMaterial,in:RoundedRectangle(cornerRadius:14))
    }
}

struct Tile: View {
    let game: Game
    let selected, favorite, installed: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Color.secondary.opacity(0.08).aspectRatio(0.76,contentMode:.fit)
                .overlay {
                    if let cover = game.cover {
                        Image(uiImage:cover).resizable().scaledToFill().blur(radius:14).opacity(0.5)
                    }
                }
                .overlay { if let cover = game.cover { Image(uiImage:cover).resizable().scaledToFit() } }
                .clipped().clipShape(RoundedRectangle(cornerRadius:12))
                .overlay(alignment:.topTrailing) {
                    if favorite {
                        Image(systemName:"heart.fill").foregroundStyle(.pink).padding(7).background(.regularMaterial,in:Circle()).padding(7)
                    }
                }
            Text(game.titleZh).font(.headline).lineLimit(2,reservesSpace:true).padding(.horizontal,4)
            HStack(spacing:4) {
                Text("\(game.engineName) · \(String(game.year))")
                Spacer(minLength:0)
                if installed { Image(systemName:"checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("已安装") }
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,4)
        }
        .padding(6).padding(.bottom,3)
        .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:16))
        .overlay { RoundedRectangle(cornerRadius:16).stroke(selected ? Color.accentColor : Color.clear,lineWidth:2) }
    }
}

struct Detail: View {
    @ObservedObject var model: Library
    let game: Game
    let compact: Bool
    @State private var picking = false
    @State private var confirm = false
    @State private var kind = Storage.ImportKind.game
    @State private var folder = false
    @State private var encoding = 0
    @State private var variant = "auto"
    private var installed: Bool { model.installed.contains(game.id) }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                if compact {
                    Button { model.selection = nil } label: { Label("游戏库",systemImage:"chevron.left").frame(minHeight:44) }
                }
                Spacer()
                Button { model.favorite(game) } label: {
                    Image(systemName:model.favorites.contains(game.id) ? "heart.fill" : "heart")
                        .font(.title3).frame(width:44,height:44)
                }.accessibilityLabel("切换收藏")
            }
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    if let cover = game.cover {
                        Image(uiImage:cover).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:245)
                            .background(.thinMaterial,in:RoundedRectangle(cornerRadius:18)).clipShape(RoundedRectangle(cornerRadius:18))
                    }
                    VStack(alignment:.leading,spacing:6) {
                        Text(game.titleZh).font(.title2.bold()).fixedSize(horizontal:false,vertical:true)
                        Text(game.titleJa).foregroundStyle(.secondary).font(.subheadline)
                        Text("\(game.engineName)   ·   \(String(game.year))   ·   \(game.width) × \(game.height)")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Color.accentColor)
                    }
                    if installed {
                        Button { model.start(game,encoding:encoding,variant:variant) } label: {
                            Label("启动游戏",systemImage:"play.fill").frame(maxWidth:.infinity,minHeight:36)
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                    }
                    HStack {
                        importMenu
                        if installed { saveMenu }
                    }.buttonStyle(.bordered).controlSize(.large)
                    if let zip = model.backup, zip.lastPathComponent.hasPrefix(game.id+"-") {
                        ShareLink(item:zip) { Label("导出刚才的 ZIP 备份",systemImage:"square.and.arrow.up") }
                    }
                    if !installed {
                        Text("选择自己拥有的 PC 游戏目录，或导入 ZIP、7z、RAR、ISO、MDF、BIN 数据轨。压缩包如有密码，请先解压。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if installed { settings }
                    Divider()
                    Text("作品简介").font(.headline)
                    Text(game.summaryZh).lineSpacing(5).textSelection(.enabled)
                    Text(game.tags.map { "#"+$0 }.joined(separator:"  ")).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.bottom,24)
            }
        }.padding(.horizontal,16)
        .onAppear {
            encoding = UserDefaults.standard.integer(forKey:game.id+".encoding")
            variant = UserDefaults.standard.string(forKey:game.id+".variant") ?? "auto"
        }
        .onChange(of:encoding) { UserDefaults.standard.set($0,forKey:game.id+".encoding") }
        .onChange(of:variant) { UserDefaults.standard.set($0,forKey:game.id+".variant") }
        .confirmationDialog("导入后会替换当前目录，旧目录保留在 Backups。",isPresented:$confirm,titleVisibility:.visible) {
            Button("继续选择文件") { picking = true }
        }
        .fileImporter(isPresented:$picking,allowedContentTypes:folder ? [.folder] : [.data]) { result in
            guard case .success(let url) = result else { return }
            let mode = kind, target = game
            model.perform("正在导入 \(game.titleZh)") { (try Storage.install(target,source:url,kind:mode),nil) }
        }
    }
    private func choose(_ mode: Storage.ImportKind, directory: Bool) {
        kind = mode
        folder = directory
        if installed { confirm = true } else { picking = true }
    }
    private var importMenu: some View {
        Menu {
            Button("游戏文件夹") { choose(.game,directory:true) }
            Button("游戏压缩包或光盘镜像") { choose(.game,directory:false) }
            if installed {
                Divider()
                Button("补丁文件夹") { choose(.patch,directory:true) }
                Button("补丁压缩包") { choose(.patch,directory:false) }
            }
        } label: { Label("导入",systemImage:"folder.badge.plus").frame(maxWidth:.infinity) }
    }
    private var saveMenu: some View {
        Menu {
            Button("备份为 ZIP") {
                let target = game
                model.perform("正在备份") { ("已保存到 Backups，可通过分享按钮导出。",try Storage.saveZip(target)) }
            }
            Button("从 ZIP 恢复") { choose(.saves,directory:false) }
            Button("从目录恢复") { choose(.saves,directory:true) }
        } label: { Label("存档",systemImage:"archivebox").frame(maxWidth:.infinity) }
    }
    private var settings: some View {
        VStack {
            HStack {
                Text("文字编码")
                Spacer()
                Picker("编码",selection:$encoding) {
                    Text("自动").tag(0)
                    Text("GBK").tag(1)
                    Text("Shift-JIS").tag(2)
                    Text("UTF-8").tag(3)
                }.labelsHidden()
            }
            if !game.variants.isEmpty {
                HStack {
                    Text("版本")
                    Spacer()
                    Picker("版本",selection:$variant) {
                        Text("自动").tag("auto")
                        Text("原版").tag("base")
                        ForEach(game.variants,id:\.self) { Text($0) }
                    }.labelsHidden()
                }
            }
            Text("轻点确认，双指轻点取消，按住拖动。展开时点菜单可显示手柄，半折时画面与按键自动分开。")
                .font(.footnote).foregroundStyle(.secondary)
        }.padding().background(.thinMaterial,in:RoundedRectangle(cornerRadius:14))
    }
}

struct About: View {
    @Environment(\.dismiss) var dismiss
    private let licenses = Storage.assets.appendingPathComponent("Licenses")
    var body: some View {
        NavigationStack {
            List {
                Text("ElfHub 1.1.23 · Duo \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")")
                Link("iPhone Duo 移植源码",destination:URL(string:"https://github.com/chankamman-dev/ElfHub-iPhoneDuo")!)
                Link("上游 ElfHub",destination:URL(string:"https://github.com/TomorrowX6/ElfHub")!)
                Text("仅用于自己合法拥有的本地游戏。游戏、存档、备份和截图可在「文件」的 ElfHub 目录中访问。")
                ForEach(((try? Storage.fm.contentsOfDirectory(atPath:licenses.path)) ?? []).sorted(),id:\.self) { file in
                    NavigationLink(file) {
                        ScrollView { Text((try? String(contentsOf:licenses.appendingPathComponent(file),encoding:.utf8)) ?? "").padding().textSelection(.enabled) }.navigationTitle(file)
                    }
                }
            }.navigationTitle("关于与许可").toolbar { Button("完成") { dismiss() } }
        }
    }
}
