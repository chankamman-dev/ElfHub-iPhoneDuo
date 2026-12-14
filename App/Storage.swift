import Foundation
import UIKit

struct Game: Decodable, Identifiable {
    let id, titleZh, titleJa, summaryZh, coverResName: String
    let ai5GameId: String?
    let width, height, year, engine: Int
    let tags, keywords: [String]
    var engineName: String { "AI\(engine)WIN" }
    var variants: [String] {
        ["yuno": ["yuno-eng"], "shangrlia": ["shangrlia2"],
         "doukyuusei2": ["doukyuusei2-dl"], "kisaku": ["kisaku-anim"]][id] ?? []
    }
    func identifier(at root: URL, override: String) -> String {
        if engine == 6 { return id }
        if variants.contains(override) { return override }
        let base = ai5GameId ?? id
        guard !variants.isEmpty && override != "base" else { return base }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: root.path))?.map { $0.lowercased() } ?? []
        switch id {
        case "yuno" where files.contains("ai5eng.exe") || files.contains("ai5eng.ini"): return "yuno-eng"
        case "shangrlia" where files.contains(where: { $0.contains("shangrlia2") }): return "shangrlia2"
        case "kisaku" where !files.contains("mes.dat") && files.contains(where: { $0.hasSuffix(".g24") || $0.hasSuffix(".akb") }): return "kisaku-anim"
        default: return base
        }
    }
    static let catalogue: [Game] = {
        let data = try? Data(contentsOf: Storage.assets.appendingPathComponent("Catalog.json"))
        return (try? JSONDecoder().decode([Game].self, from: data ?? Data())) ?? []
    }()
    var cover: UIImage? { UIImage(contentsOfFile: Storage.assets.appendingPathComponent(coverResName+".webp").path) }
}

struct Launch {
    let game: Game
    let files, saves: URL
    let encoding: Int
    let identifier: String
}

struct StorageError: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

enum Storage {
    static let fm = FileManager.default
    static let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let assets = Bundle.main.bundleURL.appendingPathComponent("Resources")
    static func folder(_ name: String, _ id: String) -> URL {
        documents.appendingPathComponent(name,isDirectory:true).appendingPathComponent(id,isDirectory:true)
    }
    static func create(_ url: URL) throws {
        try fm.createDirectory(at:url,withIntermediateDirectories:true)
    }
    static func exists(_ url: URL) -> Bool { fm.fileExists(atPath:url.path) }

    static func gameRoot(_ source: URL) throws -> URL {
        var queue = [(source,0)]
        var best: (URL,Int)?
        var scanned = 0
        while !queue.isEmpty && scanned < 300 {
            let (dir,level) = queue.removeFirst()
            scanned += 1
            let names = try fm.contentsOfDirectory(atPath:dir.path)
            var score = 0
            for name in names {
                let lower = name.lowercased()
                if ["start.mes","main.mes","mes.arc","mes.dat","mes_chs.arc","mes_cn.arc","start.m"].contains(lower) { score += 12 }
                if lower.hasPrefix("ai5win") || lower.hasPrefix("ai6win") || lower.hasPrefix("ai5eng") { score += 6 }
                if lower.hasSuffix(".arc") || lower.hasSuffix(".mes") { score += 2 }
            }
            if score > (best?.1 ?? 0) { best = (dir,score) }
            if score >= 12 { break }
            if level < 5 && names.count < 3000 {
                for name in names where !name.hasPrefix(".") && name != "__MACOSX" {
                    let url = dir.appendingPathComponent(name)
                    if (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true {
                        queue.append((url,level+1))
                    }
                }
            }
        }
        guard let root = best?.0 else { throw StorageError("没有找到可识别的游戏文件。请选包含 ARC、MES 或 AI5WIN / AI6WIN 配置的目录。") }
        return root
    }

    static func checkedFiles(_ dir: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey,.isDirectoryKey,.isSymbolicLinkKey]
        var failed = false
        guard let list = fm.enumerator(at:dir,includingPropertiesForKeys:Array(keys),errorHandler:{ _,_ in failed = true; return false }) else {
            throw StorageError("无法读取目录。")
        }
        var files = [URL]()
        for case let url as URL in list {
            let values = try url.resourceValues(forKeys:keys)
            guard values.isSymbolicLink != true && (values.isRegularFile == true || values.isDirectory == true) else {
                throw StorageError("目录中含有链接或特殊文件。")
            }
            if values.isRegularFile == true { files.append(url) }
        }
        guard !failed && !files.isEmpty else { throw StorageError("目录为空或有文件读取失败。") }
        return files
    }

    enum ImportKind { case game, saves, patch }
    // All moves below are on the same application volume. Preserve the old tree even on success.
    static func replace(_ target: URL, with staged: URL, backup: URL) throws {
        try create(target.deletingLastPathComponent())
        let hadOld = exists(target)
        if hadOld {
            try create(backup.deletingLastPathComponent())
            try fm.moveItem(at:target,to:backup)
        }
        do { try fm.moveItem(at:staged,to:target) }
        catch {
            if hadOld { try fm.moveItem(at:backup,to:target) }
            throw error
        }
    }
    static func install(_ game: Game, source: URL, kind: ImportKind) throws -> String {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let transaction = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try create(transaction)
        defer { try? fm.removeItem(at:transaction) }
        let tree = transaction.appendingPathComponent("Import")
        let attrs = try source.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard attrs.isSymbolicLink != true else { throw StorageError("不能导入链接。") }
        if attrs.isDirectory == true {
            try fm.copyItem(at:source,to:tree)
        } else {
            try create(tree)
            let input = try Disc.prepare(source,in:transaction)
            let free = try transaction.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
            let result = elf_unpack(input.path,tree.path,max(0,(free ?? 32_000_000_000) - 128_000_000))
            guard result == 0 else {
                throw StorageError(result == -2 ? "可用空间不足。" : "未能解压。请检查压缩格式、密码、重复文件或不安全路径。")
            }
        }
        let files = try checkedFiles(tree)
        let data = folder("Games",game.id), saves = folder("Saves",game.id)
        let archive = folder("Backups",game.id).appendingPathComponent("\(kind)-\(UUID().uuidString)")
        switch kind {
        case .game:
            let root = try gameRoot(tree)
            try replace(data,with:root,backup:archive)
            return "游戏已导入，存档单独保留。"
        case .saves:
            try replace(saves,with:tree,backup:archive)
            return "存档已恢复，原目录保留在 Backups。"
        case .patch:
            guard exists(data) else { throw StorageError("请先导入游戏。") }
            let merged = transaction.appendingPathComponent("Merged")
            _ = try checkedFiles(data)
            try fm.copyItem(at:data,to:merged)
            for file in files {
                let relative = file.pathComponents.dropFirst(tree.pathComponents.count)
                guard !relative.contains(".."), !relative.isEmpty else { throw StorageError("补丁路径异常。") }
                let dest = relative.reduce(merged) { $0.appendingPathComponent($1) }
                try create(dest.deletingLastPathComponent())
                if exists(dest) {
                    guard try dest.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else {
                        throw StorageError("补丁文件与原目录冲突。")
                    }
                    try fm.removeItem(at:dest)
                }
                try fm.copyItem(at:file,to:dest)
            }
            try replace(data,with:merged,backup:archive)
            return "已应用补丁，先前版本保留在 Backups。"
        }
    }

    static func saveZip(_ game: Game) throws -> URL {
        let src = folder("Saves",game.id)
        guard exists(src), !(try checkedFiles(src)).isEmpty else { throw StorageError("这个游戏还没有存档。") }
        let dir = folder("Backups",game.id)
        try create(dir)
        let target = dir.appendingPathComponent("\(game.id)-\(UUID().uuidString).zip")
        guard elf_zip(src.path,target.path) == 0 else {
            try? fm.removeItem(at:target)
            throw StorageError("存档打包失败。")
        }
        return target
    }
}
