import SwiftUI

struct LiveTranscriptView: View {
    let text: String
    let reduceMotion: Bool
    @State private var displayed = ""
    @State private var pending = ""
    @State private var revision: Task<Void, Never>?

    var body: some View {
        let words = displayed.split(whereSeparator: \.isWhitespace)
        Group {
            if displayed.isEmpty {
                Text("Listening…")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        TranscriptFlow {
                            ForEach(Array(words.indices.suffix(120)), id: \.self) { index in
                                LiveWord(text: words[index], reduceMotion: reduceMotion)
                            }
                        }
                        Color.clear.frame(height: 1).id("latest")
                    }
                    .scrollIndicators(.never)
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: displayed) {
                        scroll.scrollTo("latest", anchor: .bottom)
                    }
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .onAppear { displayed = text }
        .onChange(of: text) { updatePreview(with: text) }
        .onDisappear {
            revision?.cancel()
            revision = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(displayed.isEmpty ? "Listening" : displayed)
    }

    private func updatePreview(with text: String) {
        pending = text
        if text.hasPrefix(displayed) {
            revision?.cancel()
            revision = nil
            displayed = text
            return
        }
        // Keep appends responsive and coalesce successive corrections to earlier words.
        guard revision == nil else { return }
        revision = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(220)) }
            catch { return }
            displayed = pending
            revision = nil
        }
    }
}

private struct LiveWord: View {
    let text: Substring
    let reduceMotion: Bool
    @State private var appeared = false

    var body: some View {
        Text(text)
            .lineLimit(1)
            .modifier(SoftReveal(amount: appeared || reduceMotion ? 0 : 1))
            .task {
                guard !appeared else { return }
                await Task.yield()
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { appeared = true }
            }
    }
}

private struct TranscriptFlow: Layout {
    private let horizontalSpacing = 4.0
    private let verticalSpacing = 4.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let frames = frames(for: subviews, width: width)
        return CGSize(width: width, height: frames.last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(for: subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(for subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        return subviews.map { subview in
            let ideal = subview.sizeThatFits(.unspecified)
            let size = CGSize(width: min(width, ideal.width), height: ideal.height)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
            return frame
        }
    }
}

extension AnyTransition {
    static var softReveal: Self {
        .modifier(active: SoftReveal(amount: 1), identity: SoftReveal(amount: 0))
    }
}

private struct SoftReveal: ViewModifier, Animatable {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(1 - amount)
            .blur(radius: 5 * amount)
            .offset(y: 5 * amount)
    }
}
