# Terminal profile import

The first launch offers Terminal.app's Clear Dark appearance in a dismissible, nonmodal
window banner. Choose **Use Clear Dark** to import it, or **Not Now** to continue with the
system appearance. File > Import Clear Dark remains available later.

File > Import Terminal.app Profile reads the `Window Settings` preference and lets you choose
one saved profile. File > Import .terminal File reads a selected `.terminal` file. Both import
only appearance settings; they do not execute or save profile commands, shell configuration,
environment values, or other unsupported fields.

Supported settings are the font, text and background colors, background opacity, selection
color, and the 16 ANSI colors. Missing fields use the app's system font/colors or SwiftTerm's
default selection and ANSI colors. Selection text uses the imported foreground when one is
provided. ANSI colors are RGB; their alpha values are not applied. Bold-text color, cursor
settings, blur, background images, font spacing, and other Terminal.app options are not imported.

Fonts must be monospaced and 10–72 points. If an archived font is unavailable or proportional,
the system monospaced font is substituted and the app reports the change. Out-of-range font
sizes are adjusted with a warning. In particular, Terminal.app's private Clear Dark font can
resolve to a proportional system font outside Terminal.app; it is not copied into this app.
An invalid supported field rejects the import rather than silently accepting it.

Each import is saved as a separate local profile, including its name and only the supported
appearance values. The chosen profile applies to the current window and new panes; future windows
and launches use it too. Existing other windows do not change. View > Profiles selects a saved
profile or restores System Appearance for the current and future windows. Manual font and
transparency changes remain per-window and are not saved as profile edits.
Appearance Settings changes the default for new windows without changing existing windows.

Applying an imported profile with a background opacity below 100% enables translucency in the
current window. New windows start opaque, even when their default profile specifies
translucency. Use View > Translucent Background to enable it; the profile's opacity is retained.
Reduce Transparency still makes the window opaque. Importing an opaque profile keeps translucency
off.

Profile files are limited to 4 MiB and individual font/color archives to 1 MiB. Only the selected
preference profile is decoded; font and color archives use secure class-restricted decoding.
No imported profile or private preference values are copied into the repository or transmitted.
Detailed live file-picker, first-run banner, rendering, keyboard, and VoiceOver results have not
been recorded.
