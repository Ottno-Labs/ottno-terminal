# Security policy

## Supported versions

Ottno Terminal is distributed as source only. Security fixes go to `main`; there are no release
branches or older versions to patch.

## Reporting a vulnerability

Please don't open a public issue, discussion, or pull request for a security problem.

1. Report it privately through GitHub: on the repository's **Security** tab, choose
   **Report a vulnerability**
   ([direct link](https://github.com/Ottno-Labs/ottno-terminal/security/advisories/new)).
2. If you can't use GitHub, email team@ottnoai.com.

Include what you found, the steps to reproduce it, the commit you tested, and your macOS version.
The maintainer will keep you informed while a fix is prepared, and the advisory will credit you
unless you'd rather not be named.

## Scope

Reports are especially useful for:

- terminal escape sequences that run commands, change the clipboard, or open files or links
  without the user's confirmation
- ways for terminal output or agent session files to inject text into the app's interface
- anything that makes the app open a network connection of its own
- `.command` files or `ssh://` links that run without confirmation

Problems in programs you run inside the terminal, such as a shell, `ssh`, or an AI agent, belong
with those projects.
