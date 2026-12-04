<div align="center">

<img src="docs/icon.png" width="128" alt="Unibrow icon">

# Unibrow

### Approve Claude Code from your MacBook notch.

Every permission prompt, question, update and “done” from all your Claude Code sessions,
in one list that grows out of the notch. Hover, read, click. Never switch windows.

[![Release](https://img.shields.io/github/v/release/andriitk/unibrow?label=release&color=F28C28)](https://github.com/andriitk/unibrow/releases/latest)
[![Download for macOS](https://img.shields.io/badge/Download-for%20macOS-F28C28?logo=apple&logoColor=white)](https://github.com/andriitk/unibrow/releases/latest/download/Unibrow.dmg)
[![Homebrew](https://img.shields.io/badge/Homebrew-cask-FBB040?logo=homebrew&logoColor=white)](#install)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Signed and notarized](https://img.shields.io/badge/signed-notarized-2ea44f)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**[Website](https://getunibrow.app/)** · [Install](#install) · [How to use](#how-to-use) · [FAQ](#faq) · [How it works](docs/ARCHITECTURE.md)

</div>

https://github.com/user-attachments/assets/bd267ef5-2e9b-4c98-a944-dddaf7b67ff7

## Why

You run Claude Code in five terminals across three projects. One of them has
been waiting two minutes for *“Do you want to proceed?”* in a window you are
not looking at.

Unibrow puts every one of those prompts in the notch, the one place on screen
you always see. A number in the notch means *Claude needs you*; hover to see
what, and answer right there. The terminal keeps working exactly as before.

## Features

| Feature | What it does |
|---|---|
| **Answer from the notch** | Allow, Always or Deny a command, an edit, a URL or an MCP tool, with the exact command or a diff in front of you. |
| **Every kind of prompt** | Permission requests, questions with options, plans, MCP forms and sign-in links. |
| **Many sessions, one list** | Grouped by project, with the git branch, a session tag and the app it runs in. One click jumps to that window. |
| **Knows what is risky** | For `git push --force`, `git reset --hard`, `rm -rf` and a few `gh` commands, an *Impact* line says what would be touched. |
| **Quiet when it should be** | Alerts for failed turns, blue *update* rows while agents still run, a green ✓ when a session is done. No sound for any of them. |
| **Your terminal still works** | Answer there and the card goes away. Pause or quit Unibrow and Claude Code asks in the terminal as always. |
| **Private by design** | No account, no analytics. Requests travel over a local socket only your user can open. |
| **Easy to keep current** | Signed and notarized, checks for a new version once a day and updates in one click. |

## Install

**[Download for macOS](https://github.com/andriitk/unibrow/releases/latest/download/Unibrow.dmg)**: open the disk image and drag
**Unibrow** to Applications.

Or with [Homebrew](https://brew.sh):

```sh
brew install --cask andriitk/unibrow/unibrow
```

Either way it is the same signed and notarized app, for Apple silicon and
Intel, and it updates itself from the menu.

Open Unibrow once and choose **Connect**. From then on, prompts from every new
Claude Code session show up in the notch.

From a terminal, or on a macOS host without a display, the same in two
commands (Homebrew puts `unibrow` in your PATH; for the disk image see
[From a terminal](#from-a-terminal)):

```sh
unibrow start
unibrow connect
```

> [!NOTE]
> Connecting adds Unibrow’s hooks to `~/.claude/settings.json`; your other
> settings stay as they are and a copy of the file is saved first.
> **Disconnect from Claude Code** in the menu takes them out again, and so does
> `brew uninstall --cask unibrow`.

**Requirements:** macOS 14 Sonoma or later and [Claude Code](https://code.claude.com).
Works on MacBooks with a notch, with a Dynamic Island (the island floats as a pill
under the top edge) and without either, and on external displays.

<details>
<summary><b>Build from source</b></summary>

Needs Apple’s Command Line Tools (`xcode-select --install`). A build from
source draws Unibrow's own mark in the notch; the drawings in the released
app are licensed and not part of this repository.

```sh
git clone https://github.com/andriitk/unibrow.git
cd unibrow
make install                       # build and start Unibrow.app
```

Then choose **Connect** in the menu. Or in one step, which clones to
`~/.local/share/unibrow/src` and runs the same build:

```sh
curl -fsSL https://raw.githubusercontent.com/andriitk/unibrow/main/install.sh | sh
```

</details>

## How to use

### Reading the notch

The right side of the notch says what is going on. When several things are
true at once, the first one in this table wins:

| Right side | It means | Do |
|---|---|---|
| 🔴 **!** | A session stopped on an API error | Hover the notch |
| 🟠 a number | Claude (or an MCP server, or a background agent) waits for you in that many places | Hover the notch |
| 🟢 **✓** | A session finished its turn and nothing runs in it any more | Hover to see which one, or ignore it |
| 🔵 **•••** | Claude replied, but background agents or tasks in that session still run | Nothing yet; it turns into ✓ when the work is done |
| A short slide-down for a few seconds | Something just arrived | Read it, or hover to act |

Hover the notch and it opens into a list, grouped by project. Move the pointer
away and it closes.

### What can show up

**Permission requests.** Claude wants to run a command, edit a file, fetch a
URL or use an MCP tool. You see the exact command or a diff of the edit.

- **Allow**: run it once.
- **Always**: run it and don’t ask again for this kind of action, the same as
  *“Yes, and don’t ask again”* in the terminal.
- **Deny**: refuse. Claude stops the turn and waits for your next message,
  as after a refusal in the terminal. (On a plan, **Keep Planning** asks for
  changes instead.)
- **Details**: the full, exact input. Headlines shorten long paths (`~/…`);
  *Details* never does, so you always see what will really run.
- **Impact**: for a few risky shell commands, up to three lines on what they
  would touch, looked up on your Mac before the card appears.

<details>
<summary>Which commands get an Impact line</summary>

- `git push --force` (`-f`, `--force-with-lease`, `+branch`): the remote,
  its host and repository (`github.com-work → org/app`), the branch, and
  how many commits on the remote are not in your branch and would be
  overwritten, *as of your last fetch* (nothing is fetched);
- `git reset --hard`, `git checkout -- .`, `git restore …`, `git clean -f`:
  how many files with uncommitted changes, or untracked files, would go;
- `rm -r` / `rm -rf`: each target's real path, whether it exists, how many
  items it holds (counting stops at 10,000; links are not followed), and
  whether it is outside the project, your home folder or a top-level folder;
- `gh pr create|merge`, `gh repo delete|archive`, `gh release
  create|delete`, `gh api -X DELETE`: which account (from a
  `GH_TOKEN=$(gh auth token -u <login>)` prefix, otherwise gh's default
  account) and which repository.

It is a hint, not a check: it never changes **Allow**, and when the command
is unclear (variables, globs, `bash -c`, loops, here documents) or the
lookup takes longer than 0.3 s, there is simply no Impact line.

</details>

**Questions.** Claude asks you to choose. Pick one or more options, or
**Other…** to type your own answer, then **Submit**.

**Plans.** Claude finished a plan in plan mode. **Approve** to start, or
**Keep Planning** to ask for changes.

**MCP server requests.** An MCP server asks for input mid-task: a **form**
shows as native fields, a **sign-in link** shows its full URL with the real
host highlighted. **Submit**, **Decline** or **Cancel**, as in the terminal.

<details>
<summary>More on MCP forms and links</summary>

A **form** (text, numbers, dates, emails, yes/no, choices) shows as native fields with
the server's checks; password- and token-like fields are hidden as you type.
A **sign-in link**
shows the full URL with the real host highlighted and look-alike tricks
called out (international host names as punycode, no HTTPS); **Open** opens
it in your browser. Nothing opens by itself, and a link with a user name
before the host or characters browsers read differently is shown but not
opened. A form the notch cannot
show offers **Answer in Terminal**. While such a card waits, Claude Code shows
no dialog of its own (it waits for the notch), so the card counts down: after
about two minutes, or right away with **Answer in …**, the request moves to
Claude Code's own dialog.

</details>

**Alerts.** A red row when a turn stops on an API error (rate limit,
overload, sign-in, billing…), with the error details one click away, and an
orange row when a background agent needs your input. Click to jump to the
session; the row goes away once the session moves on.

**Updates.** Claude Code ends a turn whenever Claude replies, also while
background agents or background shells it started are still running. Such a
turn is not the end of the work, so it shows as a blue row under
**Updates**: *Claude Code replied · 2 agents still working* (or *1 background
task still running*), with the first line of the reply. When the background
work is done and Claude's follow-up turn ends with nothing left running, the
same row turns into a **Finished** one. No sound, no number.

**Finished.** A quiet green row when a session completes its turn and nothing
runs in it any more. No sound, no number. Click an update or finished row to
jump to that session; it disappears by itself when you send your next
message there, and **Clear** dismisses them all.

Every card shows the **project**, **git branch**, a short **session tag** (so
two terminals in the same project are easy to tell apart) and the **app** the
session runs in. Click **Cursor ↗**, **Terminal ↗**, **PyCharm ↗**… to jump
straight there. A request from a subagent says who asks, **subagent:
general-purpose**, with a number (**#2**) when several of that type started in
the session. While subagents run in a session, its alerts, updates and
finished rows carry a small **2 agents** label (hover for their types); it
never opens the notch by itself.

### The terminal still works

Unibrow never takes a prompt away. Answer in the terminal and the card
vanishes from the notch. Quit Unibrow (or pause it) and Claude Code asks in
the terminal as it always did.

### Menu bar settings

Click the eyebrow in the menu bar:

| Setting | Default | What it does |
|---|---|---|
| Pause (ask in Terminal) | off | Unibrow steps aside: every prompt and MCP request goes to the terminal (including ones already waiting in the notch) and nothing shows in the notch, alerts and finished notices included. The eyebrow closes its eyes. |
| Play Sound | on | A short sound when Claude needs you. Pick it in the row under the setting: Tink (the system's), Pop, Chime, Drop, HUD or Power Up; a click plays it. Updates and finished notices are always silent. |
| Show Finished Sessions | on | The blue “update” and green “done” rows. Alerts (a stopped turn, an agent waiting for input) show either way. |
| Launch at Login | off | Start Unibrow with your Mac. |
| Exact Window Focus | off | Jump to the session’s *own* window, not just its app. See below. |

The menu also has:

- **Activity**: a square per day for the last half year, coloured by how many
  prompts you typed that day. Point at a day for its prompts, tool calls and
  sessions. Counted on this Mac from Claude Code's own history
  ([what is read and kept](PRIVACY.md)).
- **Uninstall Unibrow…**: disconnects from Claude Code, moves the app's folder
  and the app to the Trash and removes its settings.
- **Check for Updates…** and **About Unibrow** (opens the website). Unibrow
  also checks by itself once a day; when a new version is out, an orange dot
  appears on the menu bar icon and the item becomes **Update to 0.x.y ●**.
- **Connect iPhone (Coming Soon)**: not available yet.

### From a terminal

Everything the menu does for a macOS host, `unibrow` does from a shell, for
scripts and for a host without a display. Homebrew links it for you. With the
disk image, link it once (any folder in your PATH works, then without `sudo`):

```sh
sudo ln -sf /Applications/Unibrow.app/Contents/Resources/bin/unibrow /usr/local/bin/unibrow
```

| Command | Does |
|---|---|
| `unibrow status` | What runs, what is connected, and what to run next |
| `unibrow start` / `quit` | Start Unibrow; quit it and wait until it has stopped |
| `unibrow autostart on\|off` | Start Unibrow at login (without a word: say whether it does) |
| `unibrow connect` / `disconnect` | Add or remove Unibrow's hooks in Claude Code's settings |
| `unibrow update` | Install the latest release; restarts Unibrow if it was running |
| `unibrow uninstall` | Remove Unibrow and everything it keeps (asks first, `--yes` skips) |
| `unibrow logs` | Follow Unibrow's log (`--last 10m` for the recent part) |
| `unibrow help` | Every command, the exit codes, and the path from nothing to a working setup |

Every command says what it does while it does it, prints results to standard
output and problems to standard error, and has stable exit codes
([docs/CLI.md](docs/CLI.md)).

### Exact Window Focus (optional)

With ten Cursor windows open, **Cursor ↗** should open the right one.

- **Cursor, VS Code, Windsurf and JetBrains IDEs** jump to the right project
  window out of the box.
- **For every app**, including Terminal, iTerm2 and Ghostty, turn on **Exact
  Window Focus** in the menu and allow Unibrow in *System Settings → Privacy &
  Security → Accessibility*. macOS only lets apps find other apps’ windows
  this way. Unibrow uses it to read window titles and raise one window,
  nothing else.

## FAQ

<details>
<summary><b>Where does it work?</b></summary>

Wherever Claude Code runs on your Mac: any terminal
(Terminal, iTerm2, Ghostty, Warp, tmux…), the terminals inside Cursor, VS Code
and JetBrains IDEs, and the Claude desktop app. Not in cloud sessions
(claude.ai/code) or over SSH, where Claude Code runs on another machine.

</details>

<details>
<summary><b>Can several sessions wait at once?</b></summary>

Yes, as many as you like. Each request
gets its own card.

</details>

<details>
<summary><b>Is my code sent anywhere?</b></summary>

No. Unibrow has no analytics and no account.
Requests stay in a private local socket that only your user can open. The
only thing the app asks the network for is a newer version of itself, from
GitHub: once a day, and when you choose **Check for Updates…**. See the
[privacy policy](PRIVACY.md).

</details>

<details>
<summary><b>Does it need special permissions?</b></summary>

No. The app never reads your project
files, so macOS never asks about Documents or Desktop; the hook, which runs
inside your terminal with its access, reads the git branch and, for the
*Impact* line, runs read-only `git` commands and counts files. Accessibility
is only for the optional *Exact Window Focus*.

</details>

<details>
<summary><b>Does it slow Claude Code down?</b></summary>

No. Hooks that only report events run in
the background and finish in milliseconds. A risky shell command (see
*Impact*) waits at most 0.3 s more for its lookups before the card appears.

</details>

<details>
<summary><b>Can I use it only in some projects?</b></summary>

No. **Connect** covers every project of your user. To keep prompts in the
terminal for a while, choose **Pause (ask in Terminal)** in the menu.

</details>

<details>
<summary><b>Why didn’t a prompt show up?</b></summary>

Claude Code reads its hooks when a session
starts, so restart sessions that were open before you connected Unibrow. In
*auto* and *bypass* permission modes Claude rarely asks at all, so there is
less to show.

</details>

<details>
<summary><b>What exactly does Connect change?</b></summary>

It adds Unibrow’s hooks to
`~/.claude/settings.json` (or to the folder `CLAUDE_CONFIG_DIR` names) and
nothing else; the file as it was is saved beside it as
`settings.json.before-unibrow`. **Disconnect from Claude Code** removes
exactly those hooks. From a terminal: `unibrow connect`, `unibrow disconnect`;
`unibrow status` names the file it reads.

</details>

<details>
<summary><b>Can other plugins or mods get in the way?</b></summary>

Yes. Unibrow is one hook among
others: another plugin's or your own `PermissionRequest` hook runs at the same
time, and a *mod* (a plugin with JavaScript hooks that run inside Claude Code)
can approve, refuse or answer a tool call before any permission prompt, so
then no card appears, or a card may leave early. Mods are not sandboxed and
run with your permissions, so install only ones you trust. Details in
[SECURITY.md](SECURITY.md#other-hooks-plugins-and-mods).

</details>

## Troubleshooting

| Problem | Fix |
|---|---|
| Not sure what is wrong | `unibrow status` says what runs, what is connected and what to run next. |
| Nothing appears | Check the eyebrow is in the menu bar; if it isn’t, open Unibrow from Applications. Then restart the Claude Code session. |
| Menu says **Not connected to Claude Code** | Click **Connect Claude Code** in the menu, then start a new session. |
| Connect says the settings file could not be read | `~/.claude/settings.json` is not valid JSON, so Unibrow left it alone. Fix the file (Claude Code reports the same problem), then connect again. |
| The wrong window comes forward | Turn on **Exact Window Focus** in the menu. |
| Anything else | `unibrow logs` (or `unibrow logs --last 10m`) shows what the app is doing. [Open an issue](https://github.com/andriitk/unibrow/issues) with what you see. |

## Update and uninstall

**Update.** Unibrow looks for a new version once a day. When one is out, the
menu bar icon gets an orange dot and the menu shows **Update to 0.x.y ●**: a
click downloads it, checks it and restarts Unibrow. **Check for Updates…**
asks right away. To turn the daily check off:
`defaults write dev.andriitk.unibrow checksForUpdatesAutomatically -bool false`. Before
anything is replaced, the download must match its published checksum, be
signed by the same developer as the app you run and be accepted by macOS
(notarized); otherwise nothing changes.

From a terminal, `unibrow update` does the same: it checks, installs and, if
Unibrow was running, restarts it. Prefer it to `brew upgrade --cask unibrow`:
Homebrew runs the cask's uninstall step on an upgrade, which disconnects
Claude Code; after a Homebrew upgrade run `unibrow connect` again.

**Uninstall.** `unibrow uninstall` (or **Uninstall Unibrow…** in the menu)
removes everything Unibrow keeps: its hooks in Claude Code's settings, its
folder, its preferences, its login item, the `unibrow` link it finds in your
PATH, and the app (to the Trash). It asks first; `--yes` skips the question.
It keeps `settings.json.before-unibrow`, your copy of Claude Code's settings
from before Unibrow, and says so. If Homebrew installed it, finish with
`brew uninstall --cask unibrow`.

```sh
brew uninstall --cask unibrow          # removes the app and its hooks
brew uninstall --cask --zap unibrow    # also its folder and preferences
```

<details>
<summary><b>If you installed the Claude Code plugin</b></summary>

Unibrow used to come as a Claude Code plugin too (`cc-unibrow`). The plugin
is retired: a copy you have keeps working, but it gets no more updates, and
the app no longer needs it. To move over, in a shell:

```sh
claude plugin uninstall cc-unibrow@cc-unibrow
claude plugin marketplace remove cc-unibrow
```

Then quit and open Unibrow again, choose **Connect** in the menu and start a
new Claude Code session. Sessions that were already open keep the plugin until
they end, so restart them too: until then each of their prompts shows up
twice. The app the plugin installed stays where it is and
updates itself from the menu, as described above.

</details>

<details>
<summary><b>If you built from source</b></summary>

```sh
# update
curl -fsSL https://raw.githubusercontent.com/andriitk/unibrow/main/install.sh | sh

# uninstall the app and its data
curl -fsSL https://raw.githubusercontent.com/andriitk/unibrow/main/install.sh | sh -s -- --uninstall
```

</details>

## For developers

```sh
swift test          # unit and socket tests
make app            # build.noindex/Unibrow.app
make install        # build, install to ~/Applications and start
make demo           # five fake requests from three "sessions"
```

Swift 6 with strict concurrency, SwiftPM only (no Xcode project needed). The
design, the wire protocol and the safety guarantees are described in
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), including how another app can
reuse the notch views (the `UnibrowNotchUI` library) or start the whole app
and add to it (the `UnibrowApp` library). Contributions are welcome: see
[CONTRIBUTING.md](CONTRIBUTING.md).

## Roadmap

- Plan approval with a choice of permission mode
- Per-project ignore list

## License

[MIT](LICENSE) © 2026 Andrii Tkachuk

<sub>Unibrow is an independent app. It is not affiliated with, endorsed by or
sponsored by Anthropic. Claude and Claude Code are trademarks of Anthropic, PBC.</sub>
