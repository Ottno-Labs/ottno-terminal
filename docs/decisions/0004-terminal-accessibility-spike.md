# 0004 — Terminal accessibility spike (historical)

Date: 2026-11-22

On 2026-11-23 the maintainer removed VoiceOver-specific terminal work from the current scope.
The findings and implementation limitations below remain relevant to the existing text area.

## Result so far

SwiftTerm can copy visible terminal rows and cursor coordinates, but those APIs alone do not
establish that a pane is accessible to VoiceOver. Its macOS `AccessibilityService` is a stub, and
the selection coordinates captured by its renderer are not public.

A local probe fed `界x\r\ny` into a SwiftTerm view without starting a shell. The viewport snapshot
returned the two rows `界x` and `y`, with the cursor in column 1 of the second row. The joined
text `界x\ny` has a UTF-16 caret offset of 4, while SwiftTerm's `selectedRange()` returned
`{81, 0}`: it uses terminal grid coordinates rather than an offset in that copied text. It
cannot be passed directly to the accessibility text API. The probe did not exercise selection,
VoiceOver, or the running app.

A second offscreen probe used `terminalContentSnapshot(region: .viewport)` in SwiftTerm 1.99.3.
The copied viewport rows include per-cell text and widths, soft-wrap flags, and cursor row and
column in one snapshot. For `界x`, the CJK cell had width 2 and its continuation had width 0.
For `a` with a combining acute accent followed by an emoji, each cell contained two UTF-16 code
units, but their widths were 1 and 2 respectively. After moving the cursor ten columns into an
empty row, the snapshot's trimmed row text was empty while the cursor column was 10. An 81-column
ASCII sequence marked its second row as a soft-wrapped continuation. The probe did not implement a
mapper or accessible element. The snapshot does not contain the view's selection coordinates.

A test-only prototype now maps copied viewport cells to text and a UTF-16 insertion point. It
covers wide and combining characters, emoji, a cursor in unwritten cells, wide-cell continuations,
and soft-wrapped rows. A cursor on a wide continuation is mapped to the glyph's start.

A test-only `LocalProcessTerminalView` subclass exposes that snapshot through AppKit text-area
accessibility getters. Direct offscreen tests exercise the value, UTF-16 ranges, grapheme and line
navigation, insertion point, and scrolling away from and back to the live cursor. The prototype
rejects selection writes. SwiftTerm exposes whether a selection is active and its text, but not its
coordinates alongside the copied viewport; while a selection is active the prototype reports its
range as unavailable rather than presenting the cursor as the selection. Selection state and
content are read in separate transactions, so even that check can race with changes. Each getter
also recopies the viewport; performance has not been measured.

The app's terminal view now exposes a read-only text area using this mapping. It returns visible
text, character and line ranges, a best-effort insertion point, and active selection text; it
does not return an active selection range or accept accessibility selection writes. Offscreen
tests exercise mixed-direction logical text and concurrent output as well as the prototype cases.
Selection state and content are still sampled separately and can race. Each query recopies the
viewport. SwiftTerm posts frame-related value and selection notifications, but app-level debounce
and live delivery are unverified. Calling AppKit getters directly is not an accessibility-tree
or VoiceOver test.

## Limitations for future investigation

- Validate the cell-to-UTF-16 mapping under bidirectional text, concurrent output, viewport changes,
  and realistic accessibility-query workloads.
- Obtain reliable selection coordinates and support line and word navigation; do not infer a
  selection range from `selectedRange()` or an independently captured snapshot.
- Expose a text-area element and deliver appropriately debounced output and selection
  notifications without announcing background output indiscriminately.
- Verify the resulting accessibility tree and actual reading, navigation, selection and insertion
  point using VoiceOver. At the time of this spike, no VoiceOver verification had been performed.

Until those checks pass, complete terminal content accessibility is not verified. These items
are not part of the current VoiceOver-specific work scope.
