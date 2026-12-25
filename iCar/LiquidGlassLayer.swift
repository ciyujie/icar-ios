import UIKit
import Metal

/// 网页发来的玻璃矩形（CSS px）：[x,y,w,h,radius, clipX,clipY,clipW,clipH, kind]
struct LiquidGlassRect {
    var x: CGFloat = 0, y: CGFloat = 0, w: CGFloat = 0, h: CGFloat = 0, r: CGFloat = 0
    var cx: CGFloat = 0, cy: CGFloat = 0, cw: CGFloat = 0, ch: CGFloat = 0
    var kind: CGFloat = 0
}

/// 8 个 SIMD4 共 128 字节，和 Metal 里的 Uniforms 逐字节对齐
private struct LiquidGlassUniforms {
    var a = SIMD4<Float>(0, 0, 0, 0)   // rectStart.xy, rectSize.zw
    var b = SIMD4<Float>(0, 0, 0, 0)   // sampleInfo.xy, touchPoint.zw
    var c = SIMD4<Float>(0, 0, 0, 0)   // corner, refractionHeight, refractionAmount, blurPx
    var d = SIMD4<Float>(0, 0, 0, 0)   // dispStrength, touchStrength, touchRadius, densityPx
    var e = SIMD4<Float>(0, 0, 0, 0)   // darkMode, dockMode, tintScale, highlightStrength
    var f = SIMD4<Float>(0, 0, 0, 0)   // highlightRadius, pad, pad, pad
    var g = SIMD4<Float>(0, 0, 0, 0)   // clipRect
    var h = SIMD4<Float>(0, 0, 0, 0)   // viewport.xy
}

/// 液态玻璃的玻璃层（照安卓 LiquidGlassLayer：AGSL 透镜着色器逐行翻成 Metal）。
///
/// 垫在 WKWebView 下面、LiquidBackdropView 上面。网页把要玻璃的卡片矩形（CSS px）发过来
/// （Native.lgRects），原生按矩形把背景层做「模糊 + 边缘折射 + 色散 + 高光 / 内阴影」，
/// 文字图标仍由 WebView 画在最上层。
final class LiquidGlassLayer: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var sampler: MTLSamplerState?
    private var texture: MTLTexture?

    private var rects: [LiquidGlassRect] = []
    private var dpr: CGFloat = 0
    private var blurDp: CGFloat = 18          // 落音 glassBlur
    private var tintScale: CGFloat = 1        // 玻璃压暗倍率（高 1.4 / 中 1.0 / 低 0.25）
    private var touchPoint = CGPoint.zero     // CSS px
    private var touchAt: CFTimeInterval = -10
    private var touchActive = false
    private var fadeTimer: Timer?
    private static let touchFade: CFTimeInterval = 0.26

    override init(frame: CGRect) {
        device = MTLCreateSystemDefaultDevice()
        commandQueue = device?.makeCommandQueue()
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = false
        layer.isOpaque = false
        setupPipeline()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { fadeTimer?.invalidate() }

    private func setupPipeline() {
        guard let device = device else { return }
        do {
            let lib = try device.makeLibrary(source: Self.shaderSource, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "vmain")
            desc.fragmentFunction = lib.makeFunction(name: "fmain")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            desc.colorAttachments[0].isBlendingEnabled = true
            desc.colorAttachments[0].rgbBlendOperation = .add
            desc.colorAttachments[0].alphaBlendOperation = .add
            desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: desc)
            let sd = MTLSamplerDescriptor()
            sd.minFilter = .linear
            sd.magFilter = .linear
            sd.sAddressMode = .clampToEdge
            sd.tAddressMode = .clampToEdge
            sampler = device.makeSamplerState(descriptor: sd)
        } catch {
            NSLog("LiquidGlass shader failed: \(error)")
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 程序创建的 UIView：contentScaleFactor 可能还是 1（没被系统设成屏幕倍数）。
        // 不显式设的话 drawable 只有点级（393×852），整层玻璃被放大 3 倍、位置也会跑偏。
        let s = window?.screen.scale ?? UIScreen.main.scale
        if contentScaleFactor != s { contentScaleFactor = s }
        if layer.contentsScale != s { layer.contentsScale = s }
        let ds = CGSize(width: max(1, (bounds.width * s).rounded()),
                        height: max(1, (bounds.height * s).rounded()))
        if metalLayer.drawableSize != ds { metalLayer.drawableSize = ds }
        render()
    }

    // MARK: - 外部调用（全部主线程）

    func setBackdrop(_ cg: CGImage?) {
        guard let cg = cg, let device = device else {
            texture = nil
            return
        }
        let w = cg.width, h = cg.height
        guard w > 0, h > 0 else { return }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w,
                                                            height: h, mipmapped: false)
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { return }
        let bpr = w * 4
        var buf = [UInt8](repeating: 0, count: bpr * h)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        buf.withUnsafeMutableBytes { raw in
            if let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: bpr, space: cs, bitmapInfo: info) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        buf.withUnsafeBytes { raw in
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0,
                        withBytes: raw.baseAddress!, bytesPerRow: bpr)
        }
        texture = tex
        render()
    }

    func setRects(_ arr: [LiquidGlassRect], dpr: CGFloat) {
        rects = arr
        if dpr > 0 { self.dpr = dpr }
        render()
    }

    func clearRects() {
        rects = []
        render()
    }

    func setGlassBlur(_ dp: CGFloat) {
        blurDp = max(0, dp)
        render()
    }

    func setTint(_ t: CGFloat) {
        tintScale = max(0.05, min(2.5, t))
        render()
    }

    /// 卡片高光跟随：触点（CSS px，按下 / 滑动时调用）
    func touch(_ x: CGFloat, _ y: CGFloat) {
        touchPoint = CGPoint(x: x, y: y)
        touchActive = true
        touchAt = CACurrentMediaTime()
        ensureFadeTimer()
        render()
    }

    /// 松手：开始 260ms 淡出
    func touchUp() {
        guard touchActive else { return }
        touchActive = false
        touchAt = CACurrentMediaTime()
        ensureFadeTimer()
        render()
    }

    private func currentTouchStrength() -> CGFloat {
        if touchActive { return 1 }
        let dt = CACurrentMediaTime() - touchAt
        if dt >= Self.touchFade { return 0 }
        return max(0, 1 - dt / Self.touchFade)
    }

    private func ensureFadeTimer() {
        guard fadeTimer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if !self.touchActive && self.currentTouchStrength() <= 0 {
                self.fadeTimer?.invalidate()
                self.fadeTimer = nil
                self.render()
                return
            }
            self.render()
        }
        RunLoop.main.add(t, forMode: .common)
        fadeTimer = t
    }

    // MARK: - 渲染

    func render() {
        guard !isHidden,
              let queue = commandQueue,
              let pipeline = pipeline,
              let sampler = sampler,
              let texture = texture,
              !rects.isEmpty,
              let drawable = metalLayer.nextDrawable() else { return }
        let vw = CGFloat(drawable.texture.width), vh = CGFloat(drawable.texture.height)
        guard vw > 0, vh > 0 else { return }
        // 网页给的矩形是 CSS px（= 点）；画到设备像素要乘屏幕倍数（不能依赖 contentScaleFactor/dpr 取巧）
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let ts = currentTouchStrength()

        // 涟漪只给「被按到的最上层那块」：从后往前找包含触点的 rect
        var touchIdx = -1
        if ts > 0 {
            for i in stride(from: rects.count - 1, through: 0, by: -1) {
                let q = rects[i]
                if q.kind > 0.5 { continue }
                if touchPoint.x >= q.x && touchPoint.x <= q.x + q.w
                    && touchPoint.y >= q.y && touchPoint.y <= q.y + q.h {
                    touchIdx = i
                    break
                }
            }
        }

        // 采样帧是 1/2.6 缩小：sampleInfo.y = 缩放比；blurPx 按落音公式换算到缩小帧像素
        let sc = max(1, vw / CGFloat(texture.width))
        let blurPx = max(1.2, min(3.8, blurDp * scale / sc * 0.31))

        guard let cb = queue.makeCommandBuffer() else { return }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = drawable.texture
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(texture, index: 0)
        enc.setFragmentSamplerState(sampler, index: 0)

        for (i, r) in rects.enumerated() {
            if r.kind > 0.5 { continue }        // 弹层底板蒙层：不做玻璃折射
            let x = r.x * scale, y = r.y * scale, w = r.w * scale, h = r.h * scale
            if w < 2 || h < 2 { continue }
            let rad = min(r.r * scale, min(w, h) * 0.5)
            // 小块（胶囊 / 开关 / 小按钮）按高度收一下折射带；大卡片仍是落音的 12dp / 22dp
            let rh = min(12 * scale, h * 0.30)
            let ra = min(22 * scale, h * 0.45)
            let isTouch = i == touchIdx
            var u = LiquidGlassUniforms()
            u.a = SIMD4<Float>(Float(x), Float(y), Float(w), Float(h))
            u.b = SIMD4<Float>(0, Float(sc), Float(touchPoint.x * scale), Float(touchPoint.y * scale))
            u.c = SIMD4<Float>(Float(rad), Float(rh), Float(ra), Float(blurPx))
            u.d = SIMD4<Float>(0.10, isTouch ? Float(ts * 1.6) : 0,
                               Float(max(h * 1.5, 1)), Float(scale))
            u.e = SIMD4<Float>(1, 0, Float(tintScale), isTouch ? Float(ts) : 0)
            u.f = SIMD4<Float>(Float(max(h * 1.6, 1)), 0, 0, 0)
            u.g = SIMD4<Float>(Float(r.cx * scale), Float(r.cy * scale),
                               Float(r.cw * scale), Float(r.ch * scale))
            u.h = SIMD4<Float>(Float(vw), Float(vh), 0, 0)
            enc.setVertexBytes(&u, length: MemoryLayout<LiquidGlassUniforms>.stride, index: 0)
            enc.setFragmentBytes(&u, length: MemoryLayout<LiquidGlassUniforms>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()
    }

    // MARK: - MSL（AGSL 逐行翻译，公式不动）

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float4 a, b, c, d, e, f, g, h; };

    struct VOut {
        float4 pos [[position]];
        float2 p;
    };

    vertex VOut vmain(uint vid [[vertex_id]], constant Uniforms& u [[buffer(0)]]) {
        float2 corners[6] = { float2(0, 0), float2(1, 0), float2(0, 1),
                              float2(1, 0), float2(1, 1), float2(0, 1) };
        float2 k = corners[vid];
        float2 px = u.a.xy + k * u.a.zw;
        float2 vp = u.h.xy;
        VOut o;
        o.pos = float4(px.x / vp.x * 2.0 - 1.0, 1.0 - px.y / vp.y * 2.0, 0.0, 1.0);
        o.p = px;
        return o;
    }

    static inline float circleMap(float x) {
        float c = clamp(x, 0.0, 1.0);
        return 1.0 - sqrt(max(0.0, 1.0 - c * c));
    }

    static inline float2 safeNorm(float2 v) {
        float l = length(v);
        return l > 1e-5 ? v / l : float2(0.0, 1.0);
    }

    static inline float3 sampleSmoothBlur(texture2d<float> img, sampler smp, float2 uv, float r) {
        float2 sz = float2(float(img.get_width()), float(img.get_height()));
        float3 c0 = img.sample(smp, uv / sz).rgb;
        if (r <= 0.15) return c0;
        float r1 = r * 0.50;
        float d = r * 0.70710678;
        float3 c = c0 * 0.20;
        c += (img.sample(smp, (uv + float2(r1, 0.0)) / sz).rgb
            + img.sample(smp, (uv + float2(-r1, 0.0)) / sz).rgb
            + img.sample(smp, (uv + float2(0.0, r1)) / sz).rgb
            + img.sample(smp, (uv + float2(0.0, -r1)) / sz).rgb) * 0.10;
        c += (img.sample(smp, (uv + float2(r, 0.0)) / sz).rgb
            + img.sample(smp, (uv + float2(-r, 0.0)) / sz).rgb
            + img.sample(smp, (uv + float2(0.0, r)) / sz).rgb
            + img.sample(smp, (uv + float2(0.0, -r)) / sz).rgb) * 0.05;
        c += (img.sample(smp, (uv + float2(d, d)) / sz).rgb
            + img.sample(smp, (uv + float2(-d, d)) / sz).rgb
            + img.sample(smp, (uv + float2(d, -d)) / sz).rgb
            + img.sample(smp, (uv + float2(-d, -d)) / sz).rgb) * 0.05;
        return c;
    }

    fragment half4 fmain(VOut v [[stage_in]],
                         constant Uniforms& u [[buffer(0)]],
                         texture2d<float> crispImage [[texture(0)]],
                         sampler smp [[sampler(0)]]) {
        float2 p = v.pos.xy;
        float2 rectStart = u.a.xy;
        float2 rectSize = u.a.zw;
        float2 sampleInfo = u.b.xy;
        float2 touchPoint = u.b.zw;
        float corner = u.c.x;
        float refractionHeight = u.c.y;
        float refractionAmount = u.c.z;
        float blurPx = u.c.w;
        float dispStrength = u.d.x;
        float touchStrength = u.d.y;
        float touchRadius = u.d.z;
        float densityPx = u.d.w;
        float darkMode = u.e.x;
        float dockMode = u.e.y;
        float tintScale = u.e.z;
        float highlightStrength = u.e.w;
        float highlightRadius = u.f.x;
        float4 clipRect = u.g;
        float2 viewport = u.h.xy;

        float2 center = rectStart + rectSize * 0.5;
        float2 relative = p - center;
        float2 q = abs(relative) - (rectSize * 0.5 - corner);
        float2 outside = max(q, 0.0);
        float outLen = length(outside);
        float sd = outLen + min(max(q.x, q.y), 0.0) - corner;
        float aa = 0.5 * densityPx;
        float cover = 1.0 - smoothstep(-aa, aa, sd);
        if (cover < 0.004) discard_fragment();
        if (p.x < clipRect.x || p.y < clipRect.y ||
            p.x > clipRect.x + clipRect.z || p.y > clipRect.y + clipRect.w) discard_fragment();

        float2 grad = outLen > 0.001 ? outside / outLen : (q.x > q.y ? float2(1.0, 0.0) : float2(0.0, 1.0));
        float2 normal = sign(relative) * grad;
        float rim = clamp(1.0 - (-sd) / max(refractionHeight, 1.0), 0.0, 1.0);
        float d = circleMap(rim) * refractionAmount;
        float2 radial = relative / max(length(relative), 1.0);
        float2 refractDir = safeNorm(mix(normal, radial, 0.18));
        float2 touchDelta = p - touchPoint;
        float touchDistance = length(touchDelta);
        float ripple = exp(-touchDistance * touchDistance / max(touchRadius * touchRadius, 1.0))
            * touchStrength * refractionAmount * 0.18;
        float2 baseSample = p + touchDelta / max(touchDistance, 1.0) * ripple;
        float activeBlur = blurPx * mix(1.0, 0.42, rim * rim);
        float3 rgb;
        if (rim > 0.01) {
            float disp = rim * dispStrength;
            float2 uvR = (baseSample - refractDir * (d * (1.0 - disp)) + sampleInfo.x) / sampleInfo.y;
            float2 uvG = (baseSample - refractDir * d + sampleInfo.x) / sampleInfo.y;
            float2 uvB = (baseSample - refractDir * (d * (1.0 + disp)) + sampleInfo.x) / sampleInfo.y;
            rgb = float3(sampleSmoothBlur(crispImage, smp, uvR, activeBlur).r,
                         sampleSmoothBlur(crispImage, smp, uvG, activeBlur).g,
                         sampleSmoothBlur(crispImage, smp, uvB, activeBlur).b);
        } else {
            rgb = sampleSmoothBlur(crispImage, smp,
                                   (baseSample + sampleInfo.x) / sampleInfo.y, blurPx);
        }
        float luma = dot(rgb, float3(0.299, 0.587, 0.114));
        rgb = mix(float3(luma), rgb, 1.08);
        if (darkMode > 0.5) {
            float tintAlpha = (dockMode > 0.5 ? 0.34 : 0.30) * tintScale;
            rgb = mix(rgb * 0.95, float3(0.095, 0.105, 0.125),
                      mix(tintAlpha, tintAlpha * 0.40, rim * rim));
        } else {
            float tintAlpha = (dockMode > 0.5 ? 0.34 : 0.30) * tintScale;
            rgb = mix(rgb, float3(0.994, 0.996, 1.0), mix(tintAlpha, tintAlpha * 0.28, rim * rim));
        }
        float edgePx = -sd;
        float innerShadow = (1.0 - smoothstep(0.0, 4.0 * densityPx, edgePx))
            * (darkMode > 0.5 ? 0.05 : 0.042);
        rgb = max(rgb - float3(innerShadow), 0.0);
        float strokeMask = 1.0 - smoothstep(0.0, 1.15 * densityPx, edgePx);
        float2 lightDir = normalize(float2(-0.7071, -0.7071));
        float dirLight = pow(abs(dot(normal, lightDir)), 1.35);
        float hi = strokeMask * (0.12 + dirLight * 0.58);
        float hiScale = darkMode > 0.5 ? 0.52 : 0.88;
        rgb = min(rgb + float3(hi * hiScale), float3(1.0));

        // 外沿细亮边（安卓在着色器之后另描 0.55dp 白色 15% 的边）
        float band = smoothstep(0.02 * densityPx, 0.08 * densityPx, edgePx)
            * (1.0 - smoothstep(0.52 * densityPx, 0.58 * densityPx, edgePx));
        rgb = mix(rgb, float3(1.0), band * 0.149);

        // 手指高光（落音 touchLight 径向白光：中心 78/255、45% 处 26/255、半径 1.6×高）
        if (highlightStrength > 0.01) {
            float hd = length(p - touchPoint) / max(highlightRadius, 1.0);
            float curve = 0.0;
            if (hd <= 0.45) curve = mix(1.0, 26.0 / 78.0, hd / 0.45);
            else if (hd < 1.0) curve = mix(26.0 / 78.0, 0.0, (hd - 0.45) / 0.55);
            float ha = clamp(curve, 0.0, 1.0) * highlightStrength * (78.0 / 255.0);
            rgb = mix(rgb, float3(1.0), ha);
        }
        return half4(half3(clamp(rgb, 0.0, 1.0)), half(cover));
    }
    """
}

/// 液态玻璃原生层的中枢：解析网页发来的 lgBg / lgRects / lgTouch / lgModal，分给两个层。
@MainActor
final class LiquidGlassHost {
    static let shared = LiquidGlassHost()

    weak var backdrop: LiquidBackdropView?
    weak var glass: LiquidGlassLayer?
    private var modalOn = false

    func attach(backdrop: LiquidBackdropView, glass: LiquidGlassLayer) {
        self.backdrop = backdrop
        self.glass = glass
        backdrop.onFrame = { [weak glass] img in glass?.setBackdrop(img) }
    }

    /// 网页发来的背景状态：{mode:'flow'|'preset'|'custom'|'off', preset, dim, blur, glass, tint}
    func applyBg(_ json: String) {
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        guard let bg = backdrop, let gl = glass else { return }
        let mode = obj["mode"] as? String ?? "off"
        if mode == "off" {
            bg.isHidden = true
            gl.isHidden = true
            bg.setState(mode: .off, photo: nil, dim: 0, blur: 0)
            gl.clearRects()
            return
        }
        let dim = CGFloat((obj["dim"] as? NSNumber)?.doubleValue ?? 0)
        let blur = CGFloat((obj["blur"] as? NSNumber)?.doubleValue ?? 0)
        let glassDp = CGFloat((obj["glass"] as? NSNumber)?.doubleValue ?? 18)
        let tint = CGFloat((obj["tint"] as? NSNumber)?.doubleValue ?? 1)
        let preset = obj["preset"] as? String ?? ""

        var m: LiquidBackdropView.Mode = .flow
        var photo: UIImage? = nil
        if mode == "preset" {
            if !preset.isEmpty,
               let url = Bundle.main.url(forResource: preset, withExtension: "jpg",
                                         subdirectory: "WebUI/bg"),
               let img = UIImage(contentsOfFile: url.path) {
                photo = img
                m = .image
            }
        } else if mode == "custom" {
            let url = NativeBridge.bgFileURL()
            if let img = UIImage(contentsOfFile: url.path) {
                photo = img
                m = .image
            }
        }
        gl.isHidden = false
        bg.isHidden = false
        bg.setState(mode: m, photo: photo, dim: dim, blur: blur)
        gl.setGlassBlur(glassDp)
        gl.setTint(tint)
        // 立刻把背景画出来（不等下一帧 CA 提交），再通知网页：可以变透明了
        bg.layer.displayIfNeeded()
        NativeBridge.shared.webView?.evaluateJavaScript(
            "window.__lgBgReady && window.__lgBgReady();", completionHandler: nil)
    }

    /// 网页发来的玻璃卡片矩形：{"dpr":3,"r":[[x,y,w,h,radius,clipX,clipY,clipW,clipH,kind],...]}
    func applyRects(_ json: String) {
        guard let gl = glass else { return }
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let arr = obj["r"] as? [[Any]] else { return }
        let dpr = (obj["dpr"] as? NSNumber)?.doubleValue ?? 0
        var out: [LiquidGlassRect] = []
        out.reserveCapacity(arr.count)
        for q in arr {
            guard q.count >= 5 else { continue }
            let f = q.map { ($0 as? NSNumber)?.doubleValue ?? 0 }
            var r = LiquidGlassRect()
            r.x = CGFloat(f[0]); r.y = CGFloat(f[1]); r.w = CGFloat(f[2])
            r.h = CGFloat(f[3]); r.r = CGFloat(f[4])
            if f.count >= 9 {
                r.cx = CGFloat(f[5]); r.cy = CGFloat(f[6])
                r.cw = CGFloat(f[7]); r.ch = CGFloat(f[8])
            } else {
                r.cx = r.x; r.cy = r.y; r.cw = r.w; r.ch = r.h
            }
            r.kind = f.count >= 10 ? CGFloat(f[9]) : 0
            out.append(r)
        }
        gl.setRects(out, dpr: CGFloat(dpr))
    }

    func touch(_ x: CGFloat, _ y: CGFloat) { glass?.touch(x, y) }
    func touchUp() { glass?.touchUp() }

    /// 弹层开关（网页 lgSyncLayers 通知）：on=1 背景加一点高斯模糊，不压暗
    func setModal(_ on: Bool) {
        guard modalOn != on else { return }
        modalOn = on
        backdrop?.setModal(on)
    }
}
