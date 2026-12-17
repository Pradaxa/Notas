import SwiftUI
import PhotosUI
import UIKit

// MARK: - Campo de texto que crece (UITextView)

struct DockTextView: UIViewRepresentable {
    @Binding var text: String
    var textColor: UIColor
    var onHeight: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.backgroundColor = .clear
        tv.font = .systemFont(ofSize: 16)
        tv.textColor = textColor
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.isScrollEnabled = false
        tv.returnKeyType = .default
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        if tv.text != text {
            let sel = tv.selectedRange
            tv.text = text
            tv.selectedRange = sel
        }
        tv.textColor = textColor
        context.coordinator.recalc(tv)
    }

    class Coordinator: NSObject, UITextViewDelegate {
        var parent: DockTextView
        let bulletRe = try? NSRegularExpression(pattern: "^(\\s*)([-•*]) (.*)$")
        init(_ parent: DockTextView) { self.parent = parent }

        func recalc(_ tv: UITextView) {
            let w = max(tv.bounds.width, 50)
            let fitting = tv.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height
            let h = max(24, min(fitting, 150))
            tv.isScrollEnabled = fitting > 150
            DispatchQueue.main.async { self.parent.onHeight(h) }
        }

        func textViewDidChange(_ tv: UITextView) {
            parent.text = tv.text
            recalc(tv)
        }

        func textView(_ tv: UITextView, shouldChangeTextIn range: NSRange, replacementText t: String) -> Bool {
            guard t == "\n", let re = bulletRe else { return true }
            let ns = tv.text as NSString
            let lineRange = ns.lineRange(for: NSRange(location: min(range.location, ns.length), length: 0))
            let line = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)
            let m = re.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
            guard let m else { return true }
            let content = m.range(at: 3).location != NSNotFound ? (line as NSString).substring(with: m.range(at: 3)) : ""
            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                // línea de guion vacía: quitarla y no saltar
                let erase = NSRange(location: lineRange.location, length: range.location - lineRange.location)
                let newText = ns.replacingCharacters(in: erase, with: "")
                tv.text = newText
                tv.selectedRange = NSRange(location: lineRange.location, length: 0)
            } else {
                let indent = (line as NSString).substring(with: m.range(at: 1))
                let bullet = (line as NSString).substring(with: m.range(at: 2))
                let insert = "\n" + indent + bullet + " "
                let newText = ns.replacingCharacters(in: range, with: insert)
                tv.text = newText
                tv.selectedRange = NSRange(location: range.location + (insert as NSString).length, length: 0)
            }
            parent.text = tv.text
            recalc(tv)
            return false
        }
    }
}

// MARK: - Dock

struct DockView: View {
    let dark: Bool
    var onSearch: (String) -> Void = { _ in }

    @EnvironmentObject var store: Store
    @EnvironmentObject var ai: AIController

    @State private var text = ""
    @State private var mode = 0  // 0 Anotar, 1 Buscar
    @State private var textHeight: CGFloat = 24
    @State private var photoItem: PhotosPickerItem? = nil
    @StateObject private var recorder = VoiceRecorder()

    var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || ai.attach != nil }

    var body: some View {
        Group {
            if recorder.recording {
                RecordingBar(recorder: recorder, dark: dark,
                             onCancel: { recorder.stop(send: false) },
                             onSend: { recorder.stop(send: true) })
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            } else {
                VStack(spacing: 8) {
                    Picker("", selection: $mode) {
                        Label("Anotar", systemImage: "square.and.pencil").tag(0)
                        Label("Buscar", systemImage: "magnifyingglass").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 14)
                    normalBar
                }
                .animation(Anim.easeShort, value: mode)
            }
        }
        .onAppear {
            recorder.onFinish = { b64 in
                if let b64 {
                    ai.submit(text: "", audio: ("audio/wav", b64))
                } else {
                    store.showToast("Muy corto, inténtalo otra vez")
                }
            }
        }
    }

    var normalBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .bottom, spacing: 2) {
                if mode == 0 { photoButton }
                ZStack(alignment: .leading) {
                    if text.isEmpty {
                        Text(mode == 0 ? "Escribe o dicta…" : "Busca con IA…")
                            .font(AppFont.body(16))
                            .foregroundColor(Theme.mut(dark))
                            .padding(.leading, 8)
                            .allowsHitTesting(false)
                    }
                    DockTextView(text: $text, textColor: UIColor(Theme.fg(dark))) { h in
                        if abs(h - textHeight) > 0.5 {
                            withAnimation(.easeOut(duration: 0.15)) { textHeight = h }
                        }
                    }
                    .frame(height: textHeight)
                    .padding(.horizontal, 8)
                }
                .padding(.vertical, 14)

                if !text.isEmpty {
                    Button(action: { withAnimation(.easeOut(duration: 0.15)) { text = "" } }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(Theme.mut(dark))
                            .frame(width: 30, height: 30)
                    }
                    .padding(.bottom, 11)
                }
                if canSend {
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(dark ? Color(hex: "1c1a17") : .white)
                            .frame(width: 40, height: 40)
                            .background(Theme.fg(dark))
                            .cornerRadius(20)
                    }
                    .padding(.bottom, 6)
                    .padding(.trailing, 4)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(minHeight: 52)
            .background(
Theme.glass(dark)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            )
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Theme.line(dark), lineWidth: 1))

            if mode == 0 { Button(action: startRecording) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 20))
                    .foregroundColor(Theme.bg1(dark))
                    .frame(width: 52, height: 52)
                    .background(Theme.fg(dark))
                    .cornerRadius(26)
            } }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    var photoButton: some View {
        Group {
            if let img = ai.attach {
                Button(action: { ai.clearAttach() }) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipped()
                        .cornerRadius(20)
                        .overlay(
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(3)
                                .background(Color.black.opacity(0.6))
                                .cornerRadius(8)
                                .padding(2),
                            alignment: .topTrailing
                        )
                }
                .padding(.bottom, 6)
                .padding(.leading, 6)
            } else {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Text("+")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(Theme.mut(dark))
                        .frame(width: 40, height: 40)
                }
                .padding(.bottom, 6)
                .padding(.leading, 6)
                .onChange(of: photoItem) { item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) {
                            ai.setAttach(img)
                        }
                        photoItem = nil
                    }
                }
            }
        }
    }

    func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        withAnimation(.easeOut(duration: 0.15)) { text = "" }
        if mode == 1 {
            if !t.isEmpty { onSearch(t) }
        } else {
            ai.submit(text: t)
        }
    }

    func startRecording() {
        if Keychain.geminiKey().isEmpty {
            store.showToast("Falta la clave de Gemini, ponla en Ajustes")
            return
        }
        recorder.requestPermission { ok in
            if ok {
                if !recorder.start() { store.showToast("No pude grabar") }
            } else {
                store.showToast("No tengo permiso del micrófono")
            }
        }
    }
}

// MARK: - Pastilla "Pensando"

struct ThinkingPill: View {
    @EnvironmentObject var ai: AIController
    @Environment(\.colorScheme) var scheme
    @EnvironmentObject var settings: AppSettings

    var dark: Bool { settings.effectiveDark(system: scheme) }

    var body: some View {
        HStack(spacing: 8) {
            if !ai.pillAsk {
                DotsView()
            }
            Text(ai.pillText)
                .font(AppFont.body(14, weight: .semibold))
                .foregroundColor(Theme.fg(dark))
                .multilineTextAlignment(ai.pillAsk ? .leading : .center)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(
Theme.glass(dark)
            .clipShape(RoundedRectangle(cornerRadius: ai.pillAsk ? 22 : 99, style: .continuous))
        )
        .overlay(RoundedRectangle(cornerRadius: ai.pillAsk ? 22 : 99).stroke(Theme.line(dark), lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
}

struct DotsView: View {
    @State private var phase = false
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(Color.secondary)
                    .frame(width: 5, height: 5)
                    .opacity(phase ? 1 : 0.25)
                    .animation(.easeInOut(duration: 0.5).repeatForever().delay(Double(i) * 0.17), value: phase)
            }
        }
        .onAppear { phase = true }
    }
}

// MARK: - Toast

struct ToastView: View {
    let msg: ToastMsg
    let dark: Bool
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 14) {
            Text(msg.text)
                .font(AppFont.body(14, weight: .semibold))
                .foregroundColor(Theme.bg1(dark))
                .lineLimit(1)
            if msg.canUndo {
                Button("Deshacer") { store.runUndo() }
                    .font(AppFont.body(14, weight: .bold))
                    .foregroundColor(Theme.bg1(dark))
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Color.gray.opacity(0.3))
                    .cornerRadius(99)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, msg.canUndo ? 12 : 18)
        .padding(.vertical, 11)
        .background(Theme.fg(dark))
        .cornerRadius(99)
        .shadow(color: Color.black.opacity(0.25), radius: 15, y: 10)
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 84)
        .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
    }
}
