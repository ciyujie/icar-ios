import UIKit
import CoreImage

/// 液态玻璃的原生背景层（照安卓 LiquidBackdropView，2026-12-22 版）。
///
/// 网页在「液态玻璃 + 原生模式」（body.lg-native）下把页面背景全藏起来，由这一层画：
///   1) 流动彩底（网页 body.liquid::before 那五层渐变 + 36s 漂移动画）
///   2) 内置背景图（WebUI/bg/<preset>.jpg 的 cover + 1.08 放大）
///   3) 自定义背景图（Documents/bg.jpg）
/// 再叠背景压暗、背景模糊。
///
/// 玻璃层（LiquidGlassLayer）的采样帧按落音 GlassView 的 SCALE=2.6 缩小后给它。
final class LiquidBackdropView: UIView {
    enum Mode { case off, flow, image }

    /// 和安卓 / 落音 GlassView 的 SCALE 一致：玻璃采样帧按 1/2.6 缩小
    static let glassScale: CGFloat = 2.6

    var onFrame: ((CGImage?) -> Void)?

    private(set) var mode: Mode = .off
    private var photo: UIImage?
    private var dim: CGFloat = 0
    private var blurCss: CGFloat = 0
    private var modalOn = false
    private var frameImage: CGImage?
    private var timer: Timer?
    private var t0 = CACurrentMediaTime()
    private var lastFrameAt: CFTimeInterval = 0

    private static let ciContext = CIContext(options: nil)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = true
        backgroundColor = .black
        contentMode = .redraw
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { timer?.invalidate() }

    /// 背景当前真实生效的模糊（弹层打开时 8px，平时用网页给的 bgBlur）
    private var effectiveBlur: CGFloat { modalOn ? 8 : blurCss }

    /// 0 关 / flow 流动彩底 / image 背景图
    func setState(mode: Mode, photo: UIImage?, dim: CGFloat, blur: CGFloat) {
        self.mode = mode
        self.photo = photo
        self.dim = max(0, min(1, dim))
        self.blurCss = max(0, blur)
        if mode == .off {
            stopTimer()
            isHidden = true
            frameImage = nil
            onFrame?(nil)
            return
        }
        isHidden = false
        if mode == .flow {
            t0 = CACurrentMediaTime()
            lastFrameAt = 0
            startTimer()
        } else {
            stopTimer()
        }
        setNeedsDisplay()
        refreshFrame()
    }

    /// 弹层开关：打开时背景加一点高斯模糊（8px），不做压暗
    func setModal(_ on: Bool) {
        guard modalOn != on else { return }
        modalOn = on
        setNeedsDisplay()
        refreshFrame()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 程序创建的 UIView 显式跟屏幕倍数走，保证 draw(_:) 的位图是设备像素而不是点级被放大
        let s = window?.screen.scale ?? UIScreen.main.scale
        if contentScaleFactor != s { contentScaleFactor = s }
        if layer.contentsScale != s { layer.contentsScale = s }
        if mode != .off {
            refreshFrame()
            setNeedsDisplay()
        }
    }

    // MARK: - 动画定时器（流动彩底 30fps；采样帧 200ms 一次）

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard mode == .flow else { return }
        setNeedsDisplay()
        let now = CACurrentMediaTime()
        if now - lastFrameAt >= 0.2 {
            lastFrameAt = now
            refreshFrame()
        }
    }

    /// 流动底动画进度 0..1：36s 去、36s 回（alternate），ease-in-out
    private func flowPhase() -> CGFloat {
        let t = CACurrentMediaTime() - t0
        let p = (t.truncatingRemainder(dividingBy: 72)) / 72
        let x = p < 0.5 ? p * 2 : (1 - p) * 2
        return x * x * (3 - 2 * x)
    }

    // MARK: - 绘制

    override func draw(_ rect: CGRect) {
        guard mode != .off, let ctx = UIGraphicsGetCurrentContext() else { return }
        if effectiveBlur > 0.01, let fr = frameImage {
            // 模糊在缩小帧上做完了，直接放大铺满（和安卓 RenderEffect 模糊背景同量级）
            UIImage(cgImage: fr).draw(in: bounds)
            return
        }
        drawBg(ctx, size: bounds.size, phase: flowPhase())
    }

    private func drawBg(_ ctx: CGContext, size: CGSize, phase: CGFloat) {
        let w = size.width, h = size.height
        guard w >= 1, h >= 1 else { return }
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        switch mode {
        case .flow:
            // CSS: translate3d(-2%,-1%) scale(1.02) → translate3d(2%,2%) scale(1.08)，绕中心
            let tx = w * (-0.02 + 0.04 * phase)
            let ty = h * (-0.01 + 0.03 * phase)
            let s = 1.02 + 0.06 * phase
            ctx.saveGState()
            ctx.translateBy(x: w * 0.5 + tx, y: h * 0.5 + ty)
            ctx.scaleBy(x: s, y: s)
            ctx.translateBy(x: -w * 0.5, y: -h * 0.5)
            drawFlow(ctx, left: -w * 0.125, top: -h * 0.125, bw: w * 1.25, bh: h * 1.25)
            ctx.restoreGState()
        case .image:
            drawPhoto(w: w, h: h)
        case .off:
            break
        }
        if dim > 0.001 {
            ctx.setFillColor(UIColor(white: 0, alpha: dim).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    /// 流动彩底：和网页 body.liquid::before 同一组渐变
    private func drawFlow(_ ctx: CGContext, left: CGFloat, top: CGFloat, bw: CGFloat, bh: CGFloat) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let rect = CGRect(x: left, y: top, width: bw, height: bh)
        // 底色：linear-gradient(165deg, #0A1024, #131C3C 52%, #0A1024)
        ctx.saveGState()
        ctx.clip(to: rect)
        if let g = CGGradient(colorsSpace: cs, colors: [
            rgba(0x0A, 0x10, 0x24, 1), rgba(0x13, 0x1C, 0x3C, 1), rgba(0x0A, 0x10, 0x24, 1)
        ] as CFArray, locations: [0, 0.52, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: left, y: top),
                                   end: CGPoint(x: left + bw * 0.26, y: top + bh), options: [])
        }
        ctx.restoreGState()
        // CSS 里第一个 radial 在最上层，按反序画：紫 → 青 → 粉 → 蓝
        radial(ctx, rect, cx: 0.22, cy: 0.80, rx: 0.34, ry: 0.30,
               rgb: (158, 118, 255), alpha: 0.741, endFrac: 0.72)
        radial(ctx, rect, cx: 0.74, cy: 0.86, rx: 0.38, ry: 0.34,
               rgb: (64, 226, 224), alpha: 0.58, endFrac: 0.72)
        radial(ctx, rect, cx: 0.84, cy: 0.18, rx: 0.30, ry: 0.26,
               rgb: (255, 116, 196), alpha: 0.70, endFrac: 0.70)
        radial(ctx, rect, cx: 0.18, cy: 0.12, rx: 0.34, ry: 0.30,
               rgb: (96, 148, 255), alpha: 0.82, endFrac: 0.70)
    }

    private func rgba(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat) -> CGColor {
        UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a).cgColor
    }

    private func radial(_ ctx: CGContext, _ rect: CGRect,
                        cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat,
                        rgb: (Int, Int, Int), alpha: CGFloat, endFrac: CGFloat) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let c0 = UIColor(red: CGFloat(rgb.0) / 255, green: CGFloat(rgb.1) / 255,
                         blue: CGFloat(rgb.2) / 255, alpha: alpha).cgColor
        let c1 = UIColor(red: CGFloat(rgb.0) / 255, green: CGFloat(rgb.1) / 255,
                         blue: CGFloat(rgb.2) / 255, alpha: 0).cgColor
        guard let g = CGGradient(colorsSpace: cs, colors: [c0, c1] as CFArray, locations: [0, endFrac]) else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.translateBy(x: rect.minX + cx * rect.width, y: rect.minY + cy * rect.height)
        ctx.scaleBy(x: rx * rect.width, y: ry * rect.height)
        ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0,
                               endCenter: .zero, endRadius: 1, options: [])
        ctx.restoreGState()
    }

    /// 背景图：cover + 1.08 放大（对应网页 #bg-img 的 background-size: cover; transform: scale(1.08)）
    private func drawPhoto(w: CGFloat, h: CGFloat) {
        guard let img = photo else {
            if let ctx = UIGraphicsGetCurrentContext() {
                drawFlow(ctx, left: 0, top: 0, bw: w, bh: h)
            }
            return
        }
        let iw = max(1, img.size.width), ih = max(1, img.size.height)
        let s = max(w / iw, h / ih) * 1.08
        let dw = iw * s, dh = ih * s
        img.draw(in: CGRect(x: (w - dw) / 2, y: (h - dh) / 2, width: dw, height: dh))
    }

    // MARK: - 1/2.6 缩小采样帧

    private func refreshFrame() {
        guard mode != .off else { onFrame?(nil); return }
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let pw = bounds.width * scale, ph = bounds.height * scale
        guard pw >= 2, ph >= 2 else { return }
        let bw = max(1, Int((pw / Self.glassScale).rounded()))
        let bh = max(1, Int((ph / Self.glassScale).rounded()))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        let r = UIGraphicsImageRenderer(size: CGSize(width: bw, height: bh), format: fmt)
        var img = r.image { rc in
            self.drawBg(rc.cgContext, size: CGSize(width: bw, height: bh), phase: self.flowPhase())
        }.cgImage
        let blurNow = effectiveBlur
        if blurNow > 0.01, let src = img {
            let sigma = blurNow * scale / Self.glassScale
            img = Self.blurred(src, sigma: sigma) ?? src
        }
        frameImage = img
        onFrame?(img)
    }

    private static func blurred(_ img: CGImage, sigma: CGFloat) -> CGImage? {
        guard sigma > 0.05 else { return img }
        let ci = CIImage(cgImage: img)
        guard let f = CIFilter(name: "CIGaussianBlur") else { return img }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(sigma, forKey: kCIInputRadiusKey)
        guard let out = f.outputImage else { return img }
        let rect = CGRect(x: 0, y: 0, width: img.width, height: img.height)
        return ciContext.createCGImage(out, from: rect)
    }
}
