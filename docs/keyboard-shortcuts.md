# Keyboard shortcuts

These are the current app-menu shortcuts. ⌘ is Command, ⇧ is Shift, ⌥ is Option, and
⌃ is Control. Shortcut availability can vary with the keyboard layout.
Actions can be unavailable when there is no suitable pane, neighbor, or divider.

| Action | Shortcut |
|---|---|
| New pane / new window | ⌘T / ⌘N |
| Close pane / close window | ⌘W / ⇧⌘W |
| Reopen the most recently closed pane | ⇧⌘T |
| Settings | ⌘, |
| Quit | ⌘Q |
| Copy / paste / select all | ⌘C / ⌘V / ⌘A |
| Find / find next / find previous / use selection | ⌘F / ⌘G / ⇧⌘G / ⌘E |
| Increase / decrease / reset font size | ⌘+ / ⌘- / ⌘0 |
| Toggle pane zoom | ⇧⌘Return |
| Focus pane number 1–9 | ⌘1–⌘9 |
| Focus previous / next pane in reading order | ⇧⌘[ / ⇧⌘] |
| Focus a neighboring pane | ⌥⌘ and an arrow |
| Swap with a neighboring pane | ⌥⇧⌘ and an arrow |
| Move the focused pane's divider | ⌃⌘ and an arrow |
| Balance all panes | ⌃⌘0 |
| Show / hide the pane navigator | ⌃⌘S |
| Focus the next pane that needs you, across windows | ⇧⌘U |

In the navigator, ↑ and ↓ move between cards, Return or Space focuses the highlighted pane, and
double-clicking a name renames it. Each card also has a context menu. The Pane menu's
**Panes Needing You** submenu jumps to any waiting pane in any window.

The app menu also offers Secure Keyboard Entry, terminal clipboard-write permission,
command completion notifications, and sound effects; the File menu offers profile imports, and the
View menu offers the font panel, profile selection, and translucent background. These commands have
no shortcut.
For pane numbering, divider behavior, and other interaction details, see [tile layout](layout.md).

## Terminal.app comparison

Apple documents ⌘N for a new window, ⌘C/⌘V for copy and paste, and ⌘+/⌘- for font size
in [Terminal keyboard shortcuts](https://support.apple.com/guide/terminal/keyboard-shortcuts-trmlshtcts/mac).
Those shortcuts have corresponding Ottno actions. Important differences are intentional:

| Shortcut or action | Terminal.app | Ottno Terminal |
|---|---|---|
| ⌘T | New tab | New pane |
| ⌘W | Close tab | Close pane |
| ⇧⌘T | Show or hide the tab bar | Reopen a closed pane |
| ⇧⌘Return | Send Return without marking | Toggle pane zoom |
| Next / previous tab or pane | Control-Tab / Control-Shift-Tab | ⇧⌘] / ⇧⌘[ |

Ottno has no tab bar or Terminal.app mark commands. These differences are not a claim of
complete Terminal.app parity; other menu actions and shortcuts may differ.

## System and accessibility review

- The earlier ⌃⌥⌘-arrow divider shortcuts matched VoiceOver's
  [rotor commands](https://support.apple.com/guide/voiceover/mchlp2719/mac) when the
  VoiceOver modifier is Control-Option. Divider commands now use ⌃⌘-arrow instead, and
  Balance Panes uses ⌃⌘0. Splitters also expose accessibility increment, decrement,
  and balance actions.
- Control-Command-Up Arrow is a Finder-specific shortcut for opening the enclosing folder
  in a new window, per [Mac keyboard shortcuts](https://support.apple.com/en-us/102650).
  Ottno uses it only while its menu command is active. Apple's
  [keyboard guidance](https://developer.apple.com/design/human-interface-guidelines/keyboards)
  generally discourages Control as a custom modifier; it is used here to retain directional
  arrow commands without the known VoiceOver rotor collision. A configurable shortcut map
  could avoid individual conflicts but is not implemented.
- The app does not intentionally assign the documented Control-arrow Mission Control shortcuts
  or the Fn-Control-arrow [window-tiling shortcuts](https://support.apple.com/guide/mac-help/mchl9674d0b0/mac).
  System shortcuts, VoiceOver modifiers, keyboard layouts, and third-party utilities can be
  customized, so this is not an exhaustive conflict guarantee.

The menu bindings and the VoiceOver-conflicting modifier regression have automated offscreen
coverage. Live keyboard delivery, Terminal.app menu comparison, localized layouts, and
VoiceOver rotor and splitter behavior still require verification on a Mac.
