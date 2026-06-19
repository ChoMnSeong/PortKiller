import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// 포트킬러 앱 아이콘 1024px 생성 (주황→빨강 스퀘어클 + 흰 디스크에 번개 컷아웃)
let size = 1024
let S = CGFloat(size)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("ctx")
}

// 스퀘어클(둥근 사각형)
let inset: CGFloat = 96
let rect = CGRect(x: inset, y: inset, width: S - 2*inset, height: S - 2*inset)
let radius = (S - 2*inset) * 0.2237
let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

// 그라데이션 채우기 (위 주황 → 아래 빨강) + 상단 광택
ctx.saveGState()
ctx.addPath(squircle); ctx.clip()
let grad = CGGradient(colorsSpace: cs, colors: [
    CGColor(red: 1.00, green: 0.55, blue: 0.22, alpha: 1),
    CGColor(red: 0.93, green: 0.18, blue: 0.28, alpha: 1),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: S), end: CGPoint(x: 0, y: 0), options: [])
let sheen = CGGradient(colorsSpace: cs, colors: [
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.30),
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.0),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: S - inset), end: CGPoint(x: 0, y: S * 0.52), options: [])
ctx.restoreGState()

// 흰 디스크 + 번개 컷아웃(짝수-홀수 규칙으로 번개가 구멍이 되어 그라데이션이 비침)
let cx = S/2, cy = S/2
let discR = (S - 2*inset) * 0.34
let discRect = CGRect(x: cx - discR, y: cy - discR, width: 2*discR, height: 2*discR)

// 번개 폴리곤(클래식 flash). svg(y-down, 0..24) → 정규화(y-up)
let svg: [(CGFloat, CGFloat)] = [(7,2),(7,13),(10,13),(10,22),(17,10),(13,10),(17,2)]
let nb = svg.map { (x, y) in (x/24.0, 1.0 - y/24.0) }
let xs = nb.map { $0.0 }, ys = nb.map { $0.1 }
let minx = xs.min()!, maxx = xs.max()!, miny = ys.min()!, maxy = ys.max()!
let bw = maxx - minx, bh = maxy - miny
let targetH = discR * 1.18
let scale = targetH / bh
let drawW = bw * scale, drawH = bh * scale
let ox = cx - drawW/2, oy = cy - drawH/2
func P(_ p: (CGFloat, CGFloat)) -> CGPoint {
    CGPoint(x: ox + (p.0 - minx) * scale, y: oy + (p.1 - miny) * scale)
}
let bolt = CGMutablePath()
bolt.move(to: P(nb[0]))
for p in nb.dropFirst() { bolt.addLine(to: P(p)) }
bolt.closeSubpath()

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 34,
              color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.22))
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
ctx.addEllipse(in: discRect)
ctx.addPath(bolt)
ctx.fillPath(using: .evenOdd)
ctx.restoreGState()

// PNG 저장
guard let img = ctx.makeImage() else { fatalError("img") }
let url = URL(fileURLWithPath: "Resources/icon_1024.png")
let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("write") }
print("wrote \(url.path)")
