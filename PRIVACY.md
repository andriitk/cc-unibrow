# Privacy policy

_Last updated: 2026-12-03_

Unibrow (the macOS app and the hooks it adds to Claude Code) is built to keep
everything on your Mac.

## What it collects

Nothing is collected by the author or any third party. There is no account,
no analytics, no telemetry and no crash reporting.

## What it processes, and where

- **Permission requests, questions and plans** that Claude Code sends to its
  hooks: the tool name and input (for example a command or a file diff), the
  session ID, the working directory, the git branch, and the last assistant
  message when a turn finishes. They go from the hook to the Unibrow app on the
  same Mac over a Unix socket that only your user can open.
  To tell when a request was answered somewhere else, the hook also passes
  the tool calls that ran or were refused (tool name, input and ID); for a
  batch of calls the hook drops their output first. The app only compares
  them with waiting requests and keeps nothing.
- **MCP server requests** (elicitations): the server name, its message, the
  form it asks you to fill in or the link it asks you to open, and the values
  you submit, which go back to Claude Code only. **Alerts**: the API error
  type and message when a turn fails, and the text of an "agent needs input"
  notification. None of it is logged or written to disk.
- **Impact lines** for risky shell commands: the hook looks up, on your Mac
  and read-only, the git remote (host and repository path only, never user
  names or tokens), branches, how many commits or changed files are involved,
  and how many items a folder to be removed holds. Only the resulting short
  lines go to the app with the request. **Subagents**: their IDs and types,
  to show how many are running. **Background work** when a turn ends: the
  list of the session's background tasks that Claude Code passes to the
  `Stop` hook (type, status, description and, for a shell, its command).
  The app only counts the running ones for the "update" line and keeps
  nothing else of it.
- **Process IDs and window titles**, used only to find and raise the window a
  session runs in. Window titles are read only if you turn on *Exact Window
  Focus* and grant Accessibility access.
- **Claude Code’s session history** (`~/.claude/projects/*/*.jsonl`), for
  the **Activity** grid in the menu. The app reads these files on this Mac
  and takes three numbers per day from them: prompts you typed, tool calls,
  sessions. No text of a prompt, a reply or a command is kept or shown.

## Retention

Requests live in the app’s memory until they are answered, or for at most one
hour. Running-subagent entries are dropped when the agent or session ends, or
after six hours without news from them. “Update” and “finished” notices are kept in memory for at most 30 minutes. Nothing
from your sessions is written to disk, except the Activity grid’s daily
numbers (below). Quitting the app clears everything else.

The Activity grid’s daily numbers are kept for up to three years in
`~/Library/Application Support/Unibrow/activity.json`, readable by you
only. To tell a line it already counted from a new one, the file also holds
a number derived from each counted line’s id for the last 60 days, nothing
of the line itself. Delete the file to start the count again.

The app stores only its own settings (macOS user defaults).

## Files it changes

When you choose **Connect** (or **Connect Claude Code** in the menu), the app
adds its hooks to `~/.claude/settings.json` and keeps a copy of the file as it
was (`settings.json.before-unibrow`). **Disconnect from Claude Code** removes
them. Nothing else outside its own folder
(`~/Library/Application Support/Unibrow`) is written.

## Network

The app makes one kind of request on its own: once a day it asks GitHub’s
public API for the latest release of this project, to show an orange dot when
a newer version is out. **Check for Updates…** in the menu asks the same right
away. Only when you choose **Install Update** or **Update to 0.x.y** is that
release downloaded from GitHub. None of these requests carries an identifier
or anything from your sessions; the app keeps only the time of the last
answer, in its settings. To turn the daily check off:
`defaults write dev.andriitk.unibrow checksForUpdatesAutomatically -bool false`.
GitHub may log these requests and downloads under
[GitHub’s privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement).

## This website

The project’s website, [getunibrow.app](https://getunibrow.app), is separate
from the app: nothing the app does reaches it. The site is served by GitHub
Pages and counts visits with Cloudflare Web Analytics. A script from
Cloudflare reports each page view: the page, where the visitor came from, the
browser and device type, the country and how fast the page loaded. Cloudflare
says it sets no cookies, stores nothing in the browser and does not
fingerprint visitors; see
[Cloudflare’s privacy policy](https://www.cloudflare.com/privacypolicy/). The
author sees totals only. A content blocker that stops the script changes
nothing on the site.

## Contact

[GitHub Issues](https://github.com/andriitk/unibrow/issues), or a
[private security advisory](https://github.com/andriitk/unibrow/security/advisories/new)
for anything sensitive.
