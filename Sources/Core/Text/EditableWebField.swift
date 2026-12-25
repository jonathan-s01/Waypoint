// SPDX-License-Identifier: GPL-3.0-or-later
// A web page's multi-line text box (a contenteditable chat composer) read through the browser's text markers, not its
// AXValue. Waypoint only.
//
// Measured in the GitHub Copilot app's composer (WKWebView, AXTextArea, 18 Nov 2026): AXSelectedTextRange and the
// text markers agreed with the real caret, but AXValue and AXStringForRange held about two "\n" for each Return. Every
// offset after a line break read one or two characters late: arrows and Backspace said the wrong character, the word
// before was echoed, and the end was never reached ("bef▮ore." with the caret after "before."). Microsoft Teams
// (Chromium, 18 Nov 2026) reported its caret about two characters short of its value's end in the same way. The
// markers give the browser's own text, with one break per break.
//
// Only the field's own markers are used: its range and its selection. A marker's offset is the length of the marker
// text from the field's start to it, never AXIndexForTextMarker, which Chromium counts within the paragraph.
// AXTextMarkerForIndex counts from the top of the window instead (Copilot, 18 Nov 2026: index 0 gave
// "S" from the sidebar, and the marker it gave had no index back), so offsets are never turned into markers: the text
// is read once and sliced. The first build did turn them, and every letter read as "blank".
import Foundation
import ApplicationServices
import TurnOverAX

/// A web text area whose text and caret are read through its text markers.
open class EditableWebField: EditableText, WebBridged {
    public lazy var bridge = WebDocumentBridge(webArea: element)
    open override var textInfoClass: TextInfo.Type { WebFieldTextInfo.self }

    /// The field's own marker range, from its first character to after its last.
    public func fieldMarkerRange() -> AXTextMarkerRange? {
        guard let v = element.param("AXTextMarkerRangeForUIElement", element), CFGetTypeID(v) == AXTextMarkerRangeGetTypeID() else { return nil }
        return (v as! AXTextMarkerRange)
    }

    /// The field's text as the browser holds it, one break per break.
    public func markerText() -> String? {
        fieldMarkerRange().flatMap { element.param("AXStringForTextMarkerRange", $0) as? String }
    }

    /// A marker's offset in `text`: the length of the text from the field's start to the marker, when that text begins
    /// `text`; nil otherwise. AXIndexForTextMarker can't be used for this: Chromium counts it within the marker's
    /// paragraph (Teams, 20 Nov 2026: at the start of a second paragraph the marker caret was 0 and the index caret 314),
    /// and Teams's AXSelectedTextRange and AXValue gain about one character per line break (3 Dec 2026), so after a line
    /// or two the arrows read a line up.
    public func offset(of marker: AXTextMarker, from start: AXTextMarker, in text: String) -> Int? {
        let r = AXTextMarkerRangeCreate(kCFAllocatorDefault, start, marker)
        guard let prefix = element.param("AXStringForTextMarkerRange", r) as? String else { return nil }
        return Self.prefixLength(prefix, of: text)
    }

    /// The UTF-16 length of `prefix` when `text` begins with it; nil otherwise.
    public nonisolated static func prefixLength(_ prefix: String, of text: String) -> Int? {
        let p = Array(prefix.utf16), t = Array(text.utf16)
        guard p.count <= t.count, t[0..<p.count].elementsEqual(p) else { return nil }
        return p.count
    }

    /// The field's text as read, the marker text it is measured by, the field's start, and where the read text has
    /// line breaks the marker text lacks.
    public struct Snapshot {
        public let text: String
        public let markerText: String
        public let start: AXTextMarker
        /// Nil when the marker text has its own breaks; otherwise each break's offset in the marker text.
        public let breaks: [Int]?
    }

    /// The breaks `value` has that `markerText` lacks, by their offset in the marker text: nil unless the marker text has
    /// no break, the value has one, and the value without its breaks is the marker text. Teams (3 Dec 2026) joins its
    /// paragraphs with nothing in the marker text ("today?this is", one offset for the end of a line and the start of
    /// the next, so an arrow across it seemed not to move and played the edge sound); its value has the breaks.
    public nonisolated static func missingBreaks(value: String, markerText: String) -> [Int]? {
        func isBreak(_ c: UInt16) -> Bool { c == 10 || c == 13 || c == 0x2029 || c == 0x2028 }
        guard !markerText.utf16.contains(where: isBreak) else { return nil }
        var breaks: [Int] = [], rest: [UInt16] = []
        for c in value.utf16 { if isBreak(c) { breaks.append(rest.count) } else { rest.append(c) } }
        guard !breaks.isEmpty, rest.elementsEqual(markerText.utf16) else { return nil }
        return breaks
    }

    /// A marker-text offset in the value with its breaks. At an offset the breaks share, the marker's place in its own
    /// paragraph says which line it is on: past 0 the end of the line before; at 0 the start of the line after; on an
    /// empty line, the first empty one, or the last at the end (which empty line can't be told).
    public nonisolated static func valueOffset(_ offset: Int, breaks: [Int], indexInParagraph: Int?, paragraphEmpty: Bool, length: Int) -> Int {
        let before = breaks.filter { $0 < offset }.count, at = breaks.filter { $0 == offset }.count
        guard at > 0, indexInParagraph == 0 else { return offset + before }
        let step = !paragraphEmpty ? at : offset == 0 ? 0 : offset == length ? at : 1
        return offset + before + step
    }

    /// The field's text and how to measure its markers, when the caret's markers can be measured in it; nil otherwise,
    /// so the field is read by its value. Checked on every read: a browser's answers can change as the text grows.
    public func trustedMarkers() -> Snapshot? {
        var ok = false, result: Snapshot?, detail = "no marker text"
        if let range = fieldMarkerRange(), let text = element.param("AXStringForTextMarkerRange", range) as? String {
            let start = AXTextMarkerRangeCopyStartMarker(range)
            if let sel = selectedMarkers() {
                let a = offset(of: AXTextMarkerRangeCopyStartMarker(sel), from: start, in: text)
                let b = offset(of: AXTextMarkerRangeCopyEndMarker(sel), from: start, in: text)
                ok = a != nil && b != nil
                detail = "the caret's text isn't the start of the field's text (\((text as NSString).length) characters)"
            } else { detail = "no marker selection" }
            if ok {
                let breaks = element.string(kAXValueAttribute).flatMap { Self.missingBreaks(value: $0, markerText: text) }
                result = Snapshot(text: breaks != nil ? element.string(kAXValueAttribute) ?? text : text, markerText: text, start: start, breaks: breaks)
                if (breaks != nil) != lastBreaksFromValue {
                    Log.io(breaks != nil ? "web field: the marker text has no line breaks; they come from the value" : "web field: the marker text has its line breaks")
                    lastBreaksFromValue = breaks != nil
                }
            }
        }
        if ok != lastTrusted {
            Log.io(ok ? "web field: read by its markers" : "web field: \(detail); read by its value")
            lastTrusted = ok
        }
        return result
    }
    private var lastTrusted: Bool?
    private var lastBreaksFromValue: Bool?

    /// A marker's offset in the snapshot's text.
    public func position(of marker: AXTextMarker, in snap: Snapshot) -> Int? {
        guard let o = offset(of: marker, from: snap.start, in: snap.markerText) else { return nil }
        guard let breaks = snap.breaks else { return o }
        let p = bridge.index(of: marker)
        var empty = false
        if p == 0, breaks.contains(o), let v = element.param("AXParagraphTextMarkerRangeForTextMarker", marker), CFGetTypeID(v) == AXTextMarkerRangeGetTypeID() {
            empty = (element.param("AXStringForTextMarkerRange", v) as? String)?.isEmpty ?? false
        }
        return Self.valueOffset(o, breaks: breaks, indexInParagraph: p, paragraphEmpty: empty, length: (snap.markerText as NSString).length)
    }

    public func selectedMarkers() -> AXTextMarkerRange? {
        guard let v = element.attr("AXSelectedTextMarkerRange"), CFGetTypeID(v) == AXTextMarkerRangeGetTypeID() else { return nil }
        return (v as! AXTextMarkerRange)
    }

    /// The line around `offset` by its breaks, the break included; after a final break, the empty line at the end.
    public nonisolated static func hardLine(in text: String, at offset: Int) -> (Int, Int) {
        let u = Array(text.utf16), n = u.count
        func isBreak(_ c: UInt16) -> Bool { c == 10 || c == 13 || c == 0x2029 || c == 0x2028 }
        let o = min(max(offset, 0), n)
        if o == n, n > 0, isBreak(u[n - 1]) { return (n, n) }
        var s = o
        while s > 0, !isBreak(u[s - 1]) { s -= 1 }
        var e = o
        while e < n, !isBreak(u[e]) { e += 1 }
        if e < n { e += 1 }
        return (s, e)
    }

    /// The decision, pure: a multi-line text area that is not a password, inside a web page, whose browser answers a
    /// marker selection and counts its own text from 0.
    public nonisolated static func qualifies(axRole: String, subrole: String?, inWebArea: Bool, hasMarkerSelection: Bool, fieldStart: Int?) -> Bool {
        axRole == "AXTextArea" && subrole != "AXSecureTextField" && inWebArea && hasMarkerSelection && fieldStart == 0
    }

    /// Whether `element` is read this way. A browser without the marker calls, or one that counts the field from
    /// elsewhere in the page, keeps the AXValue reading.
    public static func isMarkerField(_ element: AXUIElement) -> Bool {
        guard element.role == "AXTextArea" else { return false }
        var p = element.element(kAXParentAttribute); var hops = 0; var inWeb = false
        while let x = p, hops < 40 { if x.role == "AXWebArea" { inWeb = true; break }; p = x.element(kAXParentAttribute); hops += 1 }
        guard inWeb else { return false }
        let bridge = WebDocumentBridge(webArea: element)
        let selection = bridge.selection()
        let ok = qualifies(axRole: "AXTextArea", subrole: element.string(kAXSubroleAttribute), inWebArea: true,
                           hasMarkerSelection: selection != nil, fieldStart: bridge.range(of: element)?.0)
        if !ok { Log.io("web field: no usable text markers (selection \(selection.map { "\($0.0)-\($0.1)" } ?? "none")); read by its value") }
        return ok
    }

    /// The caret by the field's index (AXSelectedTextRange), by the marker text and by AXIndexForTextMarker, when
    /// they disagree: the log says so, so a mark in another browser shows which of them drifts.
    private var lastDisagreement: [Int]?
    private var comparedAt = Date.distantPast
    open override func event_caret() {
        // Now and then, not at every caret move: it reads the whole field, only for the log (24 Dec 2026).
        if Date().timeIntervalSince(comparedAt) >= 5, let r = cfRange(element.attr(kAXSelectedTextRangeAttribute)), let sel = selectedMarkers(), let range = fieldMarkerRange(),
           let text = element.param("AXStringForTextMarkerRange", range) as? String {
            comparedAt = Date()
            let end = AXTextMarkerRangeCopyEndMarker(sel)
            let all = [r.location + r.length, offset(of: end, from: AXTextMarkerRangeCopyStartMarker(range), in: text) ?? -1, bridge.index(of: end) ?? -1]
            if Set(all).count > 1, lastDisagreement != all {
                Log.io("web field: the caret is \(all[1]) by the marker text, \(all[2]) by its marker index, \(all[0]) by the field's index")
            }
            lastDisagreement = Set(all).count > 1 ? all : nil
        }
        super.event_caret()
    }
}

/// A web field's text: the marker text, sliced by offset; every marker measured by the marker text before it.
public final class WebFieldTextInfo: AXTextInfo {
    /// Nil when the markers can't be trusted: then every answer is the value's, as for any other field.
    private lazy var trusted: EditableWebField.Snapshot? = field?.trustedMarkers()
    private var field: EditableWebField? { obj as? EditableWebField }
    private var markerText: String { trusted?.text ?? "" }

    private func offsets(of range: AXTextMarkerRange) -> (Int, Int)? {
        guard let t = trusted, let f = field,
              let a = f.position(of: AXTextMarkerRangeCopyStartMarker(range), in: t),
              let b = f.position(of: AXTextMarkerRangeCopyEndMarker(range), in: t) else { return nil }
        return (min(a, b), max(a, b))
    }
    private func selection() -> (Int, Int)? { field?.selectedMarkers().flatMap(offsets(of:)) }

    public override func storyLength() -> Int { trusted == nil ? super.storyLength() : (markerText as NSString).length }
    public override func characterStoryLength() -> Int? { trusted == nil ? super.characterStoryLength() : storyLength() }
    public override func textRange(_ s: Int, _ e: Int) -> String {
        guard trusted != nil else { return super.textRange(s, e) }
        let ns = markerText as NSString
        let cs = min(max(s, 0), ns.length), ce = min(max(e, cs), ns.length)
        return ns.substring(with: NSRange(location: cs, length: ce - cs))
    }
    public override func characterTextRange(_ s: Int, _ e: Int) -> String { trusted == nil ? super.characterTextRange(s, e) : textRange(s, e) }
    public override func caretOffset() -> Int? { trusted == nil ? super.caretOffset() : selection()?.1 ?? super.caretOffset() }
    public override func selectionOffsets() -> (Int, Int)? { trusted == nil ? super.selectionOffsets() : selection() ?? super.selectionOffsets() }

    /// The caret's line as the browser wraps it, from the caret's own marker; any other offset's by its breaks.
    public override func lineOffsets(_ offset: Int) -> (Int, Int)? {
        guard trusted != nil else { return super.lineOffsets(offset) }
        let hard = EditableWebField.hardLine(in: markerText, at: offset)
        guard hard.0 < hard.1, let sel = field?.selectedMarkers(), let (_, caret) = offsets(of: sel), caret == offset,
              let v = obj.element.param("AXLineTextMarkerRangeForTextMarker", AXTextMarkerRangeCopyEndMarker(sel)),
              CFGetTypeID(v) == AXTextMarkerRangeGetTypeID(), let r = offsets(of: v as! AXTextMarkerRange),
              r.0 >= hard.0, r.1 <= hard.1, r.0 <= offset, r.1 >= offset else { return hard }
        // The wrapped piece keeps its line's break, as the hard line does.
        return (r.0, r.1 + 1 == hard.1 ? hard.1 : r.1)
    }
}
