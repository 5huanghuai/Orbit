// swiftc -O Art/Horizon.swift -o .build/horizon && .build/horizon
import Foundation
import CoreGraphics
import ImageIO

typealias Light = SIMD3<Double>
func rgb(_ c: Int) -> Light { Light(Double(c >> 16), Double((c >> 8) & 255), Double(c & 255)) }
func clamp(_ x: Double) -> Double { max(0, min(1, x)) }
func blend(_ a: Light, _ b: Light, _ t: Double) -> Light { a + (b - a) * clamp(t) }
func smooth(_ v: Double) -> Double { let t = clamp(v); return t*t*(3 - 2*t) }
func sq(_ v: Double) -> Double { v * v }
func glow(_ v: Double) -> Double { exp(-sq(v)) }
func shade(_ x: Double, _ y: Double, night: Bool) -> Light {
    func tone(_ day: Int, _ dark: Int) -> Light { rgb(night ? dark : day) }
    let mist = tone(0xf6fbff, 0x061126)
    var sky = blend(tone(0xbddffa, 0x0b2543), mist, smooth(y * 2.9 + x * 0.29))
    sky = blend(sky, tone(0x97cfff,0x173571), 0.77 * glow((x-1.16)/0.74) * glow((y-0.44)/0.37))
    sky = blend(sky, tone(0xbdd9ff,0x191440), glow((y-0.59)/0.23) * glow(x/0.60))
    sky = blend(sky, tone(0x68a3ff,0x0a2f7b), smooth((y-0.51)/0.47))
    // An arc seen edge-on. The spectral highlights tighten at grazing angles.
    let orbit = 0.755 - 0.16 * x - 0.33 * pow(x, 3.6)
    let ridge = 0.825 - 0.07 * x - 0.18 * pow(x, 3)
    let sun = glow((x-0.735)/0.34)
    let a = y - orbit
    let b = y - ridge
    sky = blend(sky, tone(0xf3fbff,0x1368ea), glow(a/0.082) * (0.88 - 0.56*x))
    sky = blend(sky, tone(0xf0e9ff,0x422b98), glow((y-0.61+0.10*x)/0.114) * glow(x/0.7))
    var face = blend(tone(0x73ecff,0x0097ed), tone(0x1576f9,0x0641d5), smooth(a/(0.068+0.24*sq(x))))
    face = blend(face, tone(0x4357ed,0x2925a8), smooth(a/0.16) * glow((x-0.67)/0.44))
    face = blend(face, tone(0xfff8fe,0x1e61c6), smooth(a/0.15)*glow((x-1.08)/0.32))
    face = blend(face, tone(0xc8ffff,0x6cdffe), glow(a/(0.011+sq(x)*0.045)) * (0.7+0.3*sun))
    face = blend(face, tone(0xe3faff,0x324efd), glow((a-0.041-x*x*0.106)/(0.025+0.036*x)) * 0.49)
    sky = blend(sky, face, smooth(a/(0.003+0.013*x*x)+0.5))
    sky = blend(sky, tone(0xffffff,0xabfaff), glow(a/0.0011)*0.78)
    // Second refracting surface and a ribbon of reflected sky.
    let edge = y - (0.810 - 0.136*x - 0.195*sq(x))
    sky = blend(sky, tone(0xe9ffff,0x77e6ff), glow((edge+0.002)/0.008)*(0.35+0.49*sun))
    sky = blend(sky, tone(0xa5d0ff,0x1846ff), glow((edge-0.01)/0.036)*0.66)
    sky = blend(sky, tone(0xf8fbff,0x80bbff), glow(edge/0.0012)*0.54)
    sky = blend(sky, tone(0x414ae3,0x21177f), glow((b+0.006)/0.042)*0.52)
    var deep = blend(tone(0xa7deff,0x236aff), tone(0x617afc,0x162298), smooth(0.56*x+2.4*b))
    deep = blend(deep, tone(0xe6ceff,0x5932ce), glow((x-0.88)/0.38) * glow(b/0.08))
    deep = blend(deep, tone(0x2789ff,0x082466), smooth((b-0.015)/0.14))
    deep = blend(deep, tone(0x82eaff,0x0185ae), glow(x/0.59)*smooth(b*8))
    sky = blend(sky, deep, smooth((b+0.002)/0.004))
    sky = blend(sky, tone(0xecfdff,0x82c6ff), glow(b/0.0015)*0.86)
    let near = y - (0.934 - 0.125*x - 0.19*sq(x))
    sky = blend(sky, tone(0x5056e9,0x0b0f51), smooth(near/0.048+0.43) * (0.35+0.62*x))
    sky = blend(sky, tone(0x6c9fff,0x1551e5), glow((near-0.041)/0.065)*0.58)
    sky = blend(sky, tone(0x9bd6ff,0x426cff), glow(near/0.004)*0.62)
    sky = blend(sky, tone(0x372ac1,0x030722), smooth((y-0.805)*4.1) * (0.35+0.75*x))
    return sky
}

let root = URL(fileURLWithPath: "Orbit/Assets.xcassets/Horizon.imageset")
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let w = 1620, h = 2400
for night in [false, true] {
    var pixels = [UInt8](repeating: 255, count: 4*w*h)
    var seed = UInt32(1482)
    for j in 0..<h {
        let y = Double(j)/Double(h)
        for i in 0..<w {
            let px = shade(Double(i)/Double(w), y, night: night)
            seed = 1664525 &* seed &+ 1013904223
            let grain = (Double(seed)/Double(UInt32.max)-0.5)*2.8
            for k in 0...2 { pixels[(j*w+i)*4+k] = UInt8(clamping: Int(px[k]+grain+0.5)) }
        }
    }
    let img = CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:4*w,
                      space:CGColorSpace(name:CGColorSpace.sRGB)!,
                      bitmapInfo:CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                      provider:CGDataProvider(data:Data(pixels) as CFData)!, decode:nil,shouldInterpolate:true,intent:.defaultIntent)!
    let file = root.appendingPathComponent(night ? "Night.jpg" : "Day.jpg")
    let writer = CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(writer,img,[kCGImageDestinationLossyCompressionQuality:0.96] as CFDictionary)
    precondition(CGImageDestinationFinalize(writer))
}
try """
{
  "images": [
    {"filename":"Day.jpg", "idiom":"universal"},
    {"filename":"Night.jpg", "idiom":"universal", "appearances":[{"appearance":"luminosity","value":"dark"}]}
  ],
  "info":{"author":"xcode","version":1}
}
""".write(to: root.appendingPathComponent("Contents.json"), atomically:true, encoding:.utf8)
