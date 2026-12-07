# 0003 — Terminal profile import spike

Date: 2026-11-22

## Result

The factory Clear Dark profile is readable at
`/System/Applications/Utilities/Terminal.app/Contents/Resources/Initial Settings/Clear Dark.terminal`.
Its archived `NSFont` and `NSColor` values can be decoded with AppKit. The synthetic fixture below
records the relevant appearance values without copying the Apple profile file or storing an
imported profile.

```json
{
  "font": {
    "postScriptName": "SFMonoTerminal-Regular",
    "pointSize": 12
  },
  "background": {
    "color": "#212734",
    "opacity": 0.95
  },
  "foreground": "#E6E6E6",
  "boldForeground": "#F0F0F0",
  "selection": "#334E5E",
  "ansi": {
    "normal": [
      "#35424C",
      "#B45648",
      "#6CAA71",
      "#C4AC62",
      "#6D96B4",
      "#BD7BCD",
      "#7CCBCD",
      "#DEE5EB"
    ],
    "bright": [
      "#465C6D",
      "#DF6C5A",
      "#79BE7E",
      "#E5C872",
      "#67B5ED",
      "#D389E5",
      "#84DDE0",
      "#E5EFF5"
    ]
  },
  "options": {
    "backgroundBlur": 0.5,
    "backgroundBlurInactive": 0,
    "backgroundSettingsForInactiveWindows": true,
    "fontAntialias": true,
    "fontHeightSpacing": 1,
    "fontWidthSpacing": 1,
    "dynamicANSIForegroundColors": false
  }
}
```

ANSI entries are ordered black, red, green, yellow, blue, magenta, cyan, white; hex channels are
rounded from the decoded RGB values, and background opacity is retained separately. The current
`TerminalTheme` stores only font name, point size, and background opacity, so it cannot yet
represent the full palette or options. A product importer should add value-type color fields before
this mapping is used by the app; this spike does not add import behavior or unarchive arbitrary
user-supplied profiles.

## Verification

- Decoded only the factory `Clear Dark.terminal` resource's font, color, and appearance-option
  fields with AppKit; the source profile was not copied into the repository.
- `swift build` passed.
- `swift test` passed (9 tests).
- `swift format lint --recursive --strict Sources Tests Package.swift` passed.
