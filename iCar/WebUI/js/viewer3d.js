// 转速展示：超出合理范围（16383/65535 之类占位值）就显示 --
function rpmText(v) {
  const n = +v || 0;
  return (n > 12000 || n <= 0) ? '--' : Math.round(n) + ' rpm';
}

// ---------------- 车牌绘制（预览和 3D 贴图共用） ----------------
// 蓝牌：蓝底白字；新能源绿牌：绿渐变底黑字。
// cfg = { type: 'blue' | 'green', prov: '京', num: 'A12345' }
window.PlateArt = (function () {
    const PROV = '京津冀沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼';
    function text(cfg) {
        const prov = (cfg && cfg.prov) || '京';
        const num = (cfg && cfg.num) || '';
        return prov + num;
    }
    function display(cfg) {
        const t = text(cfg);
        return t.length > 2 ? t.slice(0, 2) + '·' + t.slice(2) : t;
    }
    function roundRect(g, x, y, w, h, r) {
        g.beginPath();
        g.moveTo(x + r, y);
        g.arcTo(x + w, y, x + w, y + h, r);
        g.arcTo(x + w, y + h, x, y + h, r);
        g.arcTo(x, y + h, x, y, r);
        g.arcTo(x, y, x + w, y, r);
        g.closePath();
    }
    // 反光膜颗粒：预生成一张噪点反复平铺，比逐点 fillRect 快得多
    let _grain = null;
    function grain(g) {
        if (_grain) return _grain;
        const S = 128;
        const cv = document.createElement('canvas');
        cv.width = cv.height = S;
        const cg = cv.getContext('2d');
        const id = cg.createImageData(S, S);
        for (let i = 0; i < id.data.length; i += 4) {
            const v = 118 + ((Math.random() * 137) | 0);
            id.data[i] = id.data[i + 1] = id.data[i + 2] = v;
            id.data[i + 3] = 14;
        }
        cg.putImageData(id, 0, 0);
        _grain = g.createPattern(cv, 'repeat');
        return _grain;
    }

    function draw(canvas, cfg) {
        // 内部统一按 1024×326 作图，再整体缩放到实际画布，
        // 这样预览（1024）和 3D 贴图（1536/2048）笔触比例完全一致。
        const CW = canvas.width || 1024, CH = canvas.height || 326;
        const g = canvas.getContext('2d');
        const green = cfg && cfg.type === 'green';
        g.setTransform(1, 0, 0, 1, 0, 0);
        g.globalAlpha = 1;
        g.globalCompositeOperation = 'source-over';
        g.clearRect(0, 0, CW, CH);
        g.setTransform(CW / 1024, 0, 0, CH / 326, 0, 0);
        const W = 1024, H = 326;
        const px = CW / 1024;          // 设备像素换算：阴影类属性不吃 transform

        if (!cfg || cfg.type === 'none' || cfg.on === false) {
            roundRect(g, 4, 4, W - 8, H - 8, 22);
            g.fillStyle = 'rgba(255,255,255,.05)'; g.fill();
            g.lineWidth = 4; g.strokeStyle = 'rgba(255,255,255,.16)'; g.stroke();
            g.fillStyle = 'rgba(255,255,255,.35)';
            g.font = '500 62px "Noto Sans SC","PingFang SC",sans-serif';
            g.textAlign = 'center'; g.textBaseline = 'middle';
            g.fillText('不显示车牌', W / 2, H / 2);
            return;
        }

        const ink = green ? '#08230f' : '#ffffff';

        /* ---------------- 1. 底板：底色 → 受光 → 反光膜 ---------------- */
        g.save();
        roundRect(g, 4, 4, W - 8, H - 8, 22);
        g.clip();

        // 底色：上沿偏深、中段受光、下沿收暗，模拟微弧牌面的漫反射
        const base = g.createLinearGradient(0, 0, 0, H);
        if (green) {
            base.addColorStop(0, '#e8fce2');
            base.addColorStop(.28, '#b0f090');
            base.addColorStop(.60, '#63cf66');
            base.addColorStop(.86, '#33a449');
            base.addColorStop(1, '#1e7c37');
        } else {
            base.addColorStop(0, '#0d4d99');
            base.addColorStop(.12, '#0a4797');
            base.addColorStop(.42, '#07408c');
            base.addColorStop(.74, '#053573');
            base.addColorStop(1, '#02204f');
        }
        g.fillStyle = base;
        g.fillRect(0, 0, W, H);

        // 中央提亮 + 四周收暗 → 弧面感
        const glow = g.createRadialGradient(W * .48, H * .28, H * .05, W * .5, H * .54, W * .58);
        glow.addColorStop(0, green ? 'rgba(255,255,255,.32)' : 'rgba(70,140,255,.06)');
        glow.addColorStop(.42, 'rgba(255,255,255,.05)');
        glow.addColorStop(1, 'rgba(0,0,0,.18)');
        g.fillStyle = glow;
        g.fillRect(0, 0, W, H);

        // 顶灯在牌面上的横向光带：上亮下暗，是真实车牌最明显的反光特征
        const hb = g.createLinearGradient(0, 0, 0, H * .78);
        hb.addColorStop(0, 'rgba(255,255,255,.03)');
        hb.addColorStop(.20, 'rgba(255,255,255,.10)');
        hb.addColorStop(.36, 'rgba(255,255,255,.06)');
        hb.addColorStop(.62, 'rgba(255,255,255,.03)');
        hb.addColorStop(1, 'rgba(255,255,255,0)');
        g.fillStyle = hb;
        g.fillRect(0, 0, W, H);

        // 一条边缘较紧的斜向镜面光，模拟灯管在反光膜上的成像
        g.save();
        g.translate(W * .015, 0);
        g.rotate(-.19);
        const bw = W * .085;
        const mg = g.createLinearGradient(0, 0, bw, 0);
        mg.addColorStop(0, 'rgba(255,255,255,0)');
        mg.addColorStop(.30, 'rgba(255,255,255,.07)');
        mg.addColorStop(.45, 'rgba(255,255,255,.17)');
        mg.addColorStop(.55, 'rgba(255,255,255,.14)');
        mg.addColorStop(.74, 'rgba(255,255,255,.05)');
        mg.addColorStop(1, 'rgba(255,255,255,0)');
        g.fillStyle = mg;
        g.fillRect(0, -H, bw, H * 3);
        g.restore();

        // 反光膜的细纹（极淡的 45° 规则纹，凑近才有）
        g.save();
        g.globalAlpha = .038;
        g.strokeStyle = '#ffffff';
        g.lineWidth = 1;
        for (let i = -H; i < W + H; i += 13) {
            g.beginPath(); g.moveTo(i, 0); g.lineTo(i + H, H); g.stroke();
        }
        g.restore();

        // 颗粒（金属反光膜的微小漫反射）
        g.save();
        g.globalCompositeOperation = 'overlay';
        g.fillStyle = grain(g);
        g.fillRect(0, 0, W, H);
        g.restore();

        // 左上到右下的整体明暗，避免牌面像纯色块
        const dg = g.createLinearGradient(0, 0, W, H);
        dg.addColorStop(0, 'rgba(255,255,255,.07)');
        dg.addColorStop(.55, 'rgba(255,255,255,0)');
        dg.addColorStop(1, 'rgba(0,0,0,.12)');
        g.fillStyle = dg;
        g.fillRect(0, 0, W, H);

        // 四周内暗角：牌面像一块有厚度的铝板
        const vg = g.createRadialGradient(W / 2, H / 2, H * .34, W / 2, H / 2, W * .60);
        vg.addColorStop(0, 'rgba(0,0,0,0)');
        vg.addColorStop(.74, 'rgba(0,0,0,.05)');
        vg.addColorStop(1, 'rgba(0,0,0,.17)');
        g.fillStyle = vg;
        g.fillRect(0, 0, W, H);
        g.restore();

    // 汉字笔画密度（0~1）：量一次缓存，用来决定描边补多少
    const _ratioCache = Object.create(null);
    function inkRatio(c) {
        if (_ratioCache[c] != null) return _ratioCache[c];
        let r = 0.32;
        try {
            const S = 72;
            const cv = document.createElement('canvas');
            cv.width = cv.height = S;
            const cg = cv.getContext('2d');
            cg.font = '700 56px "GA36Lat","GA36Han",sans-serif';
            cg.textAlign = 'center';
            cg.textBaseline = 'middle';
            cg.fillStyle = '#fff';
            cg.fillText(c, S / 2, S / 2);
            const px2 = cg.getImageData(0, 0, S, S).data;
            let n = 0;
            for (let q = 3; q < px2.length; q += 4) if (px2[q] > 40) n++;
            r = n / (S * S);
        } catch (e) { }
        _ratioCache[c] = r;
        return r;
    }

        /* ---------------- 2. 字符：等宽槽位，笔画粗细统一 ---------------- */
        // 真牌几何：440×140mm，字符 45×90mm，字间距 12mm，序号前空 34mm。
        const chars = [...text(cfg)];
        const FONT = '"GA36Lat","GA36Han","Noto Sans CJK SC",sans-serif';
        const fontOf = s => '700 ' + Math.round(s) + 'px ' + FONT;
        const SLOT = 104.7, GAP = 27.9, EXTRA = 51.3;     // px（1024 宽底板）
        // GA36 汉字字身高度并不齐（晋 185、赣 197），固定字号会让京、吉这类字显小。
        // 先按 200px 探针量出墨迹高，再反推字号，让所有字的墨迹一样高。
        const PROBE = 200, INK_H_HAN = 220, INK_H_LAT = 203;
        const isHan = c => /[\u4e00-\u9fa5]/.test(c);

        const total = SLOT * chars.length + GAP * (chars.length - 1) + (chars.length > 2 ? EXTRA : 0);
        const k = Math.min(1, (W - 80) / total);
        const x0 = (W - total * k) / 2;
        // 各字符槽中心；第 3 个字符起额外让出分隔点的位置
        const centerOf = i => x0 + (SLOT / 2 + i * (SLOT + GAP) + (i >= 2 ? EXTRA : 0)) * k;

        g.textAlign = 'center';
        g.textBaseline = 'alphabetic';
        g.lineJoin = 'round';
        g.miterLimit = 2;

        chars.forEach((c, i) => {
            const han = isHan(c);
            const cx = centerOf(i);
            g.font = fontOf(PROBE);
            const p0 = g.measureText(c);
            const inkH0 = Math.max(1, p0.actualBoundingBoxAscent + p0.actualBoundingBoxDescent);
            const fs = (han ? INK_H_HAN : INK_H_LAT) * k * PROBE / inkH0;
            g.font = fontOf(fs);
            const m = g.measureText(c);
            const asc = m.actualBoundingBoxAscent;
            const desc = m.actualBoundingBoxDescent;
            const inkW = Math.max(1, m.actualBoundingBoxLeft + m.actualBoundingBoxRight);
            // 汉字笔画密度差很多：吉、川这种稀疏字看着小要补粗，鲁、黑这种密字补粗就糊
            const ratio = han ? inkRatio(c) : 0;
            // 横向压到真牌的瘦长字身（只压不拉），稀疏字适当放宽一点
            const cap = (han ? (ratio < .33 ? 108 : 103) : 96) * k;
            const sx = Math.min(1, cap / inkW);
            const dx = -(m.actualBoundingBoxRight - m.actualBoundingBoxLeft) / 2;

            g.save();
            g.translate(cx, H / 2);
            g.scale(sx, 1);
            // 压印感：字下方一层很浅的投影
            g.shadowColor = green ? 'rgba(255,255,255,.22)' : 'rgba(0,0,0,.30)';
            g.shadowBlur = 1.6 * k * px;
            g.shadowOffsetY = 1.2 * k * px;
            g.fillStyle = ink;
            const yy = (asc - desc) / 2;
            g.fillText(c, dx, yy);
            // 压扁后笔画会变细，描边补回浓度：稀疏字补得多、密集字几乎不补
            g.shadowColor = 'transparent'; g.shadowBlur = 0; g.shadowOffsetY = 0;
            g.strokeStyle = ink;
            g.lineWidth = han
                ? fs * (ratio >= .36 ? .007 : ratio >= .33 ? .022 : .034)
                : fs * (inkW > cap * .45 ? .009 : .019) / Math.max(.55, sx);
            g.strokeText(c, dx, yy);
            g.restore();
        });

        // 分隔点：严格落在第 2、3 字符槽的正中间（无论几位号码）
        if (chars.length > 2) {
            const mx = (centerOf(1) + centerOf(2)) / 2;
            const r = 12.6 * k;
            g.save();
            g.shadowColor = green ? 'rgba(255,255,255,.22)' : 'rgba(0,0,0,.30)';
            g.shadowBlur = 1.6 * k * px;
            g.shadowOffsetY = 1.2 * k * px;
            g.fillStyle = ink;
            g.beginPath();
            g.arc(mx, H / 2, r, 0, Math.PI * 2);
            g.fill();
            g.restore();
        }

        /* ---------------- 3. 折边、白边与牌缘 ---------------- */
        // 上沿受光、下沿背光，交代牌子的厚度
        g.save();
        roundRect(g, 5, 5, W - 10, H - 10, 21);
        g.clip();
        g.strokeStyle = 'rgba(255,255,255,.28)'; g.lineWidth = 3;
        g.beginPath(); g.moveTo(18, 7.5); g.lineTo(W - 18, 7.5); g.stroke();
        g.strokeStyle = 'rgba(0,0,0,.38)'; g.lineWidth = 3.5;
        g.beginPath(); g.moveTo(18, H - 7.5); g.lineTo(W - 18, H - 7.5); g.stroke();
        g.restore();

        g.lineWidth = 6.5;
        g.strokeStyle = green ? 'rgba(255,255,255,.88)' : 'rgba(250,252,255,.80)';
        roundRect(g, 13, 13, W - 26, H - 26, 13);
        g.stroke();
        g.lineWidth = 3;
        g.strokeStyle = green ? 'rgba(0,40,10,.22)' : 'rgba(0,0,0,.36)';
        roundRect(g, 4.5, 4.5, W - 9, H - 9, 22);
        g.stroke();

        /* ---------------- 4. 铆钉 ---------------- */
        const screw = (sx, sy) => {
            // 凹坑
            g.beginPath(); g.arc(sx, sy, 10.4, 0, Math.PI * 2);
            const hole = g.createRadialGradient(sx - 2.6, sy - 3.4, 1, sx, sy, 10.4);
            hole.addColorStop(0, 'rgba(255,255,255,.24)');
            hole.addColorStop(.55, 'rgba(0,0,0,.20)');
            hole.addColorStop(1, 'rgba(0,0,0,.44)');
            g.fillStyle = hole; g.fill();
            // 钉头
            g.beginPath(); g.arc(sx, sy, 6.3, 0, Math.PI * 2);
            const head = g.createRadialGradient(sx - 2, sy - 2.6, .5, sx, sy, 7);
            head.addColorStop(0, '#ffffff');
            head.addColorStop(.45, green ? '#f2f5f0' : '#e2e9f6');
            head.addColorStop(1, green ? '#9aa89c' : '#8d99ac');
            g.fillStyle = head; g.fill();
            // 顶部一点锐利高光
            g.beginPath(); g.arc(sx - 1.9, sy - 2.2, 2, 0, Math.PI * 2);
            g.fillStyle = 'rgba(255,255,255,.92)'; g.fill();
        };
        screw(44, 42); screw(W - 44, 42); screw(44, H - 42); screw(W - 44, H - 42);

        // 夜间：路灯/车灯是 LED 冷白，反光膜会整体偏青蓝，顶灯那一块更亮
        if (cfg && cfg.night) {
            g.save();
            g.globalCompositeOperation = 'overlay';
            g.fillStyle = 'rgba(96,168,214,.34)';
            g.fillRect(0, 0, W, H);
            g.globalCompositeOperation = 'source-over';
            const nb = g.createLinearGradient(0, 0, 0, H * .55);
            nb.addColorStop(0, 'rgba(196,228,255,.20)');
            nb.addColorStop(1, 'rgba(196,228,255,0)');
            g.fillStyle = nb;
            g.fillRect(0, 0, W, H);
            g.restore();
        }
    }
    return { draw, text, display, PROV };
})();

// 车牌字体是外部 ttf，加载完再重画一次牌面，避免首帧用回退字形
(function () {
    if (!document.fonts || !document.fonts.load) return;
    Promise.all([
        document.fonts.load('700 100px "GA36Lat"'),
        document.fonts.load('700 100px "GA36Han"')
    ]).then(function () {
        window.__PLATE_FONT_READY = true;
        try {
            if (window.CAR_PLATE && window.vehicle3D && window.vehicle3D.setPlate) {
                window.vehicle3D.setPlate(window.CAR_PLATE);
            }
        } catch (e) {}
        try {
            if (typeof drawPlatePreview === 'function' && window.CAR_PLATE) {
                drawPlatePreview(window.CAR_PLATE);
            }
        } catch (e) {}
    }).catch(function () {});
})();

// ---------------- 车牌安装高度标定 ----------------
// 每个车型的牌照座位置都量过（占车身高度的比例，F 车头 / R 车尾）。
// 车型没在表里时按 0.34 兜底。
window.PLATE_MOUNT = {
    'C211.glb':    { F: 0.385, R: 0.385 },
    'C281.glb':    { F: 0.321, R: 0.321 },
    'C281_P.glb':  { F: 0.391, R: 0.391 },
    'C589.glb':    { F: 0.340, R: 0.339 },
    'CD569.glb':   { F: 0.328, R: 0.328 },
    'S202.glb':    { F: 0.342, R: 0.342 },
    'S203.glb':    { F: 0.323, R: 0.311 },
    'S311.glb':    { F: 0.323, R: 0.323 },
    'S311_P.glb':  { F: 0.349, R: 0.285 },
    'S311MCA.glb': { F: 0.351, R: 0.290 }
};

// 牌照框尺寸表：y = 牌照框中心高度（米，车身坐标），w/h = 框宽高（米）
// F = 车头；R = 车尾
window.PLATE_FIT = {
    'C211.glb':    { F: { y: -0.100, w: 0.440, h: 0.140 }, R: { y: -0.098, w: 0.440, h: 0.140 } },
    'C281.glb':    { F: { y: -0.123, w: 0.452, h: 0.160 }, R: { y: -0.073, w: 0.440, h: 0.140 } },
    'C281_P.glb':  { F: { y: -0.134, w: 0.480, h: 0.146 }, R: { y: -0.092, w: 0.440, h: 0.140 } },
    'C589.glb':    { F: { y: -0.112, w: 0.450, h: 0.140 }, R: { y: -0.115, w: 0.440, h: 0.140 } },
    'CD569.glb':   { F: { y: -0.043, w: 0.433, h: 0.160 }, R: { y:  0.375, w: 0.440, h: 0.140 } },
    'S202.glb':    { F: { y: -0.048, w: 0.439, h: 0.124 }, R: { y:  0.081, w: 0.440, h: 0.140 } },
    'S203.glb':    { F: { y: -0.033, w: 0.461, h: 0.142 }, R: { y:  0.295, w: 0.440, h: 0.140 } },
    'S311.glb':    { F: { y: -0.017, w: 0.448, h: 0.155 }, R: { y:  0.443, w: 0.440, h: 0.140 } },
    'S311_P.glb':  { F: { y: -0.038, w: 0.445, h: 0.150 }, R: { y:  0.364, w: 0.440, h: 0.140 } },
    'S311MCA.glb': { F: { y: -0.028, w: 0.445, h: 0.150 }, R: { y:  0.370, w: 0.440, h: 0.140 } }
};

// 3D 车辆查看器 - 按照模型渲染差异说明配置
        class Vehicle3DViewer {
            constructor(canvas) {
                this.canvas = canvas;
                this.scene = new THREE.Scene();
                this.mixer = null;
                this.animations = {};
                this.model = null;
                this._wheelLabelsDirty = true;
                this._lastWheelUpdateTime = 0;
                this.raycaster = new THREE.Raycaster();
                this.mouse = new THREE.Vector2();
                
                // 渲染器配置
                this.renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
                this.renderer.setSize(canvas.clientWidth, canvas.clientHeight);
                this.renderer.setPixelRatio(window.devicePixelRatio);
                this.renderer.setClearColor(0xffffff, 0);
                this.renderer.outputColorSpace = THREE.SRGBColorSpace;
                this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
                this.renderer.toneMappingExposure = 1.0;
                // 阴影常开（只有车内聚光会投射，车外没光源投射，几乎不额外花钱）
                this.renderer.shadowMap.enabled = true;
                this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
                
                // 相机配置 - 根据容器尺寸自适应
                const aspect = canvas.clientWidth / canvas.clientHeight;
                this.camera = new THREE.PerspectiveCamera(10, aspect, 0.3, 100);
                // 根据容器尺寸计算相机距离
                const baseDistance = 28;
                this.cameraDistance = baseDistance / Math.min(aspect, 1);
                this.camera.position.set(this.cameraDistance * 0.68, this.cameraDistance * 0.08, this.cameraDistance * 0.71);
                this.camera.lookAt(0, 0, 0);
                
                // 灯光系统 - 适度亮度
                this.ambientLight = new THREE.AmbientLight(0xffffff, 0.4);
                this.scene.add(this.ambientLight);
                
                const directionalLight = new THREE.DirectionalLight(0xffffff, 0.6);
                directionalLight.position.set(0, 10, 0);
                this.scene.add(directionalLight);
                
                const directionalLight2 = new THREE.DirectionalLight(0xffffff, 0.3);
                directionalLight2.position.set(5, 5, 5);
                this.scene.add(directionalLight2);
                
                const pointLight = new THREE.PointLight(0xffffff, 1.2);
                pointLight.position.set(0, 8, 0);
                this.scene.add(pointLight);
                
                // 半球光增强可见性
                this.hemiLight = new THREE.HemisphereLight(0xffffff, 0x444444, 0.4);
                this.scene.add(this.hemiLight);
                
                // 轨道控制器
                this.controls = new THREE.OrbitControls(this.camera, canvas);
                this.controls.enableDamping = true;
                this.controls.enableZoom = false;
                this.controls.enablePan = false;
                this.controls.enableRotate = true;
                this.controls.maxPolarAngle = 1.56;
                this.controls.minPolarAngle = 1.3;
                this.controls.rotateSpeed = 0.5;
                this.controls.addEventListener('change', () => {
                    this._wheelLabelsDirty = true;
                });
                
                // 点击事件 - 进入顶视图（区分点击和拖动）
                this.isTopView = false;
                this.isDragging = false;
                // 车内视角：双指撑开进车内，双指捏合回车外
                this.isInterior = false;
                this._ptrs = new Map();
                this._pinchStart = 0;
                this.canvas.addEventListener('pointerdown', (e) => {
                    this.isDragging = false;
                    this._ptrs.set(e.pointerId, { x: e.clientX, y: e.clientY });
                    if (this._ptrs.size === 2) {
                        this.isDragging = true;   // 双指不算点击
                        this._pinchStart = this._pinchDist();
                        // 记下撑开前的视角，回来时原样还原
                        this._prePinchCam = {
                            pos: this.camera.position.clone(),
                            look: this.controls.target.clone(),
                            fov: this.camera.fov,
                            near: this.camera.near
                        };
                        this.controls.enabled = false;
                    }
                });
                this.canvas.addEventListener('pointermove', (e) => {
                    if (!this._ptrs.has(e.pointerId)) return;
                    this.isDragging = true;
                    this._ptrs.set(e.pointerId, { x: e.clientX, y: e.clientY });
                    if (this._ptrs.size < 2 || !this._pinchStart) return;
                    const d = this._pinchDist();
                    if (!this.isInterior && d > this._pinchStart * 1.35) this.enterInterior();
                    else if (this.isInterior && d < this._pinchStart * 0.70) this.exitInterior();
                });
                const endPtr = (e) => {
                    this._ptrs.delete(e.pointerId);
                    if (this._ptrs.size < 2) this._pinchStart = 0;
                    if (this._ptrs.size === 0 && !this.isInterior && !this.isTopView) {
                        this.controls.enabled = true;
                    }
                };
                this.canvas.addEventListener('pointerup', (e) => {
                    endPtr(e);
                    if (!this.isDragging) {
                        e.stopPropagation();
                        this.toggleTopView();
                    }
                });
                this.canvas.addEventListener('pointercancel', endPtr);
                
                // 过场虚化层：切镜头时画面糊一下，掩盖跳变
                this.camBlur = document.getElementById('cam-blur');
                try {
                    this._hasBackdrop = !!(window.CSS && CSS.supports &&
                        (CSS.supports('backdrop-filter', 'blur(4px)') || CSS.supports('-webkit-backdrop-filter', 'blur(4px)')));
                } catch (e) { this._hasBackdrop = false; }
                // 兜底用的黑场遮罩
                try {
                    const mask = document.createElement('div');
                    mask.style.cssText = 'position:absolute;inset:0;background:#0B0C10;opacity:0;' +
                        'pointer-events:none;transition:opacity .14s linear;z-index:5;';
                    this.canvas.parentElement.appendChild(mask);
                    this.camMask = mask;
                } catch (e) { this.camMask = null; }

                this.loadEnvironment();
                this.animate();
            }
            
            toggleTopView() {
                this.setTopView(!this.isTopView);
            }

            /** 幂等：已经是这个状态就直接返回，避免和 setMore 互相触发 */
            setTopView(on) {
                if (this.isInterior) return;   // 车内视角下不切俯视
                on = !!on;
                if (this.isTopView === on) return;
                this.isTopView = on;

                const d = this.cameraDistance || 28;
                const hint = document.getElementById('stage-hint');
                const stage = this.canvas.parentElement;

                if (on) {
                    // 禁用控制器，相机由俯视独占
                    this.controls.enabled = false;
                    this.controls.maxPolarAngle = Math.PI;
                    this.controls.minPolarAngle = 0;
                    // 正上方俯视：车头朝屏幕上方
                    // 俯视距离单独算：车长在屏幕上竖直摆，比斜视角占的高度大得多，
                    // 直接沿用斜视距离会顶到上下卡片。0.86 = 车长占画面 86%
                    const dTop = this.fitDistance(0.86, new THREE.Vector3(0, 1, 0.01));
                    const topY = (isFinite(dTop) && dTop > 0) ? dTop : d * 1.45;
                    // 正上方俯视：车头朝屏幕上方
                    this.animateCamera(0, topY, 0.001, 0, 0, 1);
                    if (hint) hint.textContent = '俯视中 · 点击返回';
                    if (stage) stage.classList.add('top');
                    // 俯视时顺手把车况详情展开（setMore 里也会调 setTopView，幂等不会打转）
                    if (typeof window.setMore === 'function') window.setMore(true);
                    setTimeout(() => {
                        if (this.isTopView && typeof window.setMore === 'function') window.setMore(true);
                    }, 260);
                    setTimeout(() => {
                        if (this.isTopView) this.showWheelLabels();
                    }, 620);
                } else {
                    // 退出回固定的斜视机位（车头朝左前 3/4），不是回进俯视前那个角度。
                    // 距离按这个方向现算、取 0.84，与 autoFrame 的目标同一个值
                    const fitBack = this.fitDistance(0.84, new THREE.Vector3(0.68, 0.08, 0.71));
                    const k = (isFinite(fitBack) && fitBack > 0) ? fitBack : d * 1.47;
                    this.animateCamera(0.68 * k, 0.08 * k, 0.71 * k, 0, 1, 0);
                    this.controls.target.set(0, 0, 0);
                    this._autoHoldUntil = performance.now() + 350;
                    if (hint) hint.textContent = '拖动旋转 · 点击俯视看胎压';
                    if (stage) stage.classList.remove('top');
                    if (typeof window.setMore === 'function') window.setMore(false);
                    this.hideWheelLabels();
                }
            }

            // 相机补间：交给主循环逐帧推进，帧率低也能走到终点
            animateCamera(x, y, z, upX, upY, upZ) {
                this._cam = {
                    from: this.camera.position.clone(),
                    to: new THREE.Vector3(x, y, z),
                    fromUp: this.camera.up.clone(),
                    toUp: new THREE.Vector3(upX || 0, upY === undefined ? 1 : upY, upZ || 0),
                    fromLook: new THREE.Vector3(0, 0, 0),
                    toLook: new THREE.Vector3(0, 0, 0),
                    fromFov: this.camera.fov,
                    toFov: this.camera.fov,
                    t0: performance.now(),
                    dur: 700
                };
            }

            /** 曲线补间：从当前机位经 ctrl 点飞到 toPos，起收都平滑 */
            animateCamPath(toPos, ctrl, look, fov, dur, opts) {
                const fwd = new THREE.Vector3(0, 0, -1).applyQuaternion(this.camera.quaternion).multiplyScalar(3);
                this._cam = {
                    from: this.camera.position.clone(),
                    to: new THREE.Vector3(toPos[0], toPos[1], toPos[2]),
                    ctrl: new THREE.Vector3(ctrl[0], ctrl[1], ctrl[2]),
                    fromUp: this.camera.up.clone(),
                    toUp: new THREE.Vector3(0, 1, 0),
                    fromLook: this.camera.position.clone().add(fwd),
                    toLook: new THREE.Vector3(look[0], look[1], look[2]),
                    fromFov: this.camera.fov,
                    toFov: fov === undefined ? this.camera.fov : fov,
                    t0: performance.now(),
                    dur: dur || 900,
                    onRestore: opts && opts.onRestore,
                    restoreAt: opts && opts.restoreAt,
                    fovDelay: opts && opts.fovDelay
                };
            }

            /** 通用补间：位置 + 朝向 + 视角大小 */
            animateCamLook(pos, look, fov, dur, up, opts) {
                const toLookV = new THREE.Vector3(look[0], look[1], look[2]);
                // 起始视线就朝目标方向：飞行过程中画面不转，感觉是直接冲进去而不是绕车
                const dir = toLookV.clone().sub(this.camera.position).normalize().multiplyScalar(3);
                this._cam = {
                    from: this.camera.position.clone(),
                    to: new THREE.Vector3(pos[0], pos[1], pos[2]),
                    fromUp: this.camera.up.clone(),
                    toUp: new THREE.Vector3(...(up || [0, 1, 0])),
                    fromLook: this.camera.position.clone().add(dir),
                    toLook: toLookV,
                    fromFov: this.camera.fov,
                    toFov: fov === undefined ? this.camera.fov : fov,
                    t0: performance.now(),
                    dur: dur || 700,
                    onRestore: opts && opts.onRestore,
                    restoreAt: opts && opts.restoreAt,
                    ease: opts && opts.ease,
                    onArrive: opts && opts.onArrive,
                    blur: opts && opts.blur,
                    onProgress: opts && opts.onProgress
                };
            }

            stepCamera(now) {
                const c = this._cam;
                if (!c) return false;
                const p = Math.min(1, (now - c.t0) / c.dur);
                // 曲线路径用 easeInOut，起步和收尾都不顿
                const e = (c.ctrl || c.ease === 'inout')
                    ? (p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2)
                    : 1 - Math.pow(1 - p, 3); // easeOutCubic
                if (c.ctrl) {
                    const t = e, it = 1 - t;
                    this.camera.position.set(
                        it * it * c.from.x + 2 * it * t * c.ctrl.x + t * t * c.to.x,
                        it * it * c.from.y + 2 * it * t * c.ctrl.y + t * t * c.to.y,
                        it * it * c.from.z + 2 * it * t * c.ctrl.z + t * t * c.to.z
                    );
                } else {
                    this.camera.position.lerpVectors(c.from, c.to, e);
                }
                if (c.blur && this.camBlur) {
                    const b = c.blur;
                    let k;
                    if (b.mode === 'bell') {
                        // 峰值后置：最糊的一下正好压在穿车壳的时候
                        const peak = b.peak || 0.86;
                        k = p < peak
                            ? Math.sin(Math.PI * 0.5 * (p / peak))
                            : Math.cos(Math.PI * 0.5 * ((p - peak) / (1 - peak)));
                    }
                    else if (b.mode === 'in') k = Math.pow(p, 2.2);
                    else k = Math.pow(1 - p, 1.6);
                    this._setBlur(b.max * k);
                }
                if (c.onProgress) c.onProgress(p);
                if (c.onRestore && !c._restored && p >= (c.restoreAt || 0.5)) {
                    c._restored = true;
                    c.onRestore();
                }
                this.camera.up.lerpVectors(c.fromUp, c.toUp, e);
                this.camera.lookAt(c.fromLook.clone().lerp(c.toLook, e));
                if (c.toFov !== c.fromFov) {
                    // 视角和位置用同一条缓动，推进和展开同步，不会先缩小再进入
                    this.camera.fov = c.fromFov + (c.toFov - c.fromFov) * e;
                    this.camera.updateProjectionMatrix();
                }
                this._wheelLabelsDirty = true;
                if (p >= 1) {
                    this._cam = null;
                    if (c.onArrive) c.onArrive();
                    if (this._camQueue && this._camQueue.length) {
                        const n = this._camQueue.shift();
                        if (typeof n.before === 'function') n.before();
                        this.animateCamLook(n.pos, n.look, n.fov, n.dur, n.up);
                        return true;
                    }
                    if (!this.isTopView && !this.isInterior) {
                        this.controls.maxPolarAngle = 1.56;
                        this.controls.minPolarAngle = 1.3;
                        this.controls.enabled = true;
                    }
                }
                return true;
            }

            /** 双指撑开：镜头坐进驾驶位，藏掉车身外壳 */
            _pinchDist() {
                const a = [...this._ptrs.values()];
                if (a.length < 2) return 0;
                return Math.hypot(a[0].x - a[1].x, a[0].y - a[1].y);
            }

            enterInterior() {
                if (this.isInterior || !this.model) return;
                if (this.isTopView) return;   // 俯视角度下不进车内
                this.isInterior = true;
                this._pinchStart = 0;
                this._outCam = this._prePinchCam || {
                    pos: this.camera.position.clone(),
                    look: this.controls.target.clone(),
                    fov: this.camera.fov,
                    near: this.camera.near
                };
                this.controls.enabled = false;
                this.camera.near = 0.03;
                this.camera.updateProjectionMatrix();
                // 灯光先准备好，亮度在飞行途中按进度渐入
                this._lightBackup = {
                    amb: this.ambientLight ? this.ambientLight.intensity : 0.4,
                    hemi: this.hemiLight ? this.hemiLight.intensity : 0.4
                };
                if (!this.interiorLight) {
                    this.interiorLight = new THREE.PointLight(0xffffff, 1.7, 3.4, 2);
                    this.scene.add(this.interiorLight);
                }
                this.interiorLight.position.set(0, 0.66, 0.42);
                this.interiorLight.visible = true;
                // 一盏左上方的聚光：让中控台有明暗过渡，别像平涂
                if (!this.cabinSpot) {
                    this.cabinSpot = new THREE.SpotLight(0xfff1e0, 9, 4.5, Math.PI * 0.30, 0.65, 1.1);
                    this.cabinSpot.castShadow = true;
                    this.cabinSpot.shadow.mapSize.set(2048, 2048);
                    this.cabinSpot.shadow.bias = -0.0004;
                    this.cabinSpot.shadow.radius = 3;
                    this.cabinSpot.shadow.camera.near = 0.1;
                    this.cabinSpot.shadow.camera.far = 4.0;
                    this.cabinSpot.position.set(-0.75, 1.05, 0.55);
                    this.scene.add(this.cabinSpot);
                    this.scene.add(this.cabinSpot.target);
                }
                this.cabinSpot.target.position.set(0.05, 0.30, 0.30);
                this.cabinSpot.visible = true;
                // 补一盏侧面柔光，别让内饰只被一个点光源硬打
                if (!this.interiorLight2) {
                    this.interiorLight2 = new THREE.PointLight(0xffffff, 0.85, 3.0, 2);
                    this.scene.add(this.interiorLight2);
                }
                this.interiorLight2.position.set(-0.55, 0.72, 0.15);
                this.interiorLight2.visible = true;
                // 内饰材质：环境反射给足，纯黑塑料提亮一点，不然近看是死块
                if (this.model) this.model.traverse(o => {
                    if (!o.isMesh || !/_Int$/.test(o.name)) return;
                    const mats = Array.isArray(o.material) ? o.material : [o.material];
                    mats.forEach(m => {
                        if (!m) return;
                        if (!m.userData.__origColor && m.color) m.userData.__origColor = m.color.clone();
                        if (m.color) {
                            const c = m.userData.__origColor.clone();
                            const lum = c.r * 0.299 + c.g * 0.587 + c.b * 0.114;
                            if (lum < 0.10) c.lerp(new THREE.Color(0.09, 0.09, 0.10), 0.20);
                            m.color.copy(c);
                        }
                        if (m.envMapIntensity !== undefined) m.envMapIntensity = 1.15;
                        m.needsUpdate = true;
                    });
                });
                this._headMats = [];
                this.model.traverse(o => {
                    if (!o.isMesh || !/WhiteMattePlastic/.test(o.name)) return;
                    const m = o.material;
                    if (!m || !m.color) return;
                    if (!m.userData.__origColor) m.userData.__origColor = m.color.clone();
                    this._headMats.push(m);
                });
                // 一条直线一口气飞进驾驶位：位置和视角都连续，中段最糊
                this._cabinBase = new THREE.Vector3(0.00, 0.53, -0.05);
                this._cabinLook = new THREE.Vector3(0.00, 0.25, 1.95);
                const FLY_MS = 900;   // 飞进驾驶位的时长，读数冲顶要和它同一刻到顶
                this.animateCamLook([0.00, 0.53, -0.05], [0.00, 0.25, 1.95], 70, FLY_MS, undefined, {
                    ease: 'inout',
                    onProgress: (p) => this._lightStep(p, true)
                });
                const stage = this.canvas.parentElement;
                if (stage) stage.classList.add('is-interior');
                if (typeof window.setMore === 'function') {
                    window.setMore(true);
                    setTimeout(() => window.setMore(true), 260);
                }
                const cd = document.getElementById('cabin-data');
                if (cd) {
                    cd.classList.remove('hide');
                    cd.classList.remove('in');
                    void cd.offsetWidth;          // 强制重排，让过渡从头播
                    cd.classList.add('in');
                }
                if (window.playCabinIntro) window.playCabinIntro(FLY_MS);
                const hint = document.getElementById('stage-hint');
                if (hint) hint.textContent = '车内视角 · 双指捏合回到车外';
            }

            exitInterior() {
                if (!this.isInterior) return;
                this.isInterior = false;
                this._cabinBase = null;
                this._pinchStart = 0;
                const c = this._outCam || {
                    pos: new THREE.Vector3(19, 2.2, 19.8), look: new THREE.Vector3(0, 0, 0), fov: 10, near: 0.3
                };
                // 反着飞回去，灯光和顶棚在途中渐出
                this.animateCamLook(c.pos.toArray(), c.look.toArray(), c.fov, 900, undefined, {
                    ease: 'inout',
                    onProgress: (p) => this._lightStep(p, false),
                    onArrive: () => {
                        // 精确回到进入前的机位，避免退出后车漆高光角度变了
                        this.camera.position.copy(c.pos);
                        this.camera.up.set(0, 1, 0);
                        this.camera.lookAt(c.look);
                        this.controls.target.copy(c.look);
                        this.camera.near = c.near;
                        this.camera.updateProjectionMatrix();
                        if (this.interiorLight) this.interiorLight.visible = false;
                if (this.cabinSpot) this.cabinSpot.visible = false;
                        if (this.interiorLight2) this.interiorLight2.visible = false;
                        if (this.model) this.model.traverse(o => {
                            if (!o.isMesh) return;
                            const mats = Array.isArray(o.material) ? o.material : [o.material];
                            mats.forEach(m => {
                                if (m && m.color && m.userData.__origColor) {
                                    m.color.copy(m.userData.__origColor);
                                    m.needsUpdate = true;
                                }
                            });
                        });
                        const st = this.canvas.parentElement;
                        if (st) st.classList.remove('is-interior');
                        if (typeof window.setMore === 'function') window.setMore(false);
                        const cd = document.getElementById('cabin-data');
                        if (cd) cd.classList.remove('in');
                        if (!this.isTopView) this.controls.enabled = true;
                    }
                });
                const hint = document.getElementById('stage-hint');
                if (hint) hint.textContent = '拖动旋转 · 点击俯视看胎压';
            }

            /** 设置过场虚化强度 */
            _setBlur(px) {
                const v = Math.max(0, px);
                if (this._hasBackdrop && this.camBlur) {
                    const t = v.toFixed(1) + 'px';
                    this.camBlur.style.backdropFilter = 'blur(' + t + ')';
                    this.camBlur.style.webkitBackdropFilter = 'blur(' + t + ')';
                    return;
                }
                // 老内核没有 backdrop-filter，就直接糊画布
                if (this.canvas) this.canvas.style.filter = v > 0.15 ? 'blur(' + v.toFixed(1) + 'px)' : '';
            }

            /** 车内灯光按进度渐入/渐出 */
            _lightStep(p, entering) {
                const base = this._lightBackup || { amb: 0.4, hemi: 0.4 };
                const k = Math.min(1, Math.max(0, (p - 0.12) / 0.72));
                const w = entering ? k : (1 - k);
                if (this.ambientLight) this.ambientLight.intensity = base.amb + (0.68 - base.amb) * w;
                if (this.hemiLight) this.hemiLight.intensity = base.hemi + (0.42 - base.hemi) * w;
                // 车内补光和聚光也按进度渐入渐出，别在动画结束时一刀切
                if (this.interiorLight) {
                    this.interiorLight.intensity = 2.8 * w;
                    this.interiorLight.visible = w > 0.01;
                }
                if (this.cabinSpot) {
                    this.cabinSpot.intensity = 17 * w;
                    this.cabinSpot.visible = w > 0.01;
                }
                // 顶棚内衬跟着一起渐变，别在结束时一下子变白
                if (this._headMats) {
                    const f = 1 - 0.58 * w;
                    for (let i = 0; i < this._headMats.length; i++) {
                        const m = this._headMats[i];
                        if (m.userData.__origColor) {
                            m.color.copy(m.userData.__origColor).multiplyScalar(f);
                        }
                    }
                }
            }

            /** 顶棚内衬是纯白，进车内压暗一档，出来还原 */
            _dimHeadliner(on) {
                if (!this.model) return;
                this.model.traverse(o => {
                    if (!o.isMesh || !/WhiteMattePlastic/.test(o.name)) return;
                    const m = o.material;
                    if (!m || !m.color) return;
                    if (!m.userData.__origColor) m.userData.__origColor = m.color.clone();
                    m.color.copy(m.userData.__origColor);
                    if (on) m.color.multiplyScalar(0.42);
                    m.needsUpdate = true;
                });
            }

            updateDetailData() {
                const data = window.app?.apiData;
                if (!data) return;
                if (!document.getElementById('detail-lock')) return;
                
                // 车锁状态
                const locks = [data.driverDoorLock, data.passengerDoorLock, data.leftRearDoorLock, data.rightRearDoorLock];
                const lockOpen = locks.some(v => v === 1);
                document.getElementById('detail-lock').textContent = lockOpen ? '已解锁' : '已上锁';
                document.getElementById('detail-lock').className = `detail-value ${lockOpen ? 'open' : 'closed'}`;
                
                // 车门状态
                const doors = [data.leftFrontDoor, data.rightFrontDoor, data.leftRearDoor, data.rightRearDoor];
                const doorOpen = doors.some(v => v === 1);
                document.getElementById('detail-door').textContent = doorOpen ? '未关' : '已关';
                document.getElementById('detail-door').className = `detail-value ${doorOpen ? 'open' : 'closed'}`;
                
                // 车窗状态
                const windows = [data.diverWindow, data.passengerWindow, data.leftRearWindow, data.rightRearWindow];
                const windowOpen = windows.some(v => v === 1);
                document.getElementById('detail-window').textContent = windowOpen ? '未关' : '已关';
                document.getElementById('detail-window').className = `detail-value ${windowOpen ? 'open' : 'closed'}`;
                
                // 天窗状态
                const sunroofOpen = data.sunroof === 1;
                document.getElementById('detail-sunroof').textContent = sunroofOpen ? '已开' : '已关';
                document.getElementById('detail-sunroof').className = `detail-value ${sunroofOpen ? 'open' : 'closed'}`;
                
                // 后备箱状态
                const trunkOpen = data.trunk === 1;
                document.getElementById('detail-trunk').textContent = trunkOpen ? '已开' : '已关';
                document.getElementById('detail-trunk').className = `detail-value ${trunkOpen ? 'open' : 'closed'}`;
                
                // 车灯状态
                const lights = [data.lowBeam, data.highBeam, data.frontFogLight, data.rearFogLight, data.positionLight];
                const lightOn = lights.some(v => v === 1);
                document.getElementById('detail-light').textContent = lightOn ? '已开' : '已关';
                document.getElementById('detail-light').className = `detail-value ${lightOn ? 'on' : 'off'}`;
                
                // 第二页：系统状态
                const airStatus = data.airStatus === 1;
                document.getElementById('detail-air').textContent = airStatus ? '已开' : '已关';
                document.getElementById('detail-air').className = `detail-value ${airStatus ? 'on' : 'off'}`;
                
                const engineOn = data.engineStatus === 2;   // 1 是上电，2 才是运转中
                document.getElementById('detail-engine').textContent = engineOn ? '运行中' : '已熄火';
                document.getElementById('detail-engine').className = `detail-value ${engineOn ? 'on' : 'off'}`;
                
                const batteryStatus = data.powerBatteryStatus === 0 ? '正常' : '异常';
                document.getElementById('detail-battery').textContent = batteryStatus;
                document.getElementById('detail-battery').className = `detail-value ${data.powerBatteryStatus === 0 ? 'closed' : 'open'}`;
                
                document.getElementById('detail-voltage').textContent = (data.batteryVoltage || 0) + ' V';
                
                const systems = [data.absStatus, data.engineSystemStatus, data.transmissionSystemStatus, data.airbagSystemStatus];
                const systemOk = systems.every(v => v === 0);
                document.getElementById('detail-system').textContent = systemOk ? '正常' : '异常';
                document.getElementById('detail-system').className = `detail-value ${systemOk ? 'closed' : 'open'}`;
                
                const tire = document.getElementById('detail-tire');
                if (tire) {
                    const fl = data.lfTyrePressure || 0;
                    const fr = data.rfTyrePressure || 0;
                    const rl = data.lrTyrePressure || 0;
                    const rr = data.rrTyrePressure || 0;
                    tire.textContent = `${fl}/${fr}/${rl}/${rr}`;
                }
                
                document.getElementById('detail-env-temp').textContent = (data.environmentalTemp || 0) + ' ℃';
                
                // 第三页：油量油耗里程
                document.getElementById('detail-fuel').textContent = (data.fuelLeftover || data.remainingFuel || 0) + ' L';
                document.getElementById('detail-range').textContent = (data.remainedOilMile || 0) + ' km';
                document.getElementById('detail-consumption').textContent = (data.fuelConsumption100km || 0) + ' L';
                document.getElementById('detail-total-oil').textContent = (data.igniteCumulativeOil || 0) + ' L';
                document.getElementById('detail-odometer').textContent = (data.totalOdometer || 0) + ' km';
                document.getElementById('detail-trip').textContent = (data.igniteCumulativeMileage || 0) + ' km';
                
                // 第四页：其他信息
                document.getElementById('detail-speed').textContent = (data.vehicleSpeed || data.speed || 0) + ' km/h';
                document.getElementById('detail-rpm').textContent = rpmText(data.engineSpeed);
                document.getElementById('detail-water-temp').textContent = (data.engineWaterTemp || 0) + ' ℃';
                document.getElementById('detail-voltage').textContent = (data.batteryVoltage || 0) + ' V';
                document.getElementById('detail-altitude').textContent = (data.alti || 0) + ' m';
                document.getElementById('detail-signal').textContent = (data.signaIntensity || data.networkType || 0) + '%';
                
                // 初始化分页切换
                this.initDetailSlider();
            }

            initDetailSlider() {
                const pages = document.querySelectorAll('.detail-page');
                const dots = document.querySelectorAll('.detail-dot');
                if (!pages.length || !dots.length) return;
                if (pages[0]._init) return;
                pages[0]._init = true;
                
                let currentPage = 0;
                
                const goToPage = (page) => {
                    currentPage = page;
                    pages.forEach((p, i) => {
                        p.classList.toggle('active', i === page);
                    });
                    dots.forEach((dot, i) => {
                        dot.classList.toggle('active', i === page);
                    });
                };
                
                // 初始化第一页
                goToPage(0);
                
                // 点击指示器切换
                dots.forEach(dot => {
                    dot.addEventListener('click', (e) => {
                        e.stopPropagation();
                        goToPage(parseInt(dot.dataset.page));
                    });
                });
                
                // 触摸滑动切换
                const slider = document.getElementById('detail-slider');
                let startX = 0;
                let startY = 0;
                let isDragging = false;
                
                slider.addEventListener('touchstart', (e) => {
                    startX = e.touches[0].clientX;
                    startY = e.touches[0].clientY;
                    isDragging = true;
                });
                
                slider.addEventListener('touchend', (e) => {
                    if (!isDragging) return;
                    isDragging = false;
                    const endX = e.changedTouches[0].clientX;
                    const endY = e.changedTouches[0].clientY;
                    const diffX = startX - endX;
                    const diffY = startY - endY;
                    
                    // 只处理水平滑动，忽略垂直滑动
                    if (Math.abs(diffX) > Math.abs(diffY) && Math.abs(diffX) > 50) {
                        if (diffX > 0 && currentPage < 3) {
                            goToPage(currentPage + 1);
                        } else if (diffX < 0 && currentPage > 0) {
                            goToPage(currentPage - 1);
                        }
                    }
                });
            }

            showDetailModal(type) {
                const data = window.app?.apiData;
                if (!data) return;
                
                const modal = document.getElementById('detail-modal');
                const title = document.getElementById('detail-modal-title');
                const body = document.getElementById('detail-modal-body');
                
                let items = [];
                
                switch(type) {
                    case 'lock':
                        title.textContent = '车锁详情';
                        items = [
                            { label: '主驾车锁', value: data.driverDoorLock, isLock: true },
                            { label: '副驾车锁', value: data.passengerDoorLock, isLock: true },
                            { label: '左后车锁', value: data.leftRearDoorLock, isLock: true },
                            { label: '右后车锁', value: data.rightRearDoorLock, isLock: true }
                        ];
                        break;
                    case 'door':
                        title.textContent = '车门详情';
                        items = [
                            { label: '主驾车门', value: data.leftFrontDoor, isOpen: true },
                            { label: '副驾车门', value: data.rightFrontDoor, isOpen: true },
                            { label: '左后车门', value: data.leftRearDoor, isOpen: true },
                            { label: '右后车门', value: data.rightRearDoor, isOpen: true }
                        ];
                        break;
                    case 'window':
                        title.textContent = '车窗详情';
                        items = [
                            { label: '主驾车窗', value: data.diverWindow, isOpen: true },
                            { label: '副驾车窗', value: data.passengerWindow, isOpen: true },
                            { label: '左后车窗', value: data.leftRearWindow, isOpen: true },
                            { label: '右后车窗', value: data.rightRearWindow, isOpen: true }
                        ];
                        break;
                    case 'sunroof':
                        title.textContent = '天窗详情';
                        items = [
                            { label: '天窗', value: data.sunroof, isOpen: true }
                        ];
                        break;
                    case 'trunk':
                        title.textContent = '后备箱详情';
                        items = [
                            { label: '后备箱', value: data.trunk, isOpen: true },
                            { label: '引擎盖', value: data.hood, isOpen: true }
                        ];
                        break;
                    case 'light':
                        title.textContent = '车灯详情';
                        items = [
                            { label: '近光灯', value: data.lowBeam, isLight: true },
                            { label: '远光灯', value: data.highBeam, isLight: true },
                            { label: '前雾灯', value: data.frontFogLight, isLight: true },
                            { label: '后雾灯', value: data.rearFogLight, isLight: true },
                            { label: '位置灯', value: data.positionLight, isLight: true },
                            { label: '左转向灯', value: data.leftTurnSignal, isLight: true },
                            { label: '右转向灯', value: data.rightTurnSignal, isLight: true }
                        ];
                        break;
                    case 'air':
                        title.textContent = '空调详情';
                        const airData = data.air || {};
                        items = [
                            { label: '空调状态', value: data.airStatus, isLight: true },
                            { label: '设定温度', value: data.airConditioningSetTemperature + '℃', isText: true },
                            { label: '车内温度', value: (data.vehicleTemperature || 0) + '℃', isText: true },
                            { label: '风量', value: airData.wind || '--', isText: true },
                            { label: '循环模式', value: data.airRecycleStatus === 1 ? '内循环' : '外循环', isText: true },
                            { label: '空气质量', value: (data.airQualityInCarLevel || 0) + '级', isText: true }
                        ];
                        break;
                    case 'engine':
                        title.textContent = '发动机详情';
                        items = [
                            { label: '发动机状态', value: data.engineStatus, isLight: true },
                            { label: '转速', value: rpmText(data.engineSpeed), isText: true },
                            { label: '水温', value: (data.engineWaterTemp || 0) + '℃', isText: true },
                            { label: '冷却液状态', value: data.engineCoolantStatus, isLight: true },
                            { label: '启动时间', value: data.ignitionTime || '--', isText: true }
                        ];
                        break;
                    case 'system':
                        title.textContent = '系统状态详情';
                        items = [
                            { label: 'ABS', value: data.absStatus, isLight: true },
                            { label: '发动机系统', value: data.engineSystemStatus, isLight: true },
                            { label: '变速箱系统', value: data.transmissionSystemStatus, isLight: true },
                            { label: '安全气囊', value: data.airbagSystemStatus, isLight: true },
                            { label: '稳定控制', value: data.vehicleStabilityControlSystemStatus, isLight: true },
                            { label: '助力转向', value: data.assistantSteeringStatus, isLight: true },
                            { label: '无钥匙启动', value: data.keylessEntryStartSystemStatus, isLight: true }
                        ];
                        break;
                }
                
                body.innerHTML = items.map(item => {
                    let statusText, statusClass;
                    if (item.isText) {
                        statusText = item.value;
                        statusClass = '';
                    } else if (item.isLock) {
                        statusText = item.value === 1 ? '已解锁' : '已上锁';
                        statusClass = item.value === 1 ? 'open' : 'closed';
                    } else if (item.isLight) {
                        statusText = item.value === 1 ? '已开启' : '已关闭';
                        statusClass = item.value === 1 ? 'on' : 'off';
                    } else if (item.isOpen) {
                        statusText = item.value === 1 ? '已开启' : '已关闭';
                        statusClass = item.value === 1 ? 'open' : 'closed';
                    } else {
                        statusText = item.value === 1 ? '正常' : '异常';
                        statusClass = item.value === 0 ? 'closed' : 'open';
                    }
                    return `<div class="detail-modal-item">
                        <span class="detail-modal-item-label">${item.label}</span>
                        <span class="detail-modal-item-value ${statusClass}">${statusText}</span>
                    </div>`;
                }).join('');
                
                modal.style.display = 'flex';
            }

            hideDetailModal() {
                document.getElementById('detail-modal').style.display = 'none';
            }
            
            // 俯视标注（四轮胎压 + 机盖电压）由 overlay.js 负责

            showWheelLabels() {
                if (window.CarOverlay) window.CarOverlay.show(this);
            }

            hideWheelLabels() {
                if (window.CarOverlay) window.CarOverlay.hide();
            }

            loadEnvironment() {
                const cubePromise = new Promise((resolve) => {
                    const cubeLoader = new THREE.CubeTextureLoader();
                    cubeLoader.load([
                        'textures/cube/px.png', 'textures/cube/nx.png',
                        'textures/cube/py.png', 'textures/cube/ny.png',
                        'textures/cube/pz.png', 'textures/cube/nz.png'
                    ], resolve, undefined, () => {
                        const rgbeLoader = new THREE.RGBELoader();
                        rgbeLoader.load('textures/HDR_250.hdr', (hdrTexture) => {
                            hdrTexture.mapping = THREE.EquirectangularReflectionMapping;
                            resolve(hdrTexture);
                        }, undefined, () => resolve(null));
                    });
                });

                const modelPromise = new Promise((resolve, reject) => {
                    const loader = new THREE.GLTFLoader();
                    loader.setMeshoptDecoder(MeshoptDecoder);
                    loader.load(window.CAR_MODEL_FILE || '3D/C211.glb', resolve, undefined, reject);
                });

                Promise.all([cubePromise, modelPromise]).then(([envTexture, gltf]) => {
                    if (envTexture) {
                        this.scene.environment = envTexture;
                    }
                    this.onModelLoaded(gltf);
                }).catch((error) => {
                    console.error('资源加载失败:', error);
                });
            }

            onModelLoaded(gltf) {
                    this.model = gltf.scene;
                    this.model.scale.set(1, 1, 1);
                    
                    // 移除模型自带灯光
                    const lightsToRemove = [];
                    this.model.traverse((child) => {
                        if (child.isLight) lightsToRemove.push(child);
                    });
                    lightsToRemove.forEach(light => light.parent.remove(light));
                    
                    // 灯光部件精确配置
                    const lightVisibility = {
                        'Light_L_LOn_Ext': false,
                        'Light_R_LOn_Ext': false,
                        'Light_L_LOn_Door_FL': false,
                        'Light_R_LOn_Door_FR': false,
                        'Light_L_LOn_LuggageDoor': false,
                        'Light_R_LOn_LuggageDoor': false,
                        'Light_BL_LOn_Ext': false,
                        'Light_TL_LOn_Ext': false,
                        'Light_DRL_LOn_Ext': false,
                        'Light_HL_LOn_Ext': false,
                        'Light_TL_LOn_LuggageDoor': false,
                        'Light_BL_LOn_LuggageDoor': false,
                        'LightGlass_Ext': true,  // 唯一默认可见的灯光部件
                        'HightLight_Handle_FL': false
                    };
                    
                    // 应用材质覆盖和特殊处理
                    this.model.traverse((child) => {
                        if (!child.isMesh) return;
                        const name = child.name;
                        
                        // 处理车窗玻璃
                        if (name === 'WindowGlass_Ext') {
                            child.material.opacity = 0.6;
                            child.material.transparent = true;
                        }
                        
                        // 处理灯光部件 - 精确匹配
                        if (lightVisibility.hasOwnProperty(name)) {
                            if (child.material) {
                                child.material.blending = THREE.AdditiveBlending;
                            }
                            child.visible = lightVisibility[name];
                        }
                        
                        // 优化车漆材质（记下来，换色时统一改）
                        // 轮毂叫 GreyCarPaint_Wheel_*，别跟着车身一起变色
                        const isPaint = (name.includes('CarPaint') || name.includes('Body'))
                                        && !/wheel/i.test(name);
                        if (isPaint) {
                            const paintMat = new THREE.MeshPhysicalMaterial({
                                color: 0xffffff,
                                metalness: 0.1,
                                roughness: 0.4,
                                clearcoat: 1,
                                clearcoatRoughness: 0.2,
                                reflectivity: 0.5,
                                sheen: 0.1,
                                envMap: this.scene.environment,
                                envMapIntensity: 0.5
                            });
                            child.material = paintMat;
                            if (!this.paintMats) this.paintMats = [];
                            this.paintMats.push(paintMat);
                        }
                        
                        // 设置贴图翻转
                        if (child.material.map) {
                            child.material.map.flipY = false;
                        }
                        if (child.material.normalMap) {
                            child.material.normalMap.flipY = false;
                        }
                    });
                    
                    // 模型位置调整
                    this.model.position.set(0, -0.6, 0);
                    
                    this.model.traverse(o => {
                        if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; }
                    });
                    this.scene.add(this.model);
                    
                    // 存储动画
                    this.mixer = new THREE.AnimationMixer(this.model);
                    gltf.animations.forEach(clip => {
                        this.animations[clip.name] = clip;
                    });
                    
                    console.log('3D模型加载完成，动画:', Object.keys(this.animations));
                    
                    // 套用选好的车漆
                    this.applyPaint(window.CAR_PAINT || '#FFFFFF');

                    // 建车牌（贴图/位置在 buildPlates 里算；同时采自动取景用的轮廓点）
                    try { this.buildPlates(); } catch (e) { console.log('车牌构建失败', e); }

                    // 取景：按整车尺寸算距离，别让小屏/长屏把车缩成一小块
                    this.camera.position.set(0.68, 0.08, 0.71);
                    if (this.controls) this.controls.target.set(0, 0, 0);
                    const fitD = this.fitDistance(0.86);
                    if (isFinite(fitD) && fitD > 0) {
                        this.cameraDistance = fitD;
                        this.camera.position.set(fitD * 0.68, fitD * 0.08, fitD * 0.71);
                        this.camera.lookAt(0, 0, 0);
                        this.camera.updateMatrixWorld(true);
                    }
                    this.requestRender();

                    // 初始化车身状态
                    this.updateBodyStatus();
            }
            
            /** 换车漆：清漆层保留，只改底色 */

            // ---------------- 车牌（8.2.666 改版方案：3D 前后牌） ----------------
            // 每个车型的保险杠曲面都不一样，这里不写死高度：
            // 先按真实顶点建一张 2cm 的深度网格，再在“合理高度区间”里找一块
            // 0.44×0.14 完全落在实体面上、且起伏最小的位置，作为牌照座；
            // 最后按该处曲面的前后倾角把车牌贴上去，做到不悬空、不埋进车漆。
            /** 清漆层参数跟主题走：深底需要弱一点（否则整块牌发灰），浅底要强一点（否则死板） */
            _plateGlossTone() {
                let dark = true;
                try {
                    const raw = getComputedStyle(document.documentElement).getPropertyValue('--txt').trim();
                    const m = raw.match(/rgba?\(([^)]+)\)/);
                    let r = 255, gg = 255, b = 255;
                    if (m) { const v = m[1].split(',').map(Number); r = v[0]; gg = v[1]; b = v[2]; }
                    else if (/^#[0-9a-f]{6}$/i.test(raw)) {
                        r = parseInt(raw.slice(1, 3), 16); gg = parseInt(raw.slice(3, 5), 16); b = parseInt(raw.slice(5, 7), 16);
                    }
                    dark = (r * .299 + gg * .587 + b * .114) > 128;
                } catch (e) { }
                return dark ? { op: 0.35, color: 0x123a72 } : { op: 0.60, color: 0x164b8f };
            }

            refreshPlateGloss() {
                this.requestRender();
                const t = this._plateGlossTone();
                (this._plateFaces || []).forEach(f => {
                    f.grp.children.forEach(c => {
                        const m = c.material;
                        if (!m || m.blending !== THREE.AdditiveBlending) return;
                        m.opacity = t.op;
                        m.color.setHex(t.color);
                        m.needsUpdate = true;
                    });
                });
            }

            buildPlates() {
                if (!this.model) return;
                const model = this.model;
                model.updateMatrixWorld(true);

                // ---- 1. 采样顶点，建深度网格 ----
                const meshes = [];
                let total = 0;
                model.traverse(o => {
                    if (!o.isMesh || /shadow/i.test(o.name)) return;
                    if (/(^|_)Int(_|$)|Seat|Roof_Int|IP_Int/i.test(o.name)) return;
                    const pos = o.geometry.attributes.position;
                    if (!pos) return;
                    let den = 1;
                    if (pos.normalized) {
                        const a = pos.array;
                        den = (a instanceof Int8Array) ? 127 : (a instanceof Uint8Array) ? 255
                            : (a instanceof Int16Array) ? 32767 : 65535;
                    }
                    meshes.push({ o, pos, den });
                    total += pos.count;
                });
                if (!meshes.length) return;
                const stride = Math.max(1, Math.ceil(total / 90000));
                const fitEvery = Math.max(1, Math.floor(total / 4000));
                let fitN = 0;

                const CELL = 0.02;
                const gMax = new Map(), gMin = new Map();
                const fitPts = [];          // 抽稀后的轮廓点，用来算取景距离
                const v = new THREE.Vector3();
                let minY = Infinity, maxY = -Infinity;
                let minX = Infinity, maxX = -Infinity, minZ = Infinity, maxZ = -Infinity;
                for (const item of meshes) {
                    const mw = item.o.matrixWorld, pos = item.pos, den = item.den;
                    const idx = item.o.geometry.index;
                    const push = (x, y, z) => {
                        if (Math.abs(z) > 3.0 || Math.abs(x) > 2.0 || y < -2 || y > 3) return;
                        if (y < minY) minY = y;
                        if (y > maxY) maxY = y;
                        if (x < minX) minX = x;
                        if (x > maxX) maxX = x;
                        if (z < minZ) minZ = z;
                        if (z > maxZ) maxZ = z;
                        const k = Math.round(x / CELL) + '_' + Math.round(y / CELL);
                        const pmax = gMax.get(k); if (pmax === undefined || z > pmax) gMax.set(k, z);
                        const pmin = gMin.get(k); if (pmin === undefined || z < pmin) gMin.set(k, z);
                        if ((fitN++ % fitEvery) === 0) fitPts.push(x, y, z);
                    };
                    for (let i = 0; i < pos.count; i += stride) {
                        v.set(pos.getX(i) / den, pos.getY(i) / den, pos.getZ(i) / den).applyMatrix4(mw);
                        push(v.x, v.y, v.z);
                    }
                    // 大平面（牌照座、保险杠）顶点很稀，补一遍三角面中心点
                    const triCount = idx ? Math.floor(idx.count / 3) : Math.floor(pos.count / 3);
                    const tStep = Math.max(1, Math.ceil(triCount / 25000));
                    for (let t = 0; t < triCount; t += tStep) {
                        let cx = 0, cy = 0, cz = 0;
                        for (let k = 0; k < 3; k++) {
                            const vi = idx ? idx.getX(t * 3 + k) : (t * 3 + k);
                            v.set(pos.getX(vi) / den, pos.getY(vi) / den, pos.getZ(vi) / den).applyMatrix4(mw);
                            cx += v.x; cy += v.y; cz += v.z;
                        }
                        push(cx / 3, cy / 3, cz / 3);
                    }
                }
                const H = maxY - minY;
                if (!(H > 0.4)) return;
                this._fitPts = fitPts;
                this._bodyBox = new THREE.Box3(
                    new THREE.Vector3(minX, minY, minZ),
                    new THREE.Vector3(maxX, maxY, maxZ)
                );

                // 只认车头/车尾外壳附近 0.55m 内的点，别被车内零件带偏
                const nearF = maxZ - 0.55, nearR = minZ + 0.55;
                const surf = (sgn, x, y) => {
                    const cx = Math.round(x / CELL), cy = Math.round(y / CELL);
                    let best = sgn > 0 ? -Infinity : Infinity;
                    for (let dx = -1; dx <= 1; dx++) for (let dy = -1; dy <= 1; dy++) {
                        const z = (sgn > 0 ? gMax : gMin).get((cx + dx) + '_' + (cy + dy));
                        if (z === undefined) continue;
                        if (sgn > 0 ? z < nearF : z > nearR) continue;
                        if (sgn > 0 ? z > best : z < best) best = z;
                    }
                    return isFinite(best) ? best : null;
                };

                // ---- 2. 前脸方向：白色大灯 / 红色尾灯 ----
                let headZ = 0, tailZ = 0, hc = 0, tc = 0;
                model.traverse(o => {
                    if (!o.isMesh) return;
                    const c = new THREE.Box3().setFromObject(o).getCenter(new THREE.Vector3());
                    if (/Light_White|Light_HL|Head/i.test(o.name)) { headZ += c.z; hc++; }
                    if (/Light_Red|Tail/i.test(o.name)) { tailZ += c.z; tc++; }
                });
                headZ = hc ? headZ / hc : 0;
                tailZ = tc ? tailZ / tc : 0;
                const frontSign = hc && tc ? (headZ >= tailZ ? 1 : -1)
                                : hc ? (headZ >= 0 ? 1 : -1) : 1;

                // ---- 3. 车牌安装位：优先用逐车标定的牌照框矩形（PLATE_FIT） ----
                const base = (window.CAR_MODEL_FILE || '').split('/').pop();
                const mountCfg = (window.PLATE_MOUNT && window.PLATE_MOUNT[base]) || {};
                const fitCfg = (window.PLATE_FIT && window.PLATE_FIT[base]) || {};
                const mountOf = (sgn) => {
                    const key = sgn > 0 ? 'F' : 'R';
                    let f = mountCfg[key];
                    if (typeof f !== 'number') f = mountCfg.F;
                    if (typeof f !== 'number') f = 0.34;
                    return { f, yc: minY + H * f };
                };
                const fitOf = (sgn) => {
                    const f = fitCfg[sgn > 0 ? 'F' : 'R'];
                    return (f && typeof f.y === 'number' && typeof f.w === 'number') ? f : null;
                };

                // 换车时把上一台的牌面资源清掉，别让几何和材质一直挂着
                (this._plateFaces || []).forEach(f => {
                    if (f.grp.parent) f.grp.parent.remove(f.grp);
                    f.grp.traverse(o => {
                        if (!o.isMesh) return;
                        if (o.geometry) o.geometry.dispose();
                        if (o.material && o.material !== f.face.material) o.material.dispose();
                    });
                });

                const glossTone = this._plateGlossTone();   // 主题色每台车只探一次
                this._plateFaces = [];
                this._plateInfo = [];        // 诊断用：牌面定位参数，供排查取景用
                this._plateKey = null;       // 换车型要重画，不能命中上一台的缓存
                [1, -1].forEach(sgn => {
                    const fit = fitOf(sgn);
                    const mnt = mountOf(sgn);
                    const yc = fit ? fit.y : (mnt ? mnt.yc : minY + H * 0.34);
                    const pw = fit ? fit.w : 0.44;
                    const ph = fit ? fit.h : 0.14;
                    const hw = pw / 2, hh = ph / 2;

                    // 牌照框四周外沿（框内通常是镂空的深腔，取框外车身面作基准）
                    const edgeZ = (dx, dy) => surf(sgn, dx, yc + dy);
                    const ringPts = [
                        [-hw - 0.035, 0], [hw + 0.035, 0],
                        [0, hh + 0.030], [0, -hh - 0.030],
                        [-hw - 0.02, hh + 0.02], [hw + 0.02, hh + 0.02],
                        [-hw - 0.02, -hh - 0.02], [hw + 0.02, -hh - 0.02]
                    ];
                    const ringZ = [];
                    ringPts.forEach(pt => {
                        const z = edgeZ(pt[0], pt[1]);
                        if (z !== null) ringZ.push(z);
                    });
                    let zPlane;
                    if (ringZ.length) {
                        zPlane = sgn > 0 ? Math.max.apply(null, ringZ) : Math.min.apply(null, ringZ);
                    } else {
                        zPlane = sgn > 0 ? maxZ : minZ;
                    }
                    zPlane += sgn * 0.006;          // 凸出车漆 6mm，像真的装在牌架上

                    // 上下倾角（用框外上下沿估算）
                    const zTop = edgeZ(0, hh + 0.03), zBot = edgeZ(0, -hh - 0.03);
                    let slope = 0;
                    if (zTop !== null && zBot !== null) {
                        slope = (zTop - zBot) / (ph + 0.06);
                        if (!isFinite(slope) || Math.abs(slope) > 0.22) slope = 0;
                    }

                    const grp = new THREE.Group();
                    grp.name = '__plate_' + (sgn > 0 ? 'F' : 'R');

                    // 牌背：1.5mm 铝板边，露出一线厚度，牌子才不像贴纸
                    const back = new THREE.Mesh(
                        new THREE.BoxGeometry(pw + 0.007, ph + 0.005, 0.0045),
                        new THREE.MeshStandardMaterial({ color: 0x9aa1ac, roughness: .38, metalness: .75 })
                    );
                    back.position.z = -0.004;
                    grp.add(back);

                    const face = new THREE.Mesh(
                        new THREE.PlaneGeometry(pw, ph),
                        new THREE.MeshBasicMaterial({
                            color: 0xffffff, toneMapped: false, side: THREE.DoubleSide,
                            polygonOffset: true, polygonOffsetFactor: -4, polygonOffsetUnits: -4
                        })
                    );
                    face.position.z = 0.0005;
                    face.renderOrder = 6;
                    grp.add(face);

                    // 清漆/反光膜层：只吃环境反射、不吃漫反射（底色黑），
                    // 随视角变化出掠射高光，车牌才不像一张贴纸。
                    const gloss = new THREE.Mesh(
                        new THREE.PlaneGeometry(pw, ph),
                        new THREE.MeshStandardMaterial({
                            color: glossTone.color, metalness: 0.5, roughness: 0.13,
                            transparent: true, opacity: glossTone.op,
                            blending: THREE.AdditiveBlending,
                            depthWrite: false, side: THREE.DoubleSide,
                            // 必须比牌面更强的深度偏移，否则会被 face 的 polygonOffset 压住
                            polygonOffset: true, polygonOffsetFactor: -10, polygonOffsetUnits: -10,
                            toneMapped: false, envMapIntensity: 1.25
                        })
                    );
                    gloss.position.z = 0.0011;
                    gloss.renderOrder = 7;
                    grp.add(gloss);

                    const n = new THREE.Vector3(0, -slope * sgn, sgn).normalize();
                    const yA = new THREE.Vector3(0, 1, slope).normalize();
                    const xA = new THREE.Vector3().crossVectors(yA, n).normalize();
                    const m4 = new THREE.Matrix4().makeBasis(xA, yA, n);
                    grp.quaternion.setFromRotationMatrix(m4);
                    grp.position.set(0, yc - model.position.y, zPlane);

                    model.add(grp);
                    // 后牌挂在尾门铰链节点上：开后备箱时车牌跟着门上翻，
                    // 不然门一开牌子就孤零零留在车尾（SUV 上掀尾门尤其明显）。
                    // attach 会保留世界变换，关门姿态与原来一致。
                    // 只有尾门是"整片带牌照座"上掀的车型才跟着门走；
                    // C211/C281/C281_P/C589/S202 的牌照座长在车身上，门开了牌子不能动。
                    if (sgn < 0) {
                        const _pf = (window.CAR_MODEL_FILE || '').split('/').pop();
                        const _follow = ['S203.glb', 'CD569.glb', 'S311.glb', 'S311MCA.glb', 'S311_P.glb'];
                        if (_follow.indexOf(_pf) >= 0) {
                            const lug = model.getObjectByName('LuggageDoor_P');
                            if (lug) {
                                try { model.updateMatrixWorld(true); lug.attach(grp); } catch (e) { }
                            }
                        }
                    }
                    // 记录牌面原始姿态，调试面板的微调都在这个基准上做偏移
                    grp.userData._pBase = {
                        pos: grp.position.clone(),
                        quat: grp.quaternion.clone(),
                        sgn
                    };
                    this._plateFaces.push({ grp, face, back, sgn });
                    this._plateInfo.push({
                        side: sgn > 0 ? 'F' : 'R',
                        fit: !!fit, f: +(mnt ? mnt.f : 0).toFixed(2),
                        y: +yc.toFixed(3), z: +zPlane.toFixed(3),
                        w: +pw.toFixed(3), h: +ph.toFixed(3), slope: +slope.toFixed(2)
                    });
                });

                this.setPlate(window.CAR_PLATE || { on: false });
                this.refreshPlateGloss();
                if (this._plateTune) this.setPlateTune(this._plateTune);
            }

            /**
             * 更新车牌内容。cfg = {on, type, prov, num, night}
             * 前后牌共用同一张贴图；内容没变就直接返回，避免重复重绘（开/关灯切夜间色时有用）。
             */
            setPlate(cfg) {
                this.requestRender();
                // 调用方可能不带 night（比如用户改车牌号），统一补上当前灯光状态
                if (cfg) cfg = Object.assign({}, cfg, { night: cfg.night != null ? cfg.night : !!this._plateNight });
                // 只把用户数据存回全局：night 是渲染态，写回去会被设置面板当成配置存盘
                if (cfg) { const base = Object.assign({}, cfg); delete base.night; window.CAR_PLATE = base; }
                if (!this._plateFaces) return;

                const show = !!(cfg && cfg.on !== false && cfg.type !== 'none' && (cfg.prov || cfg.num));
                this._plateFaces.forEach(f => { f.grp.visible = show; });
                if (!show) return;

                const key = [cfg.type || 'blue', cfg.prov || '', cfg.num || '', cfg.night ? 1 : 0].join('|');
                if (key === this._plateKey && this._plateTex) return;
                this._plateKey = key;

                const c = document.createElement('canvas');
                c.width = 1536; c.height = 489;      // 1.5 倍分辨率，近看不发虚
                window.PlateArt.draw(c, cfg);

                const tex = new THREE.CanvasTexture(c);
                // 带 mipmap + 各向异性：屏上只有 60 来像素，抗闪烁比锐度更重要
                tex.minFilter = THREE.LinearMipmapLinearFilter;
                tex.magFilter = THREE.LinearFilter;
                tex.generateMipmaps = true;
                tex.anisotropy = Math.min(16, this.renderer.capabilities.getMaxAnisotropy() || 8);

                if (this._plateTex) this._plateTex.dispose();   // 换图时释放旧纹理，避免显存堆积
                this._plateTex = tex;
                this._plateFaces.forEach(f => {
                    f.face.material.map = tex;
                    f.face.material.needsUpdate = true;
                });
            }

            /**
             * 车牌微调：{F:{dx,dy,dz,sc,tilt}, R:{...}}
             * dx/dy/dz 米，sc 缩放倍数，tilt 度（绕自身 X 轴倾）
             */
            setPlateTune(cfg) {
                this.requestRender();
                if (!cfg) return this._plateTune;
                const base = { F: { dx: 0, dy: 0, dz: 0, sc: 1, tilt: 0 }, R: { dx: 0, dy: 0, dz: 0, sc: 1, tilt: 0 } };
                const cur = this._plateTune || {};
                const next = { F: Object.assign({}, base.F, cur.F || {}, cfg.F || {}), R: Object.assign({}, base.R, cur.R || {}, cfg.R || {}) };
                this._plateTune = next;
                if (this._plateFaces) {
                    this._plateFaces.forEach(f => {
                        const g = f.grp, b = g.userData._pBase;
                        if (!b) return;
                        const t = next[b.sgn > 0 ? 'F' : 'R'];
                        g.position.set(b.pos.x + (t.dx || 0), b.pos.y + (t.dy || 0), b.pos.z + (t.dz || 0));
                        g.quaternion.copy(b.quat);
                        if (t.tilt) {
                            const q = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(1, 0, 0), THREE.MathUtils.degToRad(t.tilt));
                            g.quaternion.multiply(q);
                        }
                        const sc = t.sc == null ? 1 : t.sc;
                        g.scale.set(sc, sc, sc);
                    });
                }
                return next;
            }

            /** 按当前视角方向算出“刚好装下整车”的相机距离 */
            fitDistance(fill, dirOverride) {
                const box = this._bodyBox;
                if (!box) return this.cameraDistance || 28;
                const target = this.controls ? this.controls.target : new THREE.Vector3();
                let dir = dirOverride ? dirOverride.clone() : this.camera.position.clone().sub(target);
                if (dir.lengthSq() < 1e-6) dir.set(0.68, 0.08, 0.71);
                dir.normalize();
                const right = new THREE.Vector3().crossVectors(new THREE.Vector3(0, 1, 0), dir);
                if (right.lengthSq() < 1e-6) right.set(1, 0, 0);
                right.normalize();
                const up = new THREE.Vector3().crossVectors(dir, right).normalize();
                const vTan = Math.tan(this.camera.fov * Math.PI / 360);
                const aTan = vTan * Math.max(0.2, this.camera.aspect);
                const f = fill || 0.9;
                let need = 0;
                const pts = this._fitPts;
                if (pts && pts.length) {
                    // 用车身上的真实点算，比包围盒角点准得多（角点是空的）
                    for (let i = 0; i < pts.length; i += 3) {
                        const px = pts[i] - target.x, py = pts[i + 1] - target.y, pz = pts[i + 2] - target.z;
                        const dep = px * dir.x + py * dir.y + pz * dir.z;
                        const w = Math.abs(px * right.x + py * right.y + pz * right.z) / aTan;
                        const h = Math.abs(px * up.x + py * up.y + pz * up.z) / vTan;
                        const d = dep + Math.max(w, h) / f;
                        if (d > need) need = d;
                    }
                } else {
                    const p = new THREE.Vector3();
                    for (let i = 0; i < 8; i++) {
                        p.set(i & 1 ? box.max.x : box.min.x,
                              i & 2 ? box.max.y : box.min.y,
                              i & 4 ? box.max.z : box.min.z).sub(target);
                        const dep = p.dot(dir);
                        const w = Math.abs(p.dot(right)) / aTan;
                        const h = Math.abs(p.dot(up)) / vTan;
                        need = Math.max(need, dep + Math.max(w, h) / f);
                    }
                }
                return need;
            }

            /** 转动时按当前角度自动推拉，车模始终撑满画面；返回是否改了相机（按需渲染要续帧） */
            autoFrame() {
                if (!this._bodyBox || this.ghost || this.isTopView || this.isInterior) return false;
                if (this._ptrs && this._ptrs.size > 1) return false;   // iOS 双指捏合时不参与
                // 刚退出俯视的一小段里不自动推拉：先让机位稳稳停在还原点上，
                // 否则补间刚落位就被 fitDistance 拽走，看着又是一次顿挫
                if (performance.now() < (this._autoHoldUntil || 0)) return false;
                // 0.84：车身四周留一圈呼吸位，别让车头顶着上面的卡片、车尾压住底部提示
                const want = this.fitDistance(0.84);
                if (!isFinite(want) || want <= 0) return false;
                const target = this.controls.target;
                const dirV = this.camera.position.clone().sub(target);
                const cur = dirV.length();
                if (cur < 1e-4) return false;
                const next = cur + (want - cur) * 0.10;
                if (Math.abs(next - cur) < 2e-4) return false;
                this.camera.position.copy(target).addScaledVector(dirV.normalize(), next);
                this.camera.lookAt(target);
                this.cameraDistance = next;
                return true;
            }

            requestRender() { /* iOS 一直连续渲染；留空实现兼容安卓搬来的代码 */ }

            applyPaint(hex) {
                const c = new THREE.Color(hex || '#FFFFFF');
                (this.paintMats || []).forEach(m => {
                    m.color.copy(c);
                    m.needsUpdate = true;
                });
            }

            updateBodyStatus() {
                const data = window.app?.apiData;
                if (!data || !this.animations) return;
                
                if (!this._playedAnims) this._playedAnims = new Set();
                
                // 车门动画
                const doorMap = {
                    'DoorOpen_FL': data.leftFrontDoor,
                    'DoorOpen_FR': data.rightFrontDoor,
                    'DoorOpen_BL': data.leftRearDoor,
                    'DoorOpen_BR': data.rightRearDoor
                };
                
                // 车窗动画
                const windowMap = {
                    'WindowOpen_FL': data.diverWindow,
                    'WindowOpen_FR': data.passengerWindow,
                    'WindowOpen_BL': data.leftRearWindow,
                    'WindowOpen_BR': data.rightRearWindow,
                    'WindowOpen_T': data.sunroof
                };
                
                // 后备箱动画
                const trunkMap = {
                    'LuggageDoorOpen': data.trunk
                };
                
                // 播放所有开启的动画（只播放一次，关闭时倒放）
                const allMaps = [doorMap, windowMap, trunkMap];
                allMaps.forEach(map => {
                    Object.entries(map).forEach(([animName, status]) => {
                        if (status === 1 && !this._playedAnims.has(animName)) {
                            this.playAnimation(animName, false);
                            this._playedAnims.add(animName);
                        } else if (status !== 1 && this._playedAnims.has(animName)) {
                            this.playAnimation(animName, true);
                            this._playedAnims.delete(animName);
                        }
                    });
                });
            }
            
            playAnimation(name, reverse = false) {
                if (!this.mixer || !this.animations[name]) return;
                const clip = this.animations[name];
                const action = this.mixer.clipAction(clip);
                action.reset();
                action.setLoop(THREE.LoopOnce);
                action.clampWhenFinished = true;
                if (reverse) {
                    action.timeScale = -1;
                    action.time = clip.duration;
                } else {
                    action.timeScale = 1;
                }
                action.play();
            }
            

            
            onResize() {
                const container = this.canvas.parentElement;
                const width = container.offsetWidth;
                const height = container.offsetHeight;
                this.camera.aspect = width / height;
                this.camera.updateProjectionMatrix();
                this.renderer.setSize(width, height);
            }
            
            animate() {
                requestAnimationFrame(() => this.animate());
                if (this.mixer) {
                    this.mixer.update(0.016);
                    if (this.mixer._actions?.some(a => a.isRunning())) {
                        this._wheelLabelsDirty = true;
                    }
                }
                // 补间进行中或俯视状态下，相机由补间独占，不能让 OrbitControls 抢回去
                const tweening = this.stepCamera(performance.now());
                if (!tweening && this.controls.enabled) this.controls.update();
                // 转动时自动推拉：车模始终撑满画面（近大远小）
                if (!tweening) this.autoFrame();
                // 车内视角：镜头极轻微地呼吸，画面不再是死图
                if (this.isInterior && !tweening && this._cabinBase) {
                    const t = performance.now() / 1000;
                    this.camera.position.set(
                        this._cabinBase.x + Math.sin(t * 0.70) * 0.005,
                        this._cabinBase.y + Math.sin(t * 0.53 + 1.1) * 0.006,
                        this._cabinBase.z + Math.cos(t * 0.61) * 0.004
                    );
                    this.camera.lookAt(
                        this._cabinLook.x + Math.sin(t * 0.41) * 0.012,
                        this._cabinLook.y + Math.sin(t * 0.33 + 0.7) * 0.006,
                        this._cabinLook.z
                    );
                }
                this.renderer.render(this.scene, this.camera);
            }
        }
        
        // 初始化3D查看器
        function init3DViewer() {
            const canvas = document.getElementById('vehicle-3d');
            if (!canvas) return;
            
            // 确保容器有尺寸
            const container = canvas.parentElement;
            if (container.offsetWidth === 0 || container.offsetHeight === 0) {
                setTimeout(init3DViewer, 100);
                return;
            }
            
            // 设置 canvas 实际尺寸
            canvas.width = container.offsetWidth;
            canvas.height = container.offsetHeight;
            
            window.vehicle3D = new Vehicle3DViewer(canvas);
            window.carViewer = window.vehicle3D;
            
            // 监听窗口大小变化
            window.addEventListener('resize', () => {
                if (window.vehicle3D) window.vehicle3D.onResize();
            });
        }
        
        // 延迟初始化，确保容器已渲染
        setTimeout(init3DViewer, 500);
