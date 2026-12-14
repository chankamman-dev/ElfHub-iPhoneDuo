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
            // AI5 System.Palette(0, color) followed by System.Wait(). Alternate between
            // blue and purple on real engine input. No commercial scripts are used.
            func colorAndWait(_ color: UInt8) -> [UInt8] {
                [0x0d,9,255,2,0,255,2,color,255,0, 0x0d,11,255,0]
            }
            let ai5: [UInt8] = colorAndWait(0x0c)+colorAndWait(0x69)+[0x0c,0,0,0,0]
            let program: [UInt8] = g.engine == 5 ? ai5 : [0,0,0,0,0x0a]+Array(text.utf8)+[0,0]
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
        var tapped = false
        var lastPixel = ""
        Timer.scheduledTimer(withTimeInterval:0.2,repeats:true) { [weak root] _ in
            guard let root else { return }
            let active = root.presentedViewController?.view ?? root.view!
            let r = active.contentRegions
            if let other = r.second, other.minY >= r.first.maxY { record("tabletop-"+(running?.id ?? "library"),"\(r)") }
            if let player = root.presentedViewController as? Player, let game = running {
                if let frame = player.surface.image {
                    let regions = player.view.contentRegions
                    if game.engine == 5, let data = frame.cgImage?.dataProvider?.data, let bytes = CFDataGetBytePtr(data) {
                        let pixel = "\(bytes[0]),\(bytes[1]),\(bytes[2]),\(bytes[3])"
                        if lastPixel != pixel {
                            lastPixel = pixel
                            print("AI5 BGRA \(pixel)")
                            record("pixel",pixel)
                        }
                        if bytes[0] == 204 && bytes[2] == 0 {
                            if !Storage.exists(path("blue")) { record("blue") }
                            if !tapped && Storage.exists(path("tap")) {
                                tapped = true
                                elf_input(1,320,200,0)
                                DispatchQueue.main.asyncAfter(deadline:.now()+0.14) { elf_input(2,320,200,0) }
                            }
                        } else if tapped && bytes[0] == 153 && bytes[2] == 102 && !Storage.exists(path("purple")) {
                            record("purple")
                        }
                    }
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
