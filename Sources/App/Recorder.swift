import SwiftUI
import AVFoundation

@MainActor
final class VoiceRecorder: ObservableObject {
    @Published var recording = false
    @Published var level: CGFloat = 0      // 0...1 normalizado
    @Published var seconds: Int = 0

    private var rec: AVAudioRecorder?
    private var timer: Timer?
    private var t0 = Date()

    /// Se llama con el wav en base64 al enviar, o con nil si era demasiado corto.
    var onFinish: ((String?) -> Void)?

    func requestPermission(_ done: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { ok in
            DispatchQueue.main.async { done(ok) }
        }
    }

    func start() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
        } catch { return false }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false
        ]
        guard let r = try? AVAudioRecorder(url: url, settings: settings) else { return false }
        r.isMeteringEnabled = true
        guard r.record() else { return false }
        rec = r
        t0 = Date()
        recording = true
        seconds = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let r = self.rec, self.recording else { return }
                r.updateMeters()
                let db = r.averagePower(forChannel: 0)
                self.level = CGFloat(max(0, (db + 50) / 50))
                self.seconds = Int(Date().timeIntervalSince(self.t0))
                if self.seconds >= 170 { self.stop(send: true) }
            }
        }
        return true
    }

    func stop(send: Bool) {
        timer?.invalidate()
        timer = nil
        recording = false
        guard let r = rec else { return }
        rec = nil
        let dur = Date().timeIntervalSince(t0)
        r.stop()
        try? AVAudioSession.sharedInstance().setActive(false)
        defer { try? FileManager.default.removeItem(at: r.url) }
        guard send else { return }
        guard dur >= 0.7, let data = try? Data(contentsOf: r.url) else {
            onFinish?(nil)
            return
        }
        onFinish?(data.base64EncodedString())
    }
}

// MARK: - Barra de grabación

struct RecordingBar: View {
    @ObservedObject var recorder: VoiceRecorder
    let dark: Bool
    let onCancel: () -> Void
    let onSend: () -> Void

    @State private var bars: [CGFloat] = Array(repeating: 6, count: 30)

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.bg1(dark))
                    .frame(width: 44, height: 44)
                    .background(Color(hex: "d9453a"))
                    .cornerRadius(22)
            }
            HStack(spacing: 2) {
                ForEach(0..<30, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Theme.fg(dark).opacity(0.8))
                        .frame(width: 3, height: bars[i])
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                .font(AppFont.body(15, weight: .semibold))
                .foregroundColor(Theme.fg(dark))
                .monospacedDigit()
            Button(action: onSend) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.bg1(dark))
                    .frame(width: 44, height: 44)
                    .background(Color(hex: "4cb87a"))
                    .cornerRadius(22)
            }
        }
        .padding(.horizontal, 8)
        .background(
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Theme.glass(dark).opacity(0.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        )
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(Theme.line(dark), lineWidth: 1))
        .onChange(of: recorder.level) { lv in
            withAnimation(.easeOut(duration: 0.08)) {
                bars = (0..<30).map { _ in 6 + pow(lv, 0.9) * CGFloat.random(in: 0.3...1) * 44 }
            }
        }
    }

    var seconds: Int { recorder.seconds }
}
