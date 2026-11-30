<div align="center">

<img src="docs/icon.png" width="128" alt="Unibrow icon">

# Unibrow

### Approve Claude Code from your MacBook notch.

Every permission prompt, question, update and “done” from all your Claude Code sessions,
in one list that grows out of the notch. Hover, read, click. Never switch windows.

[![Release](https://img.shields.io/github/v/release/andriitk/unibrow?label=release&color=F28C28)](https://github.com/andriitk/unibrow/releases/latest)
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

With [Homebrew](https://brew.sh):

```sh
brew install --cask andriitk/unibrow/unibrow
```

Open Unibrow once and choose **Connect**. From then on, prompts from every new
Claude Code session show up in the notch.

> [!NOTE]
> Connecting adds Unibrow’s hooks to `~/.claude/settings.json`; your other
> settings stay as they are and a copy of the file is saved first.
> **Disconnect from Claude Code** in the menu takes them out again, and so does
> `brew uninstall --cask unibrow`.

**Requirements:** macOS 14 Sonoma or later and [Claude Code](https://code.claude.com).
Works on MacBooks with a notch, with a Dynamic Island (the island floats as a pill
under the top edge) and without either, and on external displays.

<details>
<summary><b>Or as a Claude Code plugin</b></summary>

In Claude Code, run:

```
/plugin install unibrow --marketplace andriitk/unibrow
```

The next time a session starts, the plugin downloads the Unibrow app, checks
it and starts it. In a few seconds the eyebrow appears in the menu bar, and
prompts start showing up in the notch. With the plugin installed, there is
nothing to connect.

**What happens on first start**

1. The plugin sees that the Unibrow app is not installed and says so in
   Claude Code.
2. In the background, it downloads `Unibrow.zip` of exactly the plugin’s
   version from this repository’s
   [GitHub Releases](https://github.com/andriitk/unibrow/releases), checks
   its SHA-256 checksum and code signature, installs it to `~/Applications`
   and starts it. Claude Code never waits for this.
3. If anything fails (say, you are offline), nothing is installed; Claude Code
   tells you once and works as usual. The log is in
   `~/Library/Logs/unibrow-bootstrap.log`.

Prefer to install the app yourself? Set `UNIBROW_NO_AUTO_INSTALL=1` and use
another way below.

No SSH key for GitHub on this Mac? Start Claude Code with
`CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1` for the install, so it fetches the plugin
over HTTPS.

</details>

<details>
<summary><b>Other ways to install</b></summary>

**Build from source with one command.** Installs both the app and the plugin;
needs Apple’s Command Line Tools (`xcode-select --install`):

```sh
curl -fsSL https://raw.githubusercontent.com/andriitk/unibrow/main/install.sh | sh
```

**From a shell instead of a session:**

```sh
claude plugin install unibrow --marketplace andriitk/unibrow
```

**Manually** (a build from source draws the Claude Code glyph in the notch;
the drawings in the released app are licensed and not part of this
repository):

```sh
git clone https://github.com/andriitk/unibrow.git
cd unibrow
make install                       # build and start Unibrow.app
claude plugin install unibrow --marketplace andriitk/unibrow
```

</details>

## How to use

### Reading the notch

The Claude Code glyph sits on the left of the notch whenever there is
something to show. The right side says what, and when several things are
true at once the first one in this table wins:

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
straight there. While subagents run in that session, a small **2 agents**
label shows how many (hover for their types); it never opens the notch by
itself.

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

**Connect** covers every project of
your user. For single projects, skip Connect and install the plugin per
project instead: `claude plugin install unibrow@unibrow --scope project`.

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
exactly those hooks. From a script: `Unibrow connect`, `disconnect`, `status`
(the binary is `Unibrow.app/Contents/MacOS/Unibrow`).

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
| Nothing appears | Check the eyebrow is in the menu bar; if it isn’t, open Unibrow from Applications. Then restart the Claude Code session. |
| Menu says **Not connected to Claude Code** | Click **Connect Claude Code** in the menu, then start a new session. |
| Connect says the settings file could not be read | `~/.claude/settings.json` is not valid JSON, so Unibrow left it alone. Fix the file (Claude Code reports the same problem), then connect again. |
| Plugin install: Claude Code says the app could not be installed | See `~/Library/Logs/unibrow-bootstrap.log`, or install with Homebrew. |
| The wrong window comes forward | Turn on **Exact Window Focus** in the menu. |
| Anything else | `log stream --predicate 'subsystem == "dev.andriitk.unibrow"'` shows what the app is doing. [Open an issue](https://github.com/andriitk/unibrow/issues) with what you see. |

## Update and uninstall

**Update.** Unibrow looks for a new version once a day. When one is out, the
menu bar icon gets an orange dot and the menu shows **Update to 0.x.y ●**: a
click downloads it, checks it and restarts Unibrow. **Check for Updates…**
asks right away. To turn the daily check off:
`defaults write dev.andriitk.unibrow checksForUpdatesAutomatically -bool false`. Before
anything is replaced, the download must match its published checksum, be
signed by the same developer as the app you run and be accepted by macOS
(notarized); otherwise nothing changes. `brew upgrade --cask unibrow` does the
same from a shell.

**Uninstall.**

```sh
brew uninstall --cask unibrow          # removes the app and its hooks
brew uninstall --cask --zap unibrow    # also its settings
```

Without Homebrew: choose **Disconnect from Claude Code** in the menu, quit
Unibrow and move it to the Trash.

<details>
<summary><b>If you installed the plugin</b></summary>

**Installed before 0.4.7?** The plugin was called `cc-unibrow` then. It keeps
working, but it gets no updates under that name. Move to the new name once:

```sh
claude plugin uninstall cc-unibrow@cc-unibrow
claude plugin marketplace remove cc-unibrow
claude plugin install unibrow --marketplace andriitk/unibrow
```

Remove `cc-unibrow` from `extraKnownMarketplaces` in `~/.claude/settings.json`
if it is still there. The app moves its folder from
`~/Library/Application Support/cc-unibrow` to `…/Unibrow` by itself and leaves
a link under the old name.

**Updates.** Claude Code doesn't auto-update third-party plugins by default.
Turn it on once by adding `"autoUpdate": true` to the `unibrow` entry that
the install wrote to `~/.claude/settings.json`:

```json
"extraKnownMarketplaces": {
  "unibrow": {
    "source": { "source": "github", "repo": "andriitk/unibrow" },
    "autoUpdate": true
  }
}
```

(If `/plugin` → **Marketplaces** → `unibrow` shows **Enable auto-update**,
that does the same.)

**When an update arrives.** Auto-update is not instant. Claude Code checks
only in an interactive session, at a random moment up to ten minutes after
your first message, and the session keeps the plugin it started with. So a
new release usually reaches you over one or two restarts:

1. In session A, Claude Code downloads the new plugin in the background and
   prints `Plugin updated: unibrow · Run /reload-plugins to apply`.
2. Run `/reload-plugins` or start a new session. The new plugin loads, and
   at the next session start it updates the app.

**Update now.** Run `/plugin` → **Marketplaces** → `unibrow` →
**Update marketplace** (or `claude plugin update unibrow@unibrow` in
a shell), then `/reload-plugins` or start a new session. Note that
`claude plugin marketplace update` alone only refreshes the listing and
leaves the installed plugin as it is. The menu shows which app version is
running.

**The app follows the plugin.** When a session starts and the installed app
is older than the plugin, the plugin downloads the matching release, checks it like the first install,
quits the old app and starts the new one. Set `UNIBROW_NO_AUTO_UPDATE=1` to
keep the app as it is. After an app update, turn **Exact Window Focus** on
again in the menu if you use it: macOS ties the permission to each build, so
the update clears Unibrow’s old entry instead of leaving a switch that looks
on but does nothing.

```sh
# update an app you built from source
curl -fsSL https://raw.githubusercontent.com/andriitk/unibrow/main/install.sh | sh

# uninstall the app, its data and the plugin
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
reuse the notch views (the `UnibrowNotchUI` library). Contributions are welcome: see
[CONTRIBUTING.md](CONTRIBUTING.md).

## Roadmap

- Plan approval with a choice of permission mode
- Per-project ignore list

## Credits

A notch companion for Claude Code was first popularised by
[claude-island / Vibe Notch](https://github.com/farouqaldori/vibe-notch) and
[Coucou](https://github.com/Louis-CFM/coucou). Unibrow is an independent
implementation focused on many concurrent sessions.

## License

[MIT](LICENSE) © 2026 Andrii Tkachuk

<sub>Unofficial community project, not affiliated with or endorsed by Anthropic.
“Claude” and “Claude Code” are trademarks of Anthropic. The pixel glyph in the
notch is Claude Code's mark; it marks what comes from your Claude Code
sessions.</sub>
