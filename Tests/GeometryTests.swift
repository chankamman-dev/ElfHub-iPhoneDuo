import Foundation
import CoreGraphics

@main struct LayoutChecks {
    static func main() {
        var count = 0
        for (width,height) in [(320,568),(375,812),(669,951),(951,669),(844,390),(1024,768),(408,320),(1366,1024)] {
            let w = CGFloat(width), h = CGFloat(height)
            let bounds = CGRect(x: 8,y: 24,width: w-24,height: h-50)
            let cams = [CGRect(x: w-62,y: 0,width: 55,height: 52)]
            let folds: [[CGRect]] = [[], [CGRect(x: w/2-20,y: 0,width: 40,height: h)],
                                      [CGRect(x: 0,y: h/2-20,width: w,height: 40)]]
            for fold in folds {
                let r = Regions(safe: bounds, divisions: fold, occlusions: cams)
                func check(_ rect: CGRect) {
                    precondition(!rect.isEmpty && bounds.insetBy(dx: -0.01,dy: -0.01).contains(rect))
                    for obstacle in fold + cams { precondition(rect.intersection(obstacle).isEmpty) }
                }
                check(r.library.0)
                if let d = r.library.1 { check(d) }
                for canvas in [CGSize(width:640,height:400), CGSize(width:800,height:600),CGSize(width:1280,height:720)] {
                    for show in [true,false] {
                        for swap in [true,false] {
                            let (image, controls, separate) = r.game(canvas:canvas, showPad:show, swap:swap)
                            check(image)
                            check(controls)
                            if separate { precondition(image.intersection(controls).width < 0.001 || image.intersection(controls).height < 0.001) }
                            precondition(abs(image.width/image.height - canvas.width/canvas.height)<0.0001)
                            precondition(Regions.pixel(CGPoint(x:image.maxX,y:image.midY), frame:image, source:canvas)==nil)
                            for i in 0...100 {
                                let x = floor((canvas.width-1)*CGFloat(i)/100)
                                let y = floor((canvas.height-1)*CGFloat(100-i)/100)
                                let p = CGPoint(x:image.minX+(x+0.5)*image.width/canvas.width,y:image.minY+(y+0.5)*image.height/canvas.height)
                                precondition(Regions.pixel(p, frame:image, source:canvas)==CGPoint(x:x,y:y))
                            }
                            count += 1
                        }
                    }
                }
            }
        }
        print("PASS \(count) layouts, \(count*101) touch round trips")
    }
}
