import SwiftUI
import UIKit

// Rows keep their identity, and their original layout, until the drop animation
// has settled. Only the finger moves the lifted row; its peers animate into the gap.
struct ReorderableItems: View {
    let card: Card
    let items: [Item]
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var heights: [String: CGFloat] = [:]
    @State private var drag: ItemDrag?
    @State private var settling = false
    @State private var fingerOffset: CGFloat = 0
    #if targetEnvironment(simulator)
    @State private var heldCapture: Task<Void, Never>?
    #endif

    private var ids: [String] { items.map(\.id) }
    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.91) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                let lifted = drag?.id == item.id
                let raised = lifted && !settling
                ItemRow(cardId: card.id, item: item, accent: Palette.accent(card.color),
                        reorder: ItemReorderHandle(item: item, isLifted: raised,
                            track: { state, delta in track(item, state: state, delta: delta) },
                            adjust: { move(item, by: $0) }))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[item.id] = $0 }
                    .background(Color(uiColor: .secondarySystemBackground).opacity(raised ? 0.99 : 0), in: RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(raised ? 0.13 : 0), radius: 7, y: 3)
                    .offset(y: lifted ? 0 : (drag?.offset(for: item.id) ?? 0))
                    .animation(drag != nil && !settling ? spring : nil, value: drag?.target)
                    .offset(y: lifted ? fingerOffset : 0)
                    .accessibilityIdentifier("list-item-\(item.text)")
                    .zIndex(lifted ? 1 : 0)
            }
        }
        .zIndex(drag == nil ? 0 : 1)
        .onChange(of: ids) { _, updated in
            heights = heights.filter { updated.contains($0.key) }
            if let drag, updated != drag.ids { finish(commit: false) }
        }
        .onDisappear {
            drag = nil
            settling = false
            #if targetEnvironment(simulator)
            heldCapture?.cancel()
            #endif
        }
    }

    private func track(_ item: Item, state: UIGestureRecognizer.State, delta: CGFloat) {
        switch state {
        case .began:
            guard !settling, drag == nil, let fresh = ItemDrag(id: item.id, ids: ids, heights: heights) else { return }
            drag = fresh
            updatePosition(delta)
        case .changed:
            guard drag?.id == item.id, !settling else { return }
            updatePosition(delta)
        case .ended:
            guard drag?.id == item.id, !settling else { return }
            updatePosition(delta)
            finish(commit: true)
        case .cancelled, .failed:
            if drag?.id == item.id { finish(commit: false) }
        default: break
        }
    }

    private func updatePosition(_ delta: CGFloat) {
        // Only the inner, peer offset responds to the animated slot change.
        guard let current = drag else { return }
        fingerOffset = delta
        let next = current.slot(at: delta)
        if next != current.target { drag?.target = next }
        #if targetEnvironment(simulator)
        captureWhileHeld()
        #endif
    }

    private func finish(commit: Bool) {
        guard let current = drag, !settling else { return }
        #if targetEnvironment(simulator)
        heldCapture?.cancel()
        #endif
        let finalSlot = commit ? current.target : current.source
        var ordered = current.ids
        let moving = ordered.remove(at: current.source)
        ordered.insert(moving, at: finalSlot)
        let done = items.first?.done ?? false
        settling = true
        withAnimation(spring, completionCriteria: .logicallyComplete) {
            drag?.target = finalSlot
            fingerOffset = current.offset(for: current.id, target: finalSlot)
        } completion: {
            guard settling, drag?.id == current.id else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                if commit { store.reorderItems(cardId: card.id, ids: ordered, done: done) }
                drag = nil
                settling = false
            }
        }
    }

    private func move(_ item: Item, by distance: Int) {
        guard drag == nil, let from = ids.firstIndex(of: item.id), ids.indices.contains(from + distance) else { return }
        var ordered = ids
        let moving = ordered.remove(at: from)
        ordered.insert(moving, at: from + distance)
        withAnimation(spring) { store.reorderItems(cardId: card.id, ids: ordered, done: item.done) }
    }

    #if targetEnvironment(simulator)
    private func captureWhileHeld() {
        let env = ProcessInfo.processInfo.environment
        guard env["NOTAS_UI_TEST_REORDER"] == "1", env["NOTAS_UI_TEST_STORE"] != nil,
              let drag, drag.source != drag.target else { return }
        heldCapture?.cancel()
        heldCapture = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, !settling,
                  let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
                  store.card(card.id)?.items.filter({ !$0.done }).map(\.id) == drag.ids else { return }
            let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let url = URL.documentsDirectory.appendingPathComponent("reorder-held.png")
            if !FileManager.default.fileExists(atPath: url.path) { try? picture.pngData()?.write(to: url, options: .atomic) }
        }
    }
    #endif
}

private struct ItemDrag {
    let id: String
    let ids: [String]
    let source: Int
    let bounds: [String: ClosedRange<CGFloat>]
    var target: Int

    init?(id: String, ids: [String], heights: [String: CGFloat]) {
        guard let index = ids.firstIndex(of: id), ids.allSatisfy({ (heights[$0] ?? 0) > 0 }) else { return nil }
        self.id = id
        self.ids = ids
        source = index
        target = index
        var y: CGFloat = 0
        var spans: [String: ClosedRange<CGFloat>] = [:]
        for row in ids {
            let bottom = y + (heights[row] ?? 0)
            spans[row] = y ... bottom
            y = bottom
        }
        bounds = spans
    }

    func slot(at delta: CGFloat) -> Int {
        guard let original = bounds[id] else { return source }
        let center = (original.lowerBound + original.upperBound) / 2 + delta
        return ids.reduce(0) { slot, peer in
            guard id != peer, let span = bounds[peer] else { return slot }
            return slot + (center >= (span.lowerBound + span.upperBound) / 2 ? 1 : 0)
        }
    }

    func offset(for row: String, target destination: Int? = nil) -> CGFloat {
        let destination = destination ?? target
        guard let own = bounds[id], let slot = bounds[ids[destination]] else { return 0 }
        if id == row {
            return destination > source ? slot.upperBound - own.upperBound : slot.lowerBound - own.lowerBound
        }
        guard let peer = bounds[row] else { return 0 }
        let height = own.upperBound - own.lowerBound
        if destination > source && peer.lowerBound >= own.upperBound && peer.upperBound <= slot.upperBound { return -height }
        if destination < source && peer.upperBound <= own.lowerBound && peer.lowerBound >= slot.lowerBound { return height }
        return 0
    }
}

struct ItemReorderHandle: View {
    let item: Item
    let isLifted: Bool
    let track: (UIGestureRecognizer.State, CGFloat) -> Void
    let adjust: (Int) -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 2.5) {
            ForEach(0..<3) { _ in Capsule().frame(width: 12, height: 1.5) }
        }
        .foregroundStyle(Color(uiColor: .label).opacity(isLifted ? 0.55 : contrast == .increased ? 0.48 : 0.27))
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .overlay { ListHandlePan(track: track).accessibilityHidden(true) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reordenar \(item.text)")
        .accessibilityIdentifier("list-reorder-\(item.text)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjust(-1)
            case .decrement: adjust(1)
            @unknown default: break
            }
        }
    }
}

// A pan that starts *on the handle* wins over the containing scroll view.
// Touches starting on the row itself keep the normal text, check and scroll behavior.
private struct ListHandlePan: UIViewRepresentable {
    let track: (UIGestureRecognizer.State, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.track = track }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) { coordinator.stop() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var track: ((UIGestureRecognizer.State, CGFloat) -> Void)?
        private weak var scroll: UIScrollView?
        private weak var window: UIWindow?
        private var displayLink: CADisplayLink?
        private var initialFinger: CGFloat = 0
        private var finger: CGFloat = 0
        private var initialScroll: CGFloat = 0

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            enclosingScroll(gestureRecognizer.view)?.panGestureRecognizer === other
        }

        @objc func handle(_ pan: UIPanGestureRecognizer) {
            guard let window = pan.view?.window else { stop(); return }
            finger = pan.location(in: window).y
            switch pan.state {
            case .began:
                self.window = window
                scroll = enclosingScroll(pan.view)
                initialFinger = finger - pan.translation(in: window).y
                initialScroll = scroll?.contentOffset.y ?? 0
                track?(.began, delta)
                if scroll != nil {
                    let timer = CADisplayLink(target: self, selector: #selector(scrollNearEdge(_:)))
                    timer.add(to: .main, forMode: .common)
                    displayLink = timer
                }
            case .changed:
                track?(.changed, delta)
            case .ended, .cancelled, .failed:
                track?(pan.state, delta)
                stop()
            default: break
            }
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
            scroll = nil
            window = nil
        }

        private var delta: CGFloat { finger - initialFinger + (scroll.map { $0.contentOffset.y - initialScroll } ?? 0) }

        @objc private func scrollNearEdge(_ time: CADisplayLink) {
            guard let scroll, let window else { stop(); return }
            let viewport = scroll.convert(scroll.bounds, to: window).intersection(window.bounds)
            guard !viewport.isNull, viewport.height > 110 else { return }
            let zone: CGFloat = 54
            let above = viewport.minY + zone - finger
            let below = finger - (viewport.maxY - zone)
            let intensity = min(1, max(above, below) / zone)
            guard intensity > 0 else { return }
            let direction: CGFloat = above > below ? -1 : 1
            let increment = direction * intensity * intensity * 480 * CGFloat(min(time.targetTimestamp - time.timestamp, 0.04))
            let inset = scroll.adjustedContentInset
            let low = -inset.top
            let high = max(low, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
            let proposed = min(high, max(low, scroll.contentOffset.y + increment))
            guard abs(proposed - scroll.contentOffset.y) > 0.05 else { return }
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: proposed), animated: false)
            track?(.changed, delta)
        }

        private func enclosingScroll(_ view: UIView?) -> UIScrollView? {
            var ancestor = view?.superview
            while let current = ancestor {
                if let scroll = current as? UIScrollView { return scroll }
                ancestor = current.superview
            }
            return nil
        }
    }
}
