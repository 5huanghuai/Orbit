import CoreGraphics

@main
struct ViewportChecks {
    static func main() {
        let displays = [
            CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1600),
            CGSize(width: 5120, height: 1440), CGSize(width: 1080, height: 1920),
            CGSize(width: 1280, height: 896), CGSize(width: 640, height: 400)
        ]
        let views = [
            CGSize(width: 1280, height: 900), CGSize(width: 900, height: 1280),
            CGSize(width: 951, height: 669), CGSize(width: 669, height: 951),
            CGSize(width: 466, height: 678), CGSize(width: 456, height: 669),
            CGSize(width: 669, height: 456), CGSize(width: 402, height: 874),
            CGSize(width: 874, height: 402), CGSize(width: 951, height: 398)
        ]
        var viewport = RemoteViewportState()
        for display in displays {
            for view in views {
                for fill in [true, false] {
                    viewport.sizeDesktop(fill: fill, viewSize: view, framebufferSize: display)
                    let bounds = CGRect(origin: .zero, size: view)
                    let base = viewport.displayedFrame(viewSize: view, framebufferSize: display)!
                    precondition(viewport.offset == .zero)
                    precondition(abs(base.midX - bounds.midX) < 0.001 && abs(base.midY - bounds.midY) < 0.001)
                    if fill {
                        precondition(base.insetBy(dx: -0.001, dy: -0.001).contains(bounds))
                    } else {
                        precondition(bounds.insetBy(dx: -0.001, dy: -0.001).contains(base))
                        for x in [0.5, display.width - 0.5] {
                            for y in [0.5, display.height - 0.5] {
                                let point = viewport.viewPoint(forFramebufferPoint: CGPoint(x: x, y: y),
                                                               viewSize: view, framebufferSize: display)!
                                precondition(bounds.contains(point))
                                let remote = viewport.framebufferPoint(for: point, viewSize: view, framebufferSize: display)!
                                precondition(abs(remote.x - x) < 0.001 && abs(remote.y - y) < 0.001)
                            }
                        }
                    }
                    let homeScale = viewport.scale
                    for factor in [1.0, 1.7, 3.0] {
                        viewport.zoom(by: factor, around: .zero, viewSize: view, framebufferSize: display)
                        for sx in [-1.0, 1.0] {
                            for sy in [-1.0, 1.0] {
                                viewport.pan(by: CGSize(width: sx * 100000, height: sy * 100000),
                                             viewSize: view, framebufferSize: display)
                                let frame = viewport.displayedFrame(viewSize: view, framebufferSize: display)!
                                let valid = frame.intersection(bounds)
                                precondition(abs(valid.width - min(view.width, frame.width)) < 0.001)
                                precondition(abs(valid.height - min(view.height, frame.height)) < 0.001)
                                let edge = CGPoint(x: sx > 0 ? 0 : view.width, y: sy > 0 ? 0 : view.height)
                                let scroll = viewport.edgeScrollTranslation(for: edge, viewSize: view,
                                                                             framebufferSize: display, elapsedTime: 0.03)
                                precondition(scroll == .zero)
                                let point = CGPoint(x: valid.minX + 2, y: valid.maxY - 2)
                                let remote = viewport.framebufferPoint(for: point, viewSize: view, framebufferSize: display)!
                                let back = viewport.viewPoint(forFramebufferPoint: remote, viewSize: view, framebufferSize: display)!
                                precondition(abs(back.x - point.x) < 0.001 && abs(back.y - point.y) < 0.001)
                            }
                        }
                    }
                    viewport.zoom(by: 0.001, around: .zero, viewSize: view, framebufferSize: display)
                    precondition(viewport.scale == homeScale && viewport.offset == .zero)
                }
            }
        }
        print("Viewport checks passed for \(displays.count * views.count * 2) sizing combinations.")
    }
}
