// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint: Elements mode on a page moves by element, as VoiceOver does (15 Dec 2026). A paragraph with links in it is
// several stops (the text, each link, the text after), and a block of nothing but links, such as Alberta's "On this
// page" list, is one stop a link. It was one stop a paragraph, so the whole list was read at once.
//
// The stops are the ones VO-Right and VO-Left already use (`WebBuffer.items(inLine:)`), gathered over the whole
// paragraph rather than one buffer line, so a paragraph wrapped over several lines is still one stop when it has no link.
import Foundation
import ApplicationServices

enum ElementsStep {
    /// The setting, flipped and said; from the command bar, the command, and (as a switch) Settings.
    static func toggleStopInParagraph() {
        config.virtualBuffers.elementsStopInParagraph.toggle(); config.save()
        Speech.speakMessage(config.virtualBuffers.elementsStopInParagraph ? String(localized: "Elements stop on links and text in a paragraph", comment: "Spoken message") : String(localized: "Elements read a paragraph whole", comment: "Spoken message"))
    }
}

extension WebBuffer {
    /// The stops of the paragraph that line `j` is in, in reading order: each link, and each run of text between links.
    /// Empty when the paragraph is one stop (a paragraph with no link, or with one stop only).
    /// `inlineLinks` off: a paragraph that mixes text and links is one stop; a block of nothing but links is still one stop a link.
    public func elementStops(inParagraphOfLine j: Int, inlineLinks: Bool) -> [(start: Int, end: Int, isLink: Bool)] {
        guard j >= 0, j < lines.count else { return [] }
        var first = j, last = j
        while first > 0, !lines[first - 1].hasBreak, lines[first - 1].end == lines[first].start { first -= 1 }
        while last + 1 < lines.count, !lines[last].hasBreak, lines[last].end == lines[last + 1].start { last += 1 }
        var stops: [(start: Int, end: Int, isLink: Bool)] = []
        for k in first...last {
            for item in items(inLine: k).items {
                // Text wrapped over two lines is one run, not two.
                if let previous = stops.last, !previous.isLink, !item.isLink, previous.end == item.start { stops[stops.count - 1].end = item.end }
                else { stops.append(item) }
            }
        }
        guard stops.count > 1 else { return [] }
        return inlineLinks || stops.allSatisfy(\.isLink) ? stops : []
    }
}

extension BrowseModeDocument {
    /// Left, Right, Up or Down in Elements mode, inside a paragraph that has several stops: on to the next (or
    /// previous) one. False when the position is at the paragraph's last (first) stop, or the paragraph has one stop:
    /// the move then goes to the next paragraph, as before.
    func stepWithinParagraph(_ direction: Int) -> Bool {
        guard let line = buffer.lineIndex(at: position) else { return false }
        let stops = buffer.elementStops(inParagraphOfLine: line, inlineLinks: config.virtualBuffers.elementsStopInParagraph)
        guard stops.count > 1 else { return false }
        // As VO-Right does: backward from inside a stop goes to the one before; from a separator after it, to that stop.
        let holding = stops.lastIndex(where: { $0.start <= position })
        let target: Int?
        if direction > 0 { target = stops.firstIndex(where: { $0.start > position }) }
        else if let h = holding { target = position < stops[h].end ? (h > 0 ? h - 1 : nil) : h }
        else { target = nil }
        guard let n = target else { return false }
        clearSelection()
        landOnItem(stops[n])
        return true
    }

    /// A paragraph just entered by an Elements move, starting at `start`: with several stops, the first is read (the
    /// last, going back) and not the whole paragraph. False when it has one stop and is read whole.
    func landOnParagraphStop(startingAt start: Int, direction: Int) -> Bool {
        guard let line = buffer.lineIndex(at: start) else { return false }
        let stops = buffer.elementStops(inParagraphOfLine: line, inlineLinks: config.virtualBuffers.elementsStopInParagraph)
        guard let stop = direction > 0 ? stops.first : stops.last else { return false }
        landOnItem(stop, newLine: true)
        return true
    }
}
