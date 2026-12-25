import Foundation
import UIKit
import AVFoundation

/// 触感 + 提示音：网页 `Native.haptic(kind)` / `Native.sound(kind)` 走这里。
/// 开关（icar.haptic / icar.sound）在网页层判断，原生只负责发声 / 震。
enum Feedback {

    // MARK: - 触感（Taptic Engine）

    static func haptic(_ kind: String) {
        // 2026-12-23：整体震感比原来提升两个等级（light → medium → heavy）
        switch kind {
        case "success":
            let g = UINotificationFeedbackGenerator()
            g.prepare()
            g.notificationOccurred(.success)
            heavyImpact()
        case "error":
            let g = UINotificationFeedbackGenerator()
            g.prepare()
            g.notificationOccurred(.error)
            heavyImpact()
        case "warning":
            let g = UINotificationFeedbackGenerator()
            g.prepare()
            g.notificationOccurred(.warning)
            heavyImpact()
        default:
            // light / medium / heavy 统一用最重的重型冲击（满强度）
            heavyImpact()
        }
    }

    private static func heavyImpact() {
        let g = UIImpactFeedbackGenerator(style: .heavy)
        g.prepare()
        g.impactOccurred(intensity: 1.0)
    }

    // MARK: - 提示音（运行时合成短 WAV，不依赖音频资源）

    private static var player: AVAudioPlayer?

    static func sound(_ kind: String) {
        // 频率 / 时长（秒）：ok = 上行两音，err = 下行两音，tap = 一声轻响
        let notes: [(Double, Double)]
        switch kind {
        case "err":
            notes = [(392, 0.10), (294, 0.16)]
        case "tap":
            notes = [(1175, 0.035)]
        default:
            notes = [(784, 0.07), (1175, 0.11)]
        }
        guard let data = makeWAV(notes: notes) else { return }

        // .ambient：跟随静音键（静音时不响）、不打断用户正在播放的音乐
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        guard let p = try? AVAudioPlayer(data: data) else { return }
        p.volume = kind == "tap" ? 0.45 : 0.75
        p.prepareToPlay()
        player?.stop()
        player = p
        p.play()
    }

    /// 合成 44.1kHz / 16-bit / 单声道 WAV：每段正弦音带 6ms 淡入淡出，段间 30ms 静音
    private static func makeWAV(notes: [(Double, Double)]) -> Data? {
        let sr = 44100.0
        var samples: [Int16] = []
        let gap = [Int16](repeating: 0, count: Int(sr * 0.03))
        for (i, n) in notes.enumerated() {
            if i > 0 { samples.append(contentsOf: gap) }
            let total = max(1, Int(sr * n.1))
            let fade = max(1, Int(sr * 0.006))
            for j in 0..<total {
                let t = Double(j) / sr
                var env = 1.0
                if j < fade { env = Double(j) / Double(fade) }
                else if j > total - fade { env = Double(total - j) / Double(fade) }
                let v = sin(2.0 * Double.pi * n.0 * t) * env * 0.6
                samples.append(Int16(max(-1.0, min(1.0, v)) * 32767.0))
            }
        }

        let dataSize = samples.count * 2
        var d = Data(capacity: 44 + dataSize)
        func le32(_ v: UInt32) {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { d.append(contentsOf: $0) }
        }
        func le16(_ v: UInt16) {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { d.append(contentsOf: $0) }
        }
        d.append(contentsOf: Array("RIFF".utf8))
        le32(UInt32(36 + dataSize))
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8))
        le32(16)                        // fmt chunk 大小
        le16(1)                         // PCM
        le16(1)                         // 单声道
        le32(UInt32(sr))                // 采样率
        le32(UInt32(sr) * 2)            // 字节率 = 采样率 × 单声道 × 2 字节
        le16(2)                         // 块对齐
        le16(16)                        // 位深
        d.append(contentsOf: Array("data".utf8))
        le32(UInt32(dataSize))
        var pcm = Data(capacity: dataSize)
        for s in samples {
            var x = s.littleEndian
            withUnsafeBytes(of: &x) { pcm.append(contentsOf: $0) }
        }
        d.append(pcm)
        return d
    }
}
