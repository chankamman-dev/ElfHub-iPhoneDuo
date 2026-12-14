import Foundation

@main struct DiscTests {
    static func main() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:temp,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:temp) }
        var data = Data(repeating:0,count:512*2048)
        data.replaceSubrange(32768..<32775,with:[1]+Array("CD001".utf8)+[1])
        data[32768+81] = 2
        data[100] = 0x88
        data[512*2048-1] = 0xcc
        for (stride,offset) in Disc.formats {
            for lead in [0,150] {
                let dir = temp.appendingPathComponent("\(stride)-\(offset)-\(lead)")
                try fm.createDirectory(at:dir,withIntermediateDirectories:true)
                let url = dir.appendingPathComponent("track.bin")
                var track = Data(repeating:0,count:lead*stride)
                for i in 0..<512 {
                    track.append(Data(repeating:0,count:offset))
                    track.append(data[(i*2048)..<((i+1)*2048)])
                    track.append(Data(repeating:0,count:stride-offset-2048))
                }
                try track.write(to:url)
                let result = try Data(contentsOf:Disc.prepare(url,in:dir))
                precondition(result == data)
            }
        }
        print("PASS 12 disc track layouts")
    }
}
