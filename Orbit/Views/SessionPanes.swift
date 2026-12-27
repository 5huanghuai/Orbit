import SwiftUI
import LocalAuthentication
import rootshellVNC

struct Viewport: Equatable {
    let size: CGSize
    let scale: CGFloat
}

/// All rectangles are in safe window coordinates.
struct SessionPanes: Equatable {
    let primary: CGRect
    let controls: CGRect?

    init(_ proxy: GeometryProxy) {
        var division: CGRect?
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            division = proxy.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed)
                .first(where: { $0.isActive })?.frame
        }
        #endif
        self.init(size: proxy.size, division: division)
    }

    init(size: CGSize, division: CGRect?) {
        let bounds = CGRect(origin: .zero, size: size)
        guard let division, bounds.intersects(division) else {
            primary = bounds
            controls = nil
            return
        }
        let gap = bounds.intersection(division)
        let first: CGRect
        let second: CGRect
        if gap.height > gap.width {
            first = bounds.divided(atDistance: gap.minX, from: .minXEdge).slice
            second = bounds.divided(atDistance: gap.maxX, from: .minXEdge).remainder
        } else {
            first = bounds.divided(atDistance: gap.minY, from: .minYEdge).slice
            second = bounds.divided(atDistance: gap.maxY, from: .minYEdge).remainder
        }
        // A keyboard or the edge of a resized window may cover one side.
        func fits(_ area: CGRect) -> Bool { area.width >= 280 && area.height >= 180 }
        if fits(first) && fits(second) {
            primary = first
            controls = second
        } else {
            primary = first.width * first.height >= second.width * second.height ? first : second
            controls = nil
        }
    }
}
