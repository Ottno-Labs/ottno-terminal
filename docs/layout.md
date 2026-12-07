# Tile layout

`TileLayout` is the pure Swift reducer that arranges terminal panes into balanced
rows. It takes an arrangement and window/font metrics, then returns a new
arrangement or pane frames. It has no AppKit dependency; the app supplies the
current terminal cell metrics and window size.

The [QA checklist](qa.md) lists the native checks that tests can't cover.

## Row selection

For each possible row count from `1...paneCount`, the engine creates a balanced
shape whose row counts differ by at most one. It estimates each pane's columns
and usable terminal rows from its width, height, font cell size, and header.
The score is the mean of:

```text
ln(columns / idealColumns)^2 + ln(rows / idealRows)^2
```

The score receives a 100-point penalty if any pane is below the minimum. The
lowest score wins; ties prefer fewer rows. The current row count is retained
unless the best score improves on it by more than the 0.08 hysteresis margin.
If no candidate meets the minimum, the current arrangement is left unchanged
and `canFit` reports that another pane does not fit.

The initial design values are 100×34 ideal cells, 40×8 minimum cells, a 1-point
gap, and a 0.08 hysteresis margin. Multi-pane windows use a 22-point pane
header; a lone pane gives that space back to the terminal. These values remain provisional
pending maintainer review; the engine's frame minimum is not a substitute for the native window
minimum-size policy.

Before adding a pane, the app previews the actual resulting frames and checks
each against its terminal's measured cell size and legacy scroller width. If a
pane would fall below 40×8 cells, the new pane opens in a new window using the
focused pane's current local directory. The app requests an accessibility
announcement for that window.

The native window has a single-pane minimum based on the largest measured pane.
For interactive resizing, the window delegate also previews the reflowed grid and
its actual weighted frames. It accepts a different shape when every pane fits;
otherwise it constrains the requested size toward the current size. Hidden panes
remain in the calculation while zoomed. If a window is already below the minimum,
it can grow or move directly to a size that fits.

AppKit's `setFrame(_:display:)` bypasses these constraints, so font changes,
display transitions, and other programmatic resizing can still leave
existing panes below the minimum. The resize delegate is covered by offscreen
tests; detailed live resize and performance results have not been recorded.

## Stable placement and weights

- **Add:** append to the shortest row, choosing the bottom-most row on a tie.
  When a new row is needed, create it at the bottom and peel panes from the
  longest rows (bottom-most first) to populate it. The new pane is placed last.
- **Close:** remove the pane and fill an imbalance by moving the last pane from
  the nearest longer row; the lower row wins a tie. If a row is dissolved, its
  panes are appended to the shortest rows, bottom-most first on ties.
- **Resize:** grow or dissolve rows to match the selected count. Hysteresis
  prevents row-count churn during gradual size changes.
- **Swap and reopen:** swap exchanges pane IDs without renumbering. Reopen
  restores the saved arrangement exactly when it has not changed; otherwise it
  applies the normal add rule.
- **Weights:** frames use normalized row-height and per-row column-width
  weights. Adding or closing resets affected column weights; changing the row
  count resets all weights.
- **Frames:** coordinates are pixel-aligned to the supplied backing scale, with
  a 1-point gap between panes. Rows are represented top-to-bottom even though
  AppKit frame coordinates originate at the bottom-left.

## Workspace model

`Workspace` owns pane metadata, the `TileLayout` arrangement, the focused and
zoomed pane IDs, and a close history capped at ten entries. `PaneID` remains
opaque and monotonic; the user-facing number is the lowest available positive
integer and is reused when a pane closes. Adding a pane gives it focus.

Keyboard focus follows the selected pane. ⌘1–⌘9 selects a pane by its permanent number;
⌘⇧[ and ⌘⇧] cycle in reading order, and ⌘⌥ with an arrow selects a spatial neighbor.
Vertical navigation uses the pane's horizontal center and the frames of the adjacent row.
Cycling wraps; spatial navigation stops at an edge. Selecting another pane while zoomed
returns to the grid. The focused pane has a high-contrast numbered **Active** badge in its header
and navigator card. An accent line under that header marks the tile without tinting terminal
output. Full-tile rings are reserved for attention and drop targets. The window title follows
the focused pane, and its subtitle shows the permanent pane
number and total pane count separately so gaps and reordering are not presented as an ordinal
position. Native window tabbing is disabled. A nonempty terminal-reported title takes precedence;
otherwise the title shows the local foreground executable and validated directory. Process
fork, exec, and exit events and submitted input schedule brief refreshes rather than an idle
polling timer. Observation is best effort: very short-lived commands or processes that cannot
be inspected may not be named. Window chrome has offscreen tests.

The navigator sits to the left of the grid in the same window. The grid lays itself out from its
own bounds, so showing, hiding, or resizing the navigator changes only the space it is given; the
tiling rules above are unchanged. The window's minimum size is the grid minimum plus the navigator
and title bar, and it is updated after the split view settles. The grid's accessibility tree is
the same with the navigator shown or hidden. The pane header shows the agent and its mode and a
status chip for agent panes, and an orange or green ring on unfocused panes that need you or have
finished.

Drag a pane's header onto another pane in the same window to swap their positions. The
destination is highlighted while dragging; dropping elsewhere cancels. ⌘⌥⇧ with an arrow
swaps the focused pane with its spatial neighbor, and the same actions are in the Pane menu.
Swapping the same two panes again reverses the move. Pane numbers, sessions, and focus follow
the panes, not their positions; keyboard swaps leave zoom. Cross-window drags are not accepted.

Drag a 1-point divider to resize adjacent panes; its hit target is wider than the visible line.
The Pane menu's ⌃⌘-arrow commands move the divider by one terminal cell. They use the focused
pane's right or bottom divider, or its left or top divider when there is no divider on that side.
Double-click a column divider to balance all columns in that row, or a row divider to balance all
row heights. Pane > Balance Panes (⌃⌘0) balances both axes. Divider controls are unavailable
while a pane is zoomed.

Resizing uses each affected terminal's measured 40×8-cell minimum, including its header and legacy
scroller. Existing panes can already be below that minimum after a programmatic window or font
change; a divider cannot make them smaller. Balancing is rejected if it would make a pane smaller
while below its minimum. A splitter exposes its orientation, label, value, increment/decrement
actions, and a press action to balance; it can also receive keyboard focus and respond to arrow keys.
These interactions have offscreen tests.

The grid, panes, and pane headers are accessibility groups. Visible panes and splitters are
exposed in reading order, with column splitters between adjacent panes and row splitters between
rows. Reordering, closing, and zooming update that order; zoom exposes only the visible pane.
Header text and close controls have pane-specific labels. Offscreen checks verify this structure
and that the default opaque terminal and header text meet 4.5:1 contrast in light and dark
appearance. Imported colors and translucent backgrounds can differ. Terminal text accessibility
exposes read-only viewport text; accessibility-driven selection is not supported.

⌘⇧Return zooms the focused pane and hides the others; toggling it again restores their
grid frames and keyboard focus. Hidden sessions keep receiving output. SwiftTerm's default
Core Graphics view uses a view-bound display link that does not fire while hidden, and redraws
when unhidden. Adding a pane to the same window or focusing another pane returns to the grid.
Reopening a pane also returns to the grid. These behaviors have offscreen regression tests.

Closing a focused pane selects the next surviving pane in the prior reading
order, or the previous one when there is no successor. Closing an unfocused
pane preserves focus. A reopened pane keeps its old number if free; otherwise
it receives the lowest free number. Its saved arrangement is restored exactly
if the layout has not changed since close, and is added using the normal layout
rule if it has. ⌘⇧T reopens the most recently closed pane in a fresh shell using
its last known local directory. If the restored arrangement would violate the
minimum size, the pane opens in a new window; history is retained if opening
that window fails. Closing the last pane closes the window and its history.

## Measured baseline

In the original model baseline, the system monospaced font at its default 13-point size
measured 8.0361328125 points wide and 15.310546875 points high
(`maximumAdvancement.width` and `ascender - descender + leading`). The
following results use that font measurement, a 22-point header, the 0.08
margin, and these sample window dimensions. The production grid now uses
SwiftTerm's pixel-snapped cell geometry, which can differ from these values:

| Window | Shape at 16 panes | Existing panes relocated while adding 2–16 | Capacity before `canFit` is false |
|---|---:|---:|---:|
| 16-inch, 1728×1117 pt | 4+4+4+4 | 4 | 35 |
| 13-inch, 1470×956 pt | 4+4+4+4 | 3 | 24 |
| 27-inch, 2560×1440 pt | 5+5+6 | 2 | 63 |
| Ultrawide, 3440×1440 pt | 5+5+6 | 3 | 90 |
| Portrait, 1440×2560 pt | 3+3+3+3+2+2 | 2 | 68 |

These are repeatable layout-model measurements, not guarantees about every
display or native window size. Capacity means the largest pane count for which
some row count meets the engine's 40×8 minimum under these metrics; it does not
include window chrome or the app's per-pane scroller checks.

The prototype reference uses assumed 7.8×16-point cells and a 20-point header.
Its 16-inch growth sequence moves five existing panes by pane 16 and fits 35
panes. With measured font metrics, the row count instead grows at pane 8
(`3+3+2`), moves one pane there, and moves three more when it grows again at
pane 16. The final 16-pane shape and measured capacity remain the same. Both
sequences are retained as regression tests so changes to the estimates are
visible.

## `layout-lab`

The dev-only executable runs scripted operations against the same reducer and
prints each row shape, moved and shifted panes, whether another pane fits, and
the resulting frames. By default it uses the current system monospaced font,
a 22-point header, a 1728×1117-point window, and 15 adds after pane 1.

```sh
swift run layout-lab --help
swift run layout-lab
swift run layout-lab --cell 7.8x16 --header 20
swift run layout-lab --size 1728x1117 --cell 8.0361328125x15.310546875 \
  --header 22 --sequence "add add add add add add add add add add close 5 reopen resize 1470x956 add"
```

Options are `--size WIDTHxHEIGHT`, `--cell WIDTHxHEIGHT`, `--header POINTS`,
`--scale FACTOR`, `--hysteresis VALUE`, and `--sequence OPERATIONS`. Operations
are `add`, `close PANE`, `swap PANE PANE`, `resize WIDTHxHEIGHT`, and `reopen`.
The sequence starts with pane 1. Adds allocate increasing pane IDs, and close
history retains up to ten snapshots. An invalid option or operation exits with
an error.

## Verification

`TileLayoutTests` cover the prototype and measured 16-inch growth sequences,
minimum-capacity reporting, stable add/close placement, pixel-aligned frames,
weights, divider movement and balancing, reopen behavior, and monotonic resize sweeps.
Deterministic divider cases exercise minimums and unaffected boundaries at 1× and 2× scales.
A deterministic walk
across eight seeds runs 1,000 add, close, resize, or reopen operations per seed,
checking unique panes, balanced nonempty rows, and bounded non-overlapping
frames after each operation.

The current local Command Line Tools installation requires explicitly loading
its Swift Testing macro plugin when running tests:

```sh
swift test -Xswiftc -load-plugin-library \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

Hosted CI runs the repository's normal `swift test` command.
