# The `unibrow` command

One command, all lowercase: `unibrow`. It is the app's own executable, reached
through a small launcher script in the bundle
(`Unibrow.app/Contents/Resources/bin/unibrow`), so there is no second binary to
keep in step with the app.

This page is the contract for the command's output. Every command, in this
repository and in a build that adds commands through `CommandLineExtension`,
prints through one layer (`Console` in `UnibrowCore`) and follows the rules
below. Sample output of every command is at the end.

## Commands

`unibrow` with no command prints the help (the launcher passes `help`); it never starts a copy of the app in the terminal.

| Command | Does | Needs the app running |
|---|---|---|
| `status` | One dashboard: Unibrow, Claude Code, what a build adds, updates, this macOS host; one `→` line per thing to do | no (says so) |
| `start` | Starts the app and waits until it answers (20 s at most) | no |
| `quit` | The menu's Quit: stops what the app runs, then waits until the process is gone (30 s at most); never kills | no (already stopped is fine) |
| `autostart [on\|off]` | Start at login, through the running app's login item; without a word, says whether it is on | yes (exit 5) |
| `connect` / `disconnect` | Adds or removes Unibrow's hooks in Claude Code's settings and tells a running app | no |
| `update` | Checks GitHub, installs a newer release after the same checks as the menu, restarts the app if it was running | no |
| `uninstall [--yes]` | Removes everything (below); asks first | started if a build needs it |
| `logs [--last 10m]` | Follows the app's log, or shows its last minutes | no |
| `version`, `help` | | no |

`screen` (what the notch is drawn around on each display) works but is not in
the usage text. A build of the app with more parts (`CommandLineExtension`)
adds its commands as a group of their own in `unibrow help`, its lines to
`status`, its flags and part to `uninstall`, and its subsystems to `logs`.

### What `uninstall` removes

In this order, stopping at the first thing that fails (then nothing after it is
removed and running it again finishes the job): what a build's extension keeps,
Unibrow's hooks in Claude Code's settings, the folder
`~/Library/Application Support/Unibrow`, the old folder link `cc-unibrow`, the
app (to the Trash), the login item, the preferences, and the `unibrow` links in
`PATH` that point into the app. A running app does this itself, the way its
menu does, then quits; with no app running and nothing that needs it, the
command does the same itself.

It keeps `settings.json.before-unibrow`, your copy of Claude Code's settings
from before Unibrow (it may be the only copy, and may hold secrets from
`env`), and says so. When Homebrew installed the app, it says to run
`brew uninstall --cask unibrow` to clear Homebrew's record.

Homebrew's cask never runs `unibrow uninstall`: Homebrew runs a cask's
uninstall script on every upgrade and reinstall. Its script runs `disconnect`.

## Getting it into PATH

- **Homebrew** links it for you (`binary` in the cask).
- **dmg or a build from source**: one line, once.

  ```sh
  sudo ln -sf /Applications/Unibrow.app/Contents/Resources/bin/unibrow /usr/local/bin/unibrow
  ```

  Any folder of yours that is in `PATH` works as well, then without `sudo`.

Link to the launcher script, never to `Contents/MacOS/Unibrow`: started through
a link to the binary, the process cannot find its own bundle.

## Output rules

1. **A command never runs silently.** It says what it is doing while it does
   it, one step per line, and ends with one final line that says what is true
   now.
2. **Steps.** A step that takes time is announced when it starts
   (`Checking for updates…`) and closed with a mark when it ends. In a terminal
   the running step shows a spinner and is replaced in place by its result;
   elsewhere each is a line of its own.
3. **Marks**, always the same and always followed by words, so colour is never
   the only carrier of meaning:

   | Mark | Meaning |
   |---|---|
   | `✓` | done, or in order |
   | `✗` | failed, or needs action |
   | `–` | skipped: nothing to do |
   | `…` | waiting on something else |
   | `•` | a plain fact |
   | `→` | what to run next |

4. **Colour and animation only in a terminal.** Plain line-by-line text when
   standard output is not a terminal, when `NO_COLOR` is set, or when
   `TERM=dumb`. Plain output carries exactly the same words.
5. **Streams.** Results go to standard output. Problems go to standard error,
   one sentence each, starting with `✗`.
6. **`--quiet`** (`-q`), on every command: only the final line and problems.
7. **Questions.** A command that removes something asks first and takes only a
   typed `yes`. Every question has `--yes`. A question with no terminal on
   standard input is not asked: the command exits with 64 and names the flag.
8. **Waits are bounded.** A wait says what it waits for and gives up with a
   sentence that says how long it waited.
9. **Idempotent.** Running a command twice ends in the same state, and the
   second run says that nothing had to change (`–`).
10. **Ctrl-C** stops the command, leaves a consistent state, says what was not
    done and exits with 130.
11. **`status`** is aligned key and value lines in sections, and ends with one
    `→` line for each thing that needs action.
12. **Wording.** Plain English, short sentences. "macOS host" for the computer,
    "Claude Code" in full, "iPhone". No emoji.

## A running copy from before the command

A Unibrow from before this command (0.4.12 and older) has no control socket.
When a copy of the very same bundle runs without answering, `status` says so
(and exits with 1), `start` refuses (opening it would only bring the old copy
forward), `quit` and `uninstall` ask it to quit the way AppKit quits an app,
and `update` does the same after installing, then starts the new version. That
makes the first `unibrow update` from an older version restart it like every
later one. Copies of the app elsewhere are never touched, and none of this
happens while `UNIBROW_CONTROL_SOCKET` names a socket.

```text
$ unibrow status
Unibrow
  … State           running, a version from before the unibrow command
  • Version         0.4.12
  • Start at login  unknown: the running Unibrow cannot be asked
…
→ The running Unibrow is older than this command: run `unibrow quit`, then `unibrow start`
[exit 1]

$ unibrow quit
  Quitting the running Unibrow (a version from before the unibrow command)…
✓ Unibrow has quit.
[exit 0]
```

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Done |
| 1 | The action failed or was declined |
| 3 | `status`: not connected to Claude Code |
| 4 | `connect`: Claude Code was not found |
| 5 | Unibrow is not running and the command needs it |
| 64 | Wrong usage, or a question without a terminal and without `--yes` |
| 130 | Ctrl-C |

`status` returns the first that applies: 3, then 5, then 1, else 0.

## Which settings file

`connect`, `disconnect`, `status` and `uninstall` act on one Claude Code
settings file: `settings.json` in the folder `CLAUDE_CONFIG_DIR` names, else
`~/.claude/settings.json`. Each of them prints the file it read or changed. A
second Claude Code config folder with its own settings file is not touched;
run the command again with `CLAUDE_CONFIG_DIR` set to it.

## Development

`UNIBROW_CONTROL_SOCKET` overrides the path of the socket the command uses to
reach the running app (`control.sock` in the app's folder), the way
`UNIBROW_SOCKET` does for the hook socket: a development copy next to an
installed one sets both. `start` passes `CLAUDE_CONFIG_DIR`, `UNIBROW_SOCKET`,
`UNIBROW_CONTROL_SOCKET` and `CFFIXED_USER_HOME` on to the app it opens
(`open --env`), so the app it starts is the one the next command talks to.

## Sample output

Captured on 2026-12-04 from a build of this branch, run as `unibrow` through a
link to the launcher, against a second copy of the app with its own bundle id,
a throwaway home (`CFFIXED_USER_HOME`), a throwaway `CLAUDE_CONFIG_DIR` and
its own sockets, so `~` below is that throwaway home. Output was piped, so it
is the plain form; in a terminal the same words come with colour and a spinner
that each result replaces in place. Only the host name and the app's path were
shortened.

```text
$ unibrow version
0.4.12
[exit 0]

$ unibrow frobnicate
✗ Unknown command: frobnicate
  Run `unibrow help` for the commands.
[exit 64]

$ unibrow status
Unibrow
  ✗ State           not running
  • Version         0.4.12
  • Start at login  unknown while Unibrow is not running
Claude Code
  ✗ Connection      not connected
  • Settings file   ~/.claude/settings.json
  ✓ Claude Code     found on this macOS host
Updates
  • Latest release  not checked while Unibrow is not running
This macOS host
  • Name            MacBook Pro
  • Screens         Built-in Retina Display

→ Not connected to Claude Code: run `unibrow connect`
→ Unibrow is not running: run `unibrow start`
[exit 3]

$ unibrow connect
  Looking for Claude Code…
  Adding Unibrow's hooks to ~/.claude/settings.json…
• Your settings from before are kept in ~/.claude/settings.json.before-unibrow.
✓ Connected to Claude Code: Unibrow's hooks are in ~/.claude/settings.json.
[exit 0]

$ unibrow connect
  Looking for Claude Code…
– Already connected to Claude Code: Unibrow's hooks are in ~/.claude/settings.json. Nothing changed.
[exit 0]

$ unibrow start
  Starting Unibrow…
✓ Unibrow 0.4.12 is running.
[exit 0]

$ unibrow start
– Unibrow 0.4.12 is already running. Nothing changed.
[exit 0]

$ unibrow status
Unibrow
  ✓ State           running
  • Version         0.4.12
  • Start at login  off
Claude Code
  ✓ Connection      connected
  • Settings file   ~/.claude/settings.json
Updates
  • Latest release  not checked yet
This macOS host
  • Name            MacBook Pro
  • Screens         Built-in Retina Display
[exit 0]

$ unibrow autostart
• Unibrow does not start at login.
[exit 0]

$ unibrow disconnect
  Removing Unibrow's hooks from ~/.claude/settings.json…
✓ Disconnected from Claude Code: Unibrow's hooks are out of ~/.claude/settings.json.
[exit 0]

$ unibrow disconnect
– Not connected to Claude Code: no hooks of Unibrow in ~/.claude/settings.json. Nothing changed.
[exit 0]

$ unibrow logs --last 2m
Timestamp               Ty Process[PID:TID]
2026-12-04 18:48:45.657 I  Unibrow[95479:6c3baea] [dev.andriitk.unibrow:hook-link] Hook relay linked to /Applications/Unibrow.app/Contents/MacOS/unibrow-hook
2026-12-04 18:48:45.657 I  Unibrow[95479:6c3baea] [dev.andriitk.unibrow:server] Listening on /tmp/claude/ubit/hook.sock
2026-12-04 18:48:45.657 I  Unibrow[95479:6c3baea] [dev.andriitk.unibrow:control] Listening for the unibrow command on /tmp/claude/ubit/control.sock
[exit 0]

$ unibrow update
  Checking for updates…
✓ Unibrow 0.4.12 is up to date.
[exit 0]

$ unibrow update            # the same copy, its version set to 0.4.11 (ad-hoc signed)
  Checking for updates…
✗ Unibrow 0.4.12 is available. This copy of Unibrow was built from source and cannot update itself. You still have 0.4.11.
[exit 1]

$ unibrow uninstall </dev/null
This removes Unibrow from this macOS host:
• its hooks in ~/.claude/settings.json (Claude Code asks in the terminal again)
• its folder ~/Library/Application Support/Unibrow (settings, activity history)
• its preferences and its login item
• the app /Applications/Unibrow.app (moved to the Trash)
It keeps ~/.claude/settings.json.before-unibrow: your copy of Claude Code's settings from before Unibrow.
✗ uninstall asks before it removes anything, and there is no terminal to ask in.
  Pass --yes to uninstall without the question.
[exit 64]

$ unibrow start             # Ctrl-C while it waits
  Starting Unibrow…
✗ Interrupted. Unibrow may still be starting. `unibrow status` says whether it runs.
[exit 130]

$ unibrow quit
  Quitting Unibrow…
✓ Unibrow has quit.
[exit 0]

$ unibrow quit
– Unibrow is not running. Nothing changed.
[exit 0]

$ unibrow autostart on
✗ Unibrow is not running, and only the running app can read or change its login item.
→ Unibrow is not running: run `unibrow start`
[exit 5]
```

Not captured from a real run, because they change a real setup: an update
that replaces the app and restarts it, `autostart on` / `off` with the app
running, and `uninstall --yes`. Their flows, word for word, are pinned by
`Tests/UnibrowAppTests/CommandsTests.swift` against a fake app and a fake
system. An update that installs ends like this:

```text
  Checking for updates…
✓ Unibrow 0.4.13 is available (you have 0.4.12)
  Downloading Unibrow 0.4.13…
✓ Downloaded Unibrow 0.4.13
  Checking its checksum, signature and notarization…
✓ Installed Unibrow 0.4.13
  Quitting Unibrow…
✓ Quit Unibrow 0.4.12
  Starting Unibrow…
✓ Unibrow 0.4.13 is installed and running.
```
