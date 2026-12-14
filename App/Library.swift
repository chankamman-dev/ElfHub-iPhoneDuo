import SwiftUI

final class Library: ObservableObject {
    @Published var regions = Regions(safe:.zero)
    @Published var selection: Game?
    @Published var query = ""
    @Published var filter = "全部"
    @Published var order = "默认"
    @Published var installed = Set<String>()
    @Published var favorites = Set(UserDefaults.standard.stringArray(forKey:"favorites") ?? [])
    @Published var busy: String?
    @Published var message: String?
    @Published var recent = UserDefaults.standard.stringArray(forKey:"recent") ?? []
    @Published var backup: URL?
    var play: ((Launch) -> Void)?
    var matches: [Game] {
        let needle = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let rows = Game.catalogue.filter { game in
            let pass = filter == "全部" || filter == game.engineName || (filter == "已安装" && installed.contains(game.id)) ||
                (filter == "收藏" && favorites.contains(game.id))
            if !pass || needle.isEmpty { return pass }
            return ([game.titleZh,game.titleJa,game.id]+game.keywords+game.tags).contains { $0.localizedCaseInsensitiveContains(needle) }
        }
        switch order {
        case "最近游玩": return rows.sorted { (recent.firstIndex(of:$0.id) ?? 999) < (recent.firstIndex(of:$1.id) ?? 999) }
        case "发行年份": return rows.sorted { $0.year > $1.year }
        case "名称": return rows.sorted { $0.titleZh.localizedStandardCompare($1.titleZh) == .orderedAscending }
        default: return rows
        }
    }
    func refresh() {
        installed = Set(Game.catalogue.filter { Storage.exists(Storage.folder("Games",$0.id)) }.map(\.id))
        if Game.catalogue.isEmpty { message = "未能读取目录资源，请检查安装包。" }
    }
    func favorite(_ game: Game) {
        if !favorites.insert(game.id).inserted { favorites.remove(game.id) }
        UserDefaults.standard.set(Array(favorites),forKey:"favorites")
    }
    func start(_ game: Game, encoding: Int, variant: String) {
        guard busy == nil else { return }
        let files = Storage.folder("Games",game.id), saves = Storage.folder("Saves",game.id)
        do { try Storage.create(saves) } catch { message = error.localizedDescription; return }
        recent.removeAll { $0 == game.id }
        recent.insert(game.id,at:0)
        UserDefaults.standard.set(recent,forKey:"recent")
        play?(Launch(game:game,files:files,saves:saves,encoding:encoding,identifier:game.identifier(at:files,override:variant)))
    }
    func perform(_ label: String, job: @escaping () throws -> (String,URL?)) {
        guard busy == nil else { return }
        busy = label
        backup = nil
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try job() }
            DispatchQueue.main.async {
                self.busy = nil
                self.refresh()
                switch result {
                case .success(let value): self.message = value.0; self.backup = value.1
                case .failure(let error): self.message = error.localizedDescription
                }
            }
        }
    }
}
