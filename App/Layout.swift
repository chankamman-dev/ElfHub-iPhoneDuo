import Foundation
import CoreGraphics

/// All coordinates are points local to the window. Source pixels are used only at the input boundary.
struct Regions: Equatable {
    var first: CGRect
    var second: CGRect?
    var folded: Bool

    init(safe: CGRect, divisions: [CGRect] = [], occlusions: [CGRect] = []) {
        func clear(_ area: CGRect) -> CGRect {
            var rect = area
            for obstacle in occlusions {
                let cut = obstacle.insetBy(dx: -4, dy: -4).intersection(rect)
                if cut.isNull || cut.isEmpty { continue }
                let options = [
                    CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: cut.minY - rect.minY),
                    CGRect(x: rect.minX, y: cut.maxY, width: rect.width, height: rect.maxY - cut.maxY),
                    CGRect(x: rect.minX, y: rect.minY, width: cut.minX - rect.minX, height: rect.height),
                    CGRect(x: cut.maxX, y: rect.minY, width: rect.maxX - cut.maxX, height: rect.height)
                ]
                if let best = options.max(by: { $0.width * $0.height < $1.width * $1.height }) { rect = best }
            }
            return rect
        }
        first = clear(safe)
        second = nil
        folded = false
        for fold in divisions {
            let cut = fold.insetBy(dx: -5, dy: -5).intersection(safe)
            if cut.isNull || cut.isEmpty { continue }
            var a = safe, b = safe
            if fold.height > fold.width {
                a.size.width = cut.minX - safe.minX
                b.origin.x = cut.maxX
                b.size.width = safe.maxX - cut.maxX
            } else {
                a.size.height = cut.minY - safe.minY
                b.origin.y = cut.maxY
                b.size.height = safe.maxY - cut.maxY
            }
            a = clear(a)
            b = clear(b)
            folded = true
            if min(a.width, b.width) >= 180 && min(a.height, b.height) >= 150 {
                first = a
                second = b
            } else {
                first = a.width * a.height > b.width * b.height ? a : b
            }
            break
        }
    }

    var library: (CGRect, CGRect?) {
        if folded || first.width < 620 || first.height < 400 { return (first, second) }
        let gap: CGFloat = 12
        let width = ((first.width - gap) * 0.5).rounded()
        let parts = first.divided(atDistance: width, from: .minXEdge)
        return (parts.slice, parts.remainder.divided(atDistance: gap, from: .minXEdge).remainder)
    }

    func game(canvas: CGSize, showPad: Bool, swap: Bool) -> (CGRect, CGRect, Bool) {
        if let second {
            let video = swap ? second : first
            return (Self.fit(canvas, video), swap ? first : second, true)
        }
        let ideal = Self.fit(canvas, first)
        let spareY = first.height - ideal.height
        let spareX = first.width - ideal.width
        if spareY >= 168 {
            let pair = first.divided(atDistance: min(274, spareY), from: .maxYEdge)
            return (Self.fit(canvas, pair.remainder), pair.slice, true)
        }
        if spareX >= 198 {
            let pair = first.divided(atDistance: min(288, spareX), from: swap ? .minXEdge : .maxXEdge)
            return (Self.fit(canvas, pair.remainder), pair.slice, true)
        }
        if showPad {
            let edge: CGRectEdge = first.width > first.height ? (swap ? .minXEdge : .maxXEdge) : .maxYEdge
            let dim = first.width > first.height ? first.width : first.height
            let pair = first.divided(atDistance: min(222, dim * 0.42), from: edge)
            return (Self.fit(canvas, pair.remainder), pair.slice, true)
        }
        // Keep a menu target in the margin whenever the original aspect ratio allows it.
        return (ideal, CGRect(x: swap ? first.minX : first.maxX - 44, y: first.minY, width: 44, height: 44), false)
    }
    static func fit(_ size: CGSize, _ rect: CGRect) -> CGRect {
        let scale = min(rect.width / max(size.width,1), rect.height / max(size.height,1))
        let w = scale * size.width, h = scale * size.height
        return CGRect(x: rect.midX - w/2, y: rect.midY - h/2, width: w, height: h)
    }
    static func pixel(_ p: CGPoint, frame: CGRect, source: CGSize) -> CGPoint? {
        guard frame.contains(p), p.x < frame.maxX, p.y < frame.maxY,
              !frame.isEmpty, source.width > 0, source.height > 0 else { return nil }
        return CGPoint(x: min(source.width - 1, floor((p.x - frame.minX) * source.width / frame.width)),
                       y: min(source.height - 1, floor((p.y - frame.minY) * source.height / frame.height)))
    }
}
