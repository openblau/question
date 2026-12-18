import AppKit
import SwiftUI
import Testing
@testable import Question

@MainActor
struct TranscriptTests {
    @Test func streamingRespectsTheReadingPosition() async throws {
        _ = NSApplication.shared
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: PanelController.width, height: 320),
            styleMask: .borderless, backing: .buffered, defer: false)

        let paragraphs = (1...24).map { "Paragraph **\($0)**" }.joined(separator: "\n\n")
        var turns = [ChatSession.Turn(question: "First question", pictures: [], answer: paragraphs, status: nil)]
        var draftHeight: CGFloat = 0
        func transcript() -> some View {
            VStack(spacing: 0) {
                Color.clear.frame(height: draftHeight)
                Transcript(turns: turns, backend: .subscription, onNewChat: {}, onHide: {}, onEndSession: {})
            }
        }
        let host = NSHostingView(rootView: transcript())
        host.sizingOptions = []
        window.contentView = host

        func render() async throws {
            host.rootView = transcript()
            // Give Textual and SwiftUI's scroll position a chance to finish layout offscreen.
            for _ in 0..<5 {
                window.layoutIfNeeded()
                host.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(16))
            }
        }
        try await render()
        let scroll = try #require(verticalScrollView(in: host))
        let document = try #require(scroll.documentView)
        let clip = scroll.contentView
        var distanceToBottom: CGFloat { document.frame.height - clip.bounds.maxY }
        try #require(clip.bounds.minY > 120)
        #expect(abs(distanceToBottom) <= 1)

        // Scroll up, then let the current answer grow and the draft take more space.
        let wheel = try #require(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 120, wheel2: 0, wheel3: 0))
        scroll.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
        try await render()
        try #require(distanceToBottom > 0)
        let readingPosition = clip.bounds.minY
        let previousHeight = document.frame.height
        turns[0].answer += "\n\nMore text arrived."
        try await render()
        #expect(document.frame.height > previousHeight)
        #expect(clip.bounds.minY == readingPosition)
        draftHeight = 80
        try await render()
        #expect(clip.bounds.minY == readingPosition)

        // Sending a follow-up returns to live output, including subsequent size changes.
        turns.append(.init(question: "Next question", pictures: []))
        try await render()
        #expect(abs(distanceToBottom) <= 1)
        turns[1].status = nil
        turns[1].answer = paragraphs
        try await render()
        #expect(abs(distanceToBottom) <= 1)
        draftHeight = 120
        try await render()
        #expect(abs(distanceToBottom) <= 1)
    }

    private func verticalScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, scroll.hasVerticalScroller { return scroll }
        for child in view.subviews {
            if let scroll = verticalScrollView(in: child) { return scroll }
        }
        return nil
    }
}
