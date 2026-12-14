#if targetEnvironment(simulator)
import UIKit

/// Operates only on an ephemeral simulator explicitly launched in CI with --exercise.
enum SimulatorChecks {
    static func run(_ root: HubController) {
        guard CommandLine.arguments.contains("--exercise") else { return }
        let doc = Storage.documents
        func path(_ name:String) -> URL { doc.appendingPathComponent(name) }
        func record(_ name:String, _ value:String = "ok") {
            try! Data(value.utf8).write(to:path(name),options:.atomic)
        }
        precondition(Game.catalogue.count == 44 && Game.catalogue.allSatisfy { $0.cover != nil })
        let yuno = Game.catalogue.first { $0.id == "yuno" }!
        let six = Game.catalogue.first { $0.id == "biniku" }!
        for g in [yuno,six] {
            let sample = path("sample-"+g.id)
            try! Storage.create(sample)
            let text = "ElfHub Duo   /   AI6WIN   /   触控与折叠测试"
            let program: [UInt8] = g.engine == 5 ? [0x0c,0,0,0,0] : [0,0,0,0,0x0a]+Array(text.utf8)+[0,0]
            try! Data(program).write(to:sample.appendingPathComponent("START.MES"))
            _ = try! Storage.install(g,source:sample,kind:.game)
        }
        do {
            let saves = Storage.folder("Saves",six.id)
            try Storage.create(saves)
            let mark = saves.appendingPathComponent("存档-test.dat")
            try Data("before".utf8).write(to:mark)
            let zip = try Storage.saveZip(six)
            try Data("after".utf8).write(to:mark)
            _ = try Storage.install(six,source:zip,kind:.saves)
            let bytes = try Data(contentsOf:mark)
            record("archive-check",bytes == Data("before".utf8) ? "ok" : "contents differ")
        } catch {
            record("archive-check",error.localizedDescription)
        }
        let stored = Storage.folder("Games",yuno.id)
        let entry = stored.appendingPathComponent("START.MES")
        let original = try! Data(contentsOf:entry)
        let patch = path("patch")
        try! Storage.create(patch)
        try! Data("test patch".utf8).write(to:patch.appendingPathComponent("patch.txt"))
        _ = try! Storage.install(yuno,source:patch,kind:.patch)
        let afterPatch = try! Data(contentsOf:entry)
        precondition(afterPatch == original && Storage.exists(stored.appendingPathComponent("patch.txt")))
        for bad in ["parent.zip","link.zip","absolute.zip"] {
            if Storage.exists(path(bad)) {
                let result = try? Storage.install(yuno,source:path(bad),kind:.saves)
                precondition(result == nil && !Storage.exists(Storage.folder("Saves",yuno.id)))
            }
        }
        record("ready")
        var running: Game?
        var lastReport = ""
        var rotated = false
        Timer.scheduledTimer(withTimeInterval:0.2,repeats:true) { [weak root] _ in
            guard let root else { return }
            let sideways = Storage.exists(path("rotate"))
            if rotated != sideways, let scene = root.view.window?.windowScene ?? root.presentedViewController?.view.window?.windowScene {
                rotated = sideways
                let target: UIInterfaceOrientationMask = sideways ? .portrait : .landscapeRight
                scene.requestGeometryUpdate(.iOS(interfaceOrientations:target)) { print("Rotation:", $0) }
            }
            if let player = root.presentedViewController as? Player, let game = running {
                if let frame = player.surface.image {
                    let regions = player.view.contentRegions
                    let value = "\(game.id) \(frame.size) \(regions) \(player.surface.frame)"
                    if value != lastReport {
                        record("frame-\(game.id)",value)
                        print(value)
                        lastReport = value
                    }
                }
                if Storage.exists(path("stop-"+game.id)) { player.stop() }
            } else if root.presentedViewController == nil {
                if let game = running {
                    record("returned-"+game.id,root.model.message ?? "ok")
                    running = nil
                }
                for game in [yuno,six] where Storage.exists(path("play-"+game.id)) && !Storage.exists(path("returned-"+game.id)) {
                    running = game
                    root.model.start(game,encoding:3,variant:"auto")
                }
            }
        }
    }
}
#endif
