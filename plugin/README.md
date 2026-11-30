# Unibrow for Claude Code

> [!IMPORTANT]
> **This plugin is retired.** Unibrow now connects to Claude Code by itself:
> install the app with `brew install --cask andriitk/unibrow/unibrow`, open it
> and choose **Connect**. A copy of the plugin you already have keeps working
> but gets no more updates. To move over, see
> [If you installed the Claude Code plugin](https://github.com/andriitk/unibrow#update-and-uninstall).

Approve Claude Code from your MacBook notch. Every permission prompt, question,
plan, update and “finished” notice from all your Claude Code sessions shows up in one
list that grows out of the notch. Answer there, or in the terminal as usual.

This plugin is the Claude Code side of [Unibrow](https://github.com/andriitk/unibrow),
a small open-source macOS app. Full documentation, screenshots and a demo video
are in the [main README](https://github.com/andriitk/unibrow#readme).

## Install

The plugin is one of two ways to set Unibrow up. The other needs no plugin:
`brew install --cask andriitk/unibrow/unibrow`, then **Connect** in the app
(see the main README). Use one of them, not both.

In Claude Code:

```
/plugin install cc-unibrow --marketplace andriitk/unibrow
```

The next session that starts installs the app (see below). Restart sessions
that were already open.

## Requirements

- macOS 14 Sonoma or later
- Claude Code running on that Mac (any terminal, or the terminal inside an IDE)

The plugin works only through Claude Code hooks. In claude.ai chat and Cowork
it has no effect.

## What the plugin does

Everything below is in this folder as plain shell scripts and JSON; nothing
is minified or compiled.

**Hooks** (`hooks/hooks.json`). Each hook runs `scripts/unibrow-hook`:

| Hook | What happens |
|---|---|
| `PermissionRequest` | Sends the request to the Unibrow app and waits for your answer in the notch. If the app is not running, is paused or anything fails, the hook prints nothing and Claude Code asks in the terminal as usual. Unibrow never answers on its own. |
| `Elicitation` | An MCP server asks for input (a form or a link to open). Sends it to the app and waits up to 110 seconds for your answer in the notch (Claude Code shows no dialog meanwhile); after that, without the app, or on any failure, prints nothing and Claude Code shows its own dialog. |
| `StopFailure`, `Notification` (`agent_needs_input` only) | Tells the app that a turn stopped on an API error or that a background agent needs input, so it can show an alert. These run in the background. |
| `PostToolUse`, `PostToolUseFailure`, `PostToolBatch`, `PermissionDenied`, `UserPromptSubmit`, `Stop`, `SessionEnd` | Tells the app that a request was answered elsewhere or that a turn ended, so it can remove the card or show a notice: an “update” while background agents or tasks still run, otherwise “finished”. These run in the background. |
| `SubagentStart`, `SubagentStop` | Tells the app that a subagent started or finished (its ID and type). The app counts the subagents running in each session and shows the count as a small “2 agents” chip on that session’s rows. These run in the background. |
| `SessionStart` | If the app is missing, starts the one-time install below. If the installed app is older than this plugin, starts the same process as an update. Otherwise does nothing. Also does nothing while a compatible host app provides the socket instead of Unibrow (below). |

Without the app, `scripts/unibrow-hook` reads the hook input to the end and
exits with no output, so Claude Code treats it as "no decision" and asks as
usual.

**Where data goes.** Hook data is sent only to the Unibrow app on the same Mac,
through a Unix socket in `~/Library/Application Support/cc-unibrow/` that only
your user can open. Nothing is sent to any server. The app keeps requests in
memory only (at most one hour) and writes no conversation data to disk. See the
[privacy policy](https://github.com/andriitk/unibrow/blob/main/PRIVACY.md).

## App install and updates

The notch is drawn by a native app, which a plugin can’t contain. When a
session starts without the app, or with an app older than this plugin,
`scripts/unibrow-bootstrap` runs once in the background:

1. Downloads `Unibrow.zip` and `Unibrow.zip.sha256` for exactly this plugin’s
   version from this project’s
   [GitHub Releases](https://github.com/andriitk/unibrow/releases)
   (`https://github.com/andriitk/unibrow/releases/download/v<version>/`).
   These files are built from this repository’s source by a public GitHub
   Actions workflow.
2. Checks the SHA-256 checksum, the app’s code signature, its bundle ID and
   its version. On any mismatch nothing is installed.
3. **Install:** copies `Unibrow.app` to `~/Applications` (never over an
   existing copy) and starts it.
   **Update:** only replaces a `Unibrow.app` with the bundle ID
   `dev.andriitk.unibrow` and a lower version, never downgrades. If that app
   is running, it is quit first (prompts waiting in the notch fall back to the
   terminal) and started again afterwards. If the copy fails, the old app is
   put back. After an update it clears Unibrow’s own Accessibility permission
   (`tccutil reset Accessibility dev.andriitk.unibrow`), because macOS ties
   that permission to the old build; turn **Exact Window Focus** on again in
   the menu if you use it. No other app’s permissions are touched.

**Compatible host apps.** Another app can serve the same socket in place of
`Unibrow.app`. It says so by writing
`~/Library/Application Support/cc-unibrow/host.json` with its path and bundle
ID. While that app is installed with that bundle ID, the plugin does not
install, update or start `Unibrow.app`. Once that app is removed, the file no
longer counts and the steps above resume at the next session.

It logs to `~/Library/Logs/cc-unibrow-bootstrap.log`. If it fails, for example
offline, Claude Code says so once and it retries after an hour.

To skip automatic updates, set `UNIBROW_NO_AUTO_UPDATE=1`. To skip the
automatic install and updates, set `UNIBROW_NO_AUTO_INSTALL=1` and install the
app yourself, for example from source, as described under
[Install](https://github.com/andriitk/unibrow#install) in the main README.

## Files the plugin writes

- `~/Applications/Unibrow.app` (the app; replaced only by a newer release)
- `~/Library/Application Support/cc-unibrow/` (socket, a link to the relay, install lock)
- `~/Library/Logs/cc-unibrow-bootstrap.log` (install log)

To remove them all, see
[Update and uninstall](https://github.com/andriitk/unibrow#update-and-uninstall)
in the main README.

## Support

Questions and bugs: [GitHub Issues](https://github.com/andriitk/unibrow/issues).
Security reports: [private advisory](https://github.com/andriitk/unibrow/security/advisories/new).

MIT licensed. Unofficial community project, not affiliated with or endorsed by
Anthropic.
