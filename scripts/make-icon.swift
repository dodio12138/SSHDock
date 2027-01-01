// 画应用图标：三台机器里选中一台。
// 用法：swift scripts/make-icon.swift SSHDock/Assets.xcassets/AppIcon.appiconset
//
// 图形按 1024 的画布定尺寸，坐标从左上角算。16 和 32 单独画：去掉细节，边落在整像素上。

import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// 和系统图标一样曲率连续的圆角
func plate(inset: CGFloat) -> CGPath {
    let r = 512 - inset, path = CGMutablePath()
    for i in 0..<720 {
        let t = CGFloat(i) / 720 * 2 * .pi
        let point = CGPoint(x: 512 + r * copysign(pow(abs(cos(t)), 0.4), cos(t)), y: 512 + r * copysign(pow(abs(sin(t)), 0.4), sin(t)))
        i == 0 ? path.move(to: point) : path.addLine(to: point)
    }
    path.closeSubpath()
    return path
}

func draw(_ pixels: Int) -> Data {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let unit = CGFloat(pixels) / 1024
    c.translateBy(x: 0, y: CGFloat(pixels))
    c.scaleBy(x: unit, y: -unit)

    func fill(_ path: CGPath, _ top: UInt32, _ bottom: UInt32) {
        let box = path.boundingBox
        c.saveGState()
        c.addPath(path); c.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: [])
        c.restoreGState()
    }
    func shadow(_ path: CGPath, _ y: CGFloat, _ blur: CGFloat, _ alpha: CGFloat) {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -y * unit), blur: blur * unit, color: color(0x000000, alpha))
        c.addPath(path); c.setFillColor(color(0x2A303C)); c.fillPath()
        c.restoreGState()
    }
    func stroke(_ path: CGPath, _ paint: CGColor, _ width: CGFloat) {
        c.addPath(path)
        c.setStrokeColor(paint); c.setLineWidth(width); c.setLineCap(.round); c.setLineJoin(.round); c.strokePath()
    }
    func line(_ points: [(CGFloat, CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        return path
    }
    func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ paint: CGColor) {
        c.setFillColor(paint); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    if pixels <= 32 {
        let small = pixels == 16
        fill(plate(inset: 64), 0xF1F4F8, 0xCDD5E1)
        // 16 像素时一格是 64，32 像素时一格是 32
        let rows: [CGFloat] = small ? [256, 448, 640] : [224, 448, 672]
        for (index, y) in rows.enumerated() {
            let bar = rounded(CGRect(x: 192, y: y, width: 640, height: 128), 32)
            guard index == 1 else { fill(bar, 0x4A5263, 0x363D4B); continue }
            fill(bar, 0x2F6DF6, 0x1A52DC)
            c.setFillColor(color(0x8DFFBB))
            c.fill(small ? CGRect(x: 704, y: y, width: 64, height: 128) : CGRect(x: 704, y: y + 32, width: 64, height: 64))
            if !small { c.setFillColor(color(0xFFFFFF)); c.fill(CGRect(x: 256, y: y + 64, width: 160, height: 32)) }
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }

    let base = plate(inset: 100)
    shadow(base, 12, 26, 0.3)
    fill(base, 0xEEF1F6, 0xCDD5E1)
    c.saveGState()
    c.addPath(base); c.clip()
    stroke(base, color(0xFFFFFF, 0.55), 8)
    c.restoreGState()

    for (index, y) in [CGFloat(222), 428, 634].enumerated() {
        let bar = rounded(CGRect(x: 212, y: y, width: 600, height: 168), 40)
        shadow(bar, 18, 40, 0.3)
        index == 1 ? fill(bar, 0x2F6DF6, 0x1A49C4) : fill(bar, 0x4A5263, 0x2A303C)
        stroke(rounded(CGRect(x: 215, y: y + 3, width: 594, height: 162), 37), color(0xFFFFFF, 0.18), 5)
        if index == 1 {
            stroke(line([(276, y + 46), (314, y + 84), (276, y + 122)]), color(0xFFFFFF), 26)
            stroke(line([(331, y + 122), (380, y + 122)]), color(0xFFFFFF), 26)
            dot(738, y + 84, 20, color(0x7DFFB0))
        } else {
            stroke(line([(282, y + 66), (520, y + 66)]), color(0xFFFFFF, 0.38), 18)
            stroke(line([(282, y + 104), (450, y + 104)]), color(0xFFFFFF, 0.38), 18)
            dot(738, y + 84, 16, color(0xFFFFFF, 0.35))
        }
    }
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

var images: [String] = []
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
    let name = "icon-\(points)@\(scale)x.png"
    try draw(points * scale).write(to: folder.appending(path: name))
    images.append(#"    { "filename" : "\#(name)", "idiom" : "mac", "scale" : "\#(scale)x", "size" : "\#(points)x\#(points)" }"#)
}
let json = "{\n  \"images\" : [\n\(images.joined(separator: ",\n"))\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
try json.write(to: folder.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
