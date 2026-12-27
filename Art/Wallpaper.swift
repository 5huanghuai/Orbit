// swiftc -O Art/Wallpaper.swift -o .build/wallpaper && .build/wallpaper
import Foundation
import CoreGraphics
import ImageIO

typealias RGB = SIMD3<Double>
func rgb(_ hex: Int) -> RGB { RGB(Double(hex >> 16), Double(hex >> 8 & 255), Double(hex & 255)) }
func sat(_ f: Double) -> Double { min(1, max(0, f)) }
func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB { a + (b - a) * sat(t) }
func smooth(_ x: Double) -> Double { let t = sat(x); return t*t*(3-2*t) }
func sq(_ x: Double) -> Double { x*x }
func bell(_ x: Double) -> Double { exp(-x*x) }
func sample(_ stops: [Int], _ t: Double) -> RGB {
    let s = sat(t) * Double(stops.count - 1)
    let i = min(stops.count - 2, Int(s))
    return mix(rgb(stops[i]), rgb(stops[i+1]), s-Double(i))
}

struct Palette {
    let name: String
    let sky: [Int]
    let crest: [Int]
    let bed: [Int]
    let glint: Int
}

let colors = [
    Palette(name: "Pacific", sky: [0x096edc,0x56c5ff,0xbef4ff,0xffe6c1,0xf6a06b],
            crest: [0xe9ffff,0x73edff,0x00b5ff,0x166dfd,0x0d35c3,0x09074d],
            bed: [0x00d6ff,0x004fea,0x160d92,0x050948], glint: 0xbffbff),
    Palette(name: "Petal", sky: [0x3c0c7b,0x9a2291,0xf362a3,0xff9e74,0xffdc98],
            crest: [0xffdfaf,0xff9b96,0xff4d8c,0xf21868,0x941388,0x3b0f70],
            bed: [0xff66b1,0xc70055,0x72065b,0x250639], glint: 0xffd6cd),
    Palette(name: "Iris", sky: [0x120964,0x4432e7,0x967efa,0xffbcfc,0xff7092],
            crest: [0xffe8fc,0xe4b7ff,0xab67ff,0x7030ec,0x4012c6,0x13077c],
            bed: [0x8b87ff,0x431cd2,0x102295,0x190649], glint: 0xfcdfff),
    Palette(name: "Jade", sky: [0x037381,0x36d4e5,0xb4ffdb,0xfbe67c,0xffc375],
            crest: [0xf7ffb3,0x96fba4,0x27e4b7,0x0a9f91,0x04678a,0x003941],
            bed: [0x52f8e4,0x016f8c,0x004568,0x071b33], glint: 0xc1fff6)
]

// Height fields with independent reflected, refracted and edge-light bands.
func glass(_ x: Double, _ y: Double, _ n: Int) -> RGB {
    let p = colors[n]
    let u = n % 2 == 0 ? x : 1 - x
    let v = y + 0.08 * sin(3.8*u + Double(n))
    var c = sample(p.sky, v*1.4 + 0.08*u)
    let a = 0.93 - 0.81*u - 0.14*sin(u*4.3 - 1.3 + Double(n)*0.43)
    let b = 0.66 - 0.24*cos(u*3.1) - 0.21*u
    let d = 0.77 - 0.52*u + 0.17*sin(u*5.0 - 0.28)
    let edge = min(a,b)
    let beam = bell((v-edge)/0.12)
    c = mix(c, rgb(p.glint), beam*0.35)
    let q = v-b
    let mist = sample(p.crest, 0.4 + 0.65*u + q)
    c = mix(c, mist, smooth(q/0.10+0.5))
    for i in 0..<6 {
        let t = Double(i)/5
        let start = 0.17-t*0.23
        let curve = a + start * (1.2 - cos(3.2*u+0.4)) - t*0.27*sin(3.7*u-0.9)
        let h = v - curve
        let depth = abs(h) / (0.12 + sq(1-u)*0.32 + 0.17*t)
        let light = smooth(h * (70+100*t) + 0.5) * (0.2 + 0.35*t)
        let tone = sample(p.crest, 0.10+0.56*depth+0.3*sin(5.1*u+1.7*t) + 0.4*t)
        c = mix(c, tone, light)
        c += RGB(repeating: 24 * bell(depth*16) * (0.5 + 0.5*t))
    }
    let k = v-d
    var body = sample(p.crest, 0.52 + k*1.1 - 0.44*u + 0.18*sin(u*4 - 1.3))
    body = mix(body, rgb(p.glint), 0.38*bell((k-0.02)/0.035))
    body = mix(body, sample(p.bed, 0.57 + 0.44*sin(3.9*u - 0.45) - 1.1*k), smooth((k-0.018)/0.17))
    c = mix(c, body, smooth(k*135+0.5))
    let line = v - (0.75 + 0.10*cos(4*u+0.7)-0.48*u*u)
    c = mix(c, sample(p.bed, (0.25+0.5*u)+0.18*sin(2*u-6*line)), 0.67*smooth(line*20+0.5))
    let edge2 = y - (0.66 + 0.19*sin(4.9*u-1.4)+0.07*u)
    c = mix(c, sample(p.crest, 0.27 + 0.6*u + 1.3*edge2), 0.88*smooth(edge2*15+0.5)*(1-u))
    return c
}

func hash(_ n: Int) -> Double {
    var x = UInt32(truncatingIfNeeded: n)
    x ^= x >> 16; x &*= 0x7feb352d; x ^= x >> 15; x &*= 0x846ca68b; x ^= x >> 16
    return Double(x) / 4294967296
}
func noise(_ x: Double, _ y: Double) -> Double {
    let i = Int(floor(x)), j = Int(floor(y)), s = smooth(x-floor(x)), t = smooth(y-floor(y))
    let a = i + 8191*j
    return (1-t) * (hash(a)*(1-s)+hash(a+1)*s) + t * (hash(a+8191)*(1-s)+hash(a+8192)*s)
}
func rough(_ x: Double, _ y: Double, _ count: Int = 7) -> Double {
    var u = x, v = y, a = 0.5, result = 0.0
    for _ in 0..<count {
        result += a*(noise(u,v)-0.5)
        (u,v) = (u*1.78+v*1.05,v*1.78-u*1.05)
        a *= 0.54
    }
    return result
}

let vistas = [
    Palette(name:"Sierra", sky:[0x5e5499,0xce8899,0xffb481,0xffdfac], crest:[0xff9a5f,0xdc6871,0x7b477e,0x442461,0x261645,0x0e112d],bed:[0xffb487,0x432a71,0x1f1648],glint:0xffdf85),
    Palette(name:"Alpine", sky:[0x07247a,0x2f75d8,0xfba69f,0xffddd1], crest:[0xdee3ff,0x858edb,0x433f91,0x20255c,0x1c1a49,0x0e1029],bed:[0x8b9dff,0x3b76d7,0x071640],glint:0xff9982),
    Palette(name:"Inlet", sky:[0x0b556e,0x74cfd5,0xffc297,0xffe5ba], crest:[0x69baa7,0x27808a,0x155272,0x0a4857,0x0c2638,0x061725],bed:[0x73d4cc,0x118798,0x093553],glint:0xffcc93),
    Palette(name:"Sonora", sky:[0x5b2692,0xd34485,0xfd7043,0xffcd8d], crest:[0xf88642,0xfd563d,0xb72248,0x821b5a,0x491a54,0x201547],bed:[0xff786e,0xc52240,0x5e1a61],glint:0xffaf74)
]

func scenery(_ x: Double, _ y: Double, _ n: Int) -> RGB {
    let p = vistas[n], k = Double(n), s = n % 2 == 0 ? 0.66 : 0.34
    let r = hypot((x-s)*1.34, y-0.36)
    let haze = rough(x*4, y*18+42*k)
    var c = sample(p.sky, y*1.63 + haze*0.095)
    c = mix(c, rgb(0xffe8ac), 0.77*exp(-r*6))
    c = mix(c, rgb(0xfff9d8), smooth((0.048-r)*450))
    for j in 0..<7 {
        let layer = Double(j), near = layer/6
        let taper = abs(x-s+0.13*sin(5*layer))
        let h = rough(x*3.6 + k*87, layer*32 + 19, 9)
        let ridge = 0.50 + 0.51*near - taper*(0.43 + 0.09*sin(k+layer)) + h*0.16
            + 0.052*cos(6*x+layer*2.7+k) + 0.022*cos(14*x + k)
        let z = y-ridge
        if z < 0 { continue }
        var color = sample(p.crest, 0.17+0.75*near+0.11*h)
        color = mix(color, rgb(p.glint), min(0.45,0.33*exp(-taper*4)*(1-near) + z*0.63*(1-near)))
        color += RGB(repeating: 11*h+2*haze)
        if j==0 && n==1 {
            let snow = smooth((0.44-y+rough(x*30,y*13)*0.08-0.55*z)*70)
            color = mix(color, rgb(0xffd5d7), snow*0.85)
        }
        if (n == 2 || n == 1) && y > 0.602 && j<5 {
            let water = (y-0.602)*2.6
            let ripples = rough(x*15,y*320,4)
            color = sample(p.bed, water + 0.11*ripples)
            color = mix(color, rgb(p.glint), (0.84-0.75*water)*bell((x-s+0.08*ripples)/(0.20+0.1*water)))
            color += RGB(repeating: 28*ripples)
        }
        c = color
    }
    return c
}

let width = 960, height = 720
let folder = URL(fileURLWithPath: "Orbit/Assets.xcassets")
for (i,palette) in (colors+vistas).enumerated() {
    var bytes = [UInt8](repeating: 255, count: 4*width*height)
    for y in 0..<height {
        for x in 0..<width {
            let at = (y*width+x)*4
            let u = Double(x)/Double(width), v = Double(y)/Double(height)
            let color = i<4 ? glass(u,v,i) : scenery(u,v,i-4)
            let grain = (hash(at) - 0.5)*(i<4 ? 3.5 : 7)
            for j in 0..<3 { bytes[at+j] = UInt8(clamping: Int(color[j]+grain+0.5)) }
        }
    }
    let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                        bytesPerRow: width*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                        provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil,
                        shouldInterpolate: true, intent: .defaultIntent)!
    let dir = folder.appendingPathComponent(palette.name+".imageset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let destination = CGImageDestinationCreateWithURL(dir.appendingPathComponent("Cover.jpg") as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
    precondition(CGImageDestinationFinalize(destination))
    try #"{"images":[{"filename":"Cover.jpg","idiom":"universal"}],"info":{"author":"xcode","version":1}}"#.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}
