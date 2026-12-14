import Foundation

enum Disc {
    // Data track layouts used by ISO, Mode 1, Mode 2 Form 1 and images with subchannel bytes.
    static let formats = [(2048,0),(2336,8),(2352,16),(2352,24),(2448,16),(2448,24)]
    static func prepare(_ url: URL, in scratch: URL) throws -> URL {
        guard ["iso","mdf","bin","img"].contains(url.pathExtension.lowercased()) else { return url }
        let input = try FileHandle(forReadingFrom:url)
        defer { try? input.close() }
        let length = try input.seekToEnd()
        let signature = Data("CD001".utf8)
        for pregap in [0,150] {
            for (stride,offset) in formats {
                let header = (pregap+16)*stride+offset
                guard length >= UInt64(header+2048) else { continue }
                try input.seek(toOffset:UInt64(header))
                guard let pvd = try input.read(upToCount:2048), pvd.count == 2048,
                      pvd[1..<6] == signature, pvd[6] == 1 else { continue }
                if stride == 2048 && pregap == 0 { return url }
                let start = UInt64(pregap*stride)
                var sectors = Int((length-start)/UInt64(stride))
                if pvd[0] == 1 {
                    let volume = (0..<4).reduce(0) { $0 | Int(pvd[80+$1]) << ($1*8) }
                    guard volume >= 17 && volume <= sectors else { throw CocoaError(.fileReadCorruptFile) }
                    sectors = volume
                }
                try input.seek(toOffset:start)
                let target = scratch.appendingPathComponent("track.iso")
                try Data().write(to:target,options:.withoutOverwriting)
                let output = try FileHandle(forWritingTo:target)
                defer { try? output.close() }
                while sectors > 0 {
                    let n = min(sectors,256)
                    guard let chunk = try input.read(upToCount:n*stride), chunk.count == n*stride else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    var block = Data(capacity:n*2048)
                    for i in 0..<n {
                        let index = i*stride+offset
                        block.append(chunk[index..<(index+2048)])
                    }
                    try output.write(contentsOf:block)
                    sectors -= n
                }
                return target
            }
        }
        return url
    }
}
