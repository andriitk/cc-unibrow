# Architecture

Unibrow has three parts: the **hooks** the app writes into Claude Code's
settings, a tiny **relay** that each hook runs, and the **app** that draws the
notch.

```
 Claude Code session ──PermissionRequest──▶ unibrow-hook ──┐
 Claude Code session ──Elicitation────────▶ unibrow-hook ──┤  Unix socket
 Claude Code session ──PostToolUse/Stop…──▶ unibrow-hook ──┤  ~/Library/Application Support/Unibrow/unibrow.sock
                                                            ▼
                                              Unibrow.app (notch + menu bar)
```

## Components

| Path | Role |
|---|---|
| `Sources/UnibrowHook` | `unibrow-hook`, the relay. Reads the hook JSON from stdin, adds session details (git branch, repository root, process ancestry, and for a risky Bash request an impact note), sends it to the app, and for a permission request waits for the decision and prints it in Claude Code's format. |
| `Sources/UnibrowCore` | Everything worth testing, with no UI: wire protocol, hook payloads and output, the pending-request queue, update and finished notices (with the background work a `Stop` reports), running subagents, tool summaries, risky-command recognition and impact notes, questions, window-title matching, git and process lookups. |
| `Sources/UnibrowNotchUI` | The notch's SwiftUI views: the island, request cards, question and MCP forms, alerts, update and finished notices, Unibrow's mark. A library with no app code: it reads and acts only through `NotchHost` (below). |
| `Sources/UnibrowApp` | The app as a library: socket server, `NotchInbox` (every way a request or notice ends), `AppModel` (the `NotchHost`), notch panel, menu bar, window focus, connecting to Claude Code (`ClaudeHooks`), the relay link (`HookLinker`), and the `AppExtension` seam (below). |
| `Sources/Unibrow` | The executable: starts `UnibrowApp` with no extension and its drawings (`Art`). |
| `install.sh`, `scripts/` | Build-from-source installer, app bundling, the Homebrew cask generator, demo requests. |

## Hooks

| Event | Mode | Used for |
|---|---|---|
| `PermissionRequest` | blocking, 1 h timeout | The cards: tool permissions, `AskUserQuestion`, `ExitPlanMode`. |
| `Elicitation` | blocking, 120 s timeout | MCP server requests: a form or a URL to open (below). The relay gives up after 110 s. |
| `StopFailure` | async | The turn ended on an API error: drop the main agent's cards, show an alert. |
| `Notification` (matcher `agent_needs_input`) | async | A background agent waits for input: show an alert. |
| `PostToolUse`, `PostToolUseFailure`, `PermissionDenied` | async | A request was answered elsewhere and its tool finished, failed or was denied by auto mode: drop its card (below). |
| `PostToolBatch` | async | Every tool call of the agent's last response resolved: drop the cards of those calls, including one refused in the terminal with feedback (below). The relay drops the calls' `tool_response` before sending. |
| `UserPromptSubmit`, `SessionEnd` | async | The session moved on: drop its cards, alert and “finished” notice. `UserPromptSubmit` drops only the main agent's cards: a background subagent may still wait, and Claude Code fires this event by itself when another background subagent finishes. |
| `Stop` | async | The turn ended: drop the main agent's leftover cards (a background subagent's request outlives the turn), show an “update” notice while background work still runs, else a “finished” one (below). |
| `SubagentStart`, `SubagentStop` | async | Passed through with `agent_id` and `agent_type` (wire version 2). Counts running subagents per session (below). `SubagentStop` drops the cards that subagent left. |

## Connecting to Claude Code

The app brings its own hooks. **Connect** (the first-launch offer, the menu,
or `unibrow connect`) adds the events above as entries of the user settings,
`~/.claude/settings.json` or the folder `CLAUDE_CONFIG_DIR` names. Each entry
runs the relay through its stable link,
`~/Library/Application Support/Unibrow/bin/unibrow-hook`, which the app
points at the relay inside its bundle on every launch (`HookLinker`), so the
app can live anywhere. When the link is gone the entry reads its input to the
end and exits 0, so entries left behind by a removed app never break a
session.

`HookSettings` (UnibrowCore) is the pure transform and the only list of the
hooks (a test pins it): it recognises its own entries by the relay path, so
connecting twice changes nothing and disconnecting removes exactly them.
`ClaudeHooks` does the file work: only a file that
parses is rewritten, and only when its JSON changes; the first rewrite keeps
a copy (`settings.json.before-unibrow`); the copy and the new file are created
with the original's permissions and renamed into place; a symlinked file stays
a symlink. No function that names the file has a default argument: only the
app passes the real path.

**Without Claude Code.** At launch, and again when the menu opens while the
answer was "not found" or unknown, the app looks for the `claude` command
(`ClaudePlugin.status`, off the main thread, no timer). `ClaudeSetup` (pure,
tested) decides what follows: with Claude Code, the Connect offer, once; without
it, nothing is written (no settings file, no folder), Connect is not offered,
and a note and two disabled menu lines say that Claude Code was not found.
Hooks that are already connected are left alone whatever the check says.
The menu's lines follow the check at every launch, so they stay for as long
as Claude Code is missing; only the note is shown once. `unibrow connect`
follows the same rule (`ClaudeSetup.mayConnect`): it writes nothing, says so
and exits with 4 (1 is a failed write, 3 is `status` answering "not
connected"). `disconnect` never looks for Claude Code, so Homebrew's
uninstall is unaffected.

## Self-update

Once a day (`UpdateCheck.isAutomaticCheckDue`, the last answer's time in
the app's settings) and on **Check for Updates…** the app asks GitHub's API
for the latest release. A newer one shows as an orange dot on the menu bar
glyph and as **Update to <version>** in the menu. **Update to …** and the
check's **Install Update** (`AppUpdater`, or `unibrow update`) download `Unibrow.zip` and its
`.sha256` from addresses built from the version, and replaces the running
bundle only if the checksum matches, the bundle ID and version are the
announced ones, the code meets a Developer ID requirement for the team that
signed the running app, and `spctl` accepts it. Then it starts the new app
and quits. A copy without a Developer ID signature refuses to update itself.
What the user sees is a state machine, `UpdateFlow` (pure, tested): the offer,
the progress (Download, Check, Restart) and a failure with **Try Again** are
one dialog that changes in place. Only a copy that cannot replace itself (not
a signed release, or `installsUpdates == false`) is pointed at the releases
page, with the reason.
The Homebrew cask declares `auto_updates true` for this reason.

## Releases

Releases come from `main`. Merging a pull request that changes `VERSION` runs
the tagging workflow: it checks that `VERSION` has a `CHANGELOG.md` section,
tests, builds the universal app as a check and tags the merge commit
`v<VERSION>`. The released app is built from that tag, signed, notarized and
published by the maintainer's release pipeline, outside this repository
([RELEASING.md](RELEASING.md)). CI runs the same version check on every pull
request.

## Wire protocol

One connection per hook invocation over a Unix stream socket; newline-delimited
compact JSON (compact JSON never contains a raw newline).

```
hook ──HookMessage──────▶ app      every event
hook ◀──DecisionMessage── app      PermissionRequest, Elicitation
```

`HookMessage` carries the raw hook payload untouched, so fields Claude Code adds
later survive (including `agent_id` and `agent_type`, set when a hook fires
inside a subagent), plus `branch`, `projectRoot` and `ancestorPIDs` gathered
by the relay, and for a risky Bash `PermissionRequest` an optional `impact`
(`{"lines": ["…"]}`, at most three lines, see [Impact notes](#impact-notes)). `DecisionMessage` is one of `allow`, `allowAlways` (forwards Claude Code's
own `permission_suggestions` as `updatedPermissions`), `allowWithInput` (question
answers), `deny` (with `interrupt`: a card's **Deny** always sets it, so
Claude stops the turn as after a refusal in the terminal, while rejecting a plan
never does; `Decision.deny(_:)`), `elicitation` (`action` accept, decline
or cancel, with `content` for a form) and `passthrough`. The relay prints a
decision only for the event it belongs to; anything else prints nothing. For
an `Elicitation` the relay also sends `propertyOrder`, the form's property
names read from the raw input, because decoded JSON objects lose their order.

### Versions

Every message carries `version`, the sender's wire version
(`WireProtocol.version`). The relay sends the current one.

| Version | Changes |
|---|---|
| 1 | The original protocol: `HookMessage` (`version`, `event`, `payload`, optional `branch`, `projectRoot`, `ancestorPIDs`, `propertyOrder`) and `DecisionMessage` (`version`, `decision`). Events `PermissionRequest`, `Elicitation`, `PostToolUse`, `PostToolUseFailure`, `PermissionDenied`, `UserPromptSubmit`, `Stop`, `SessionEnd`, `StopFailure`, `Notification`. |
| 2 | Adds the events `SubagentStart` and `SubagentStop`. The message shape is unchanged. Later, still version 2: the optional `HookMessage.impact`, and the event `PostToolBatch` (a hint only: an app that does not know it drops the message, which changes nothing). |

A message without `version` is read as version 1. The app accepts versions 1
to its own (`WireProtocol.supportedVersions`) and closes the connection on
anything else or on an event it does not know, so the relay prints nothing
and Claude Code asks in the terminal. Bump the version when a message can
carry something an older reader would not understand; new optional fields
that an older reader may safely ignore do not need a bump. `impact` is such a
field: `JSONDecoder` ignores keys a reader does not know, so an older app
shows the card without it, and a newer app decodes it with `try?`,
so a malformed note drops the note, never the request.

## Requests decided elsewhere

The terminal shows its own prompt while a card waits, and auto mode's
classifier or another hook may decide first. Claude Code does **not** end
Unibrow's `PermissionRequest` hook when that happens: in 2.1.317 the hooks run
in the background with the turn's abort signal, and the prompt's answer does
not cancel them, so the status line keeps "running PermissionRequest hook"
while the tool runs. The hook ends only when the turn is interrupted (Esc, a
refusal without feedback), at its timeout, or when the relay gets an answer.
So the app learns about a decision made elsewhere from later hook events:

| Decided | First event that proves it | Card goes |
|---|---|---|
| Allowed in the terminal, by auto mode or by another hook | `PostToolUse` / `PostToolUseFailure` when the tool ends | when the tool ends |
| Denied by auto mode | `PermissionDenied` | at once |
| Refused in the terminal without feedback, Esc | the turn is interrupted, the hook ends (EOF) | at once |
| Refused in the terminal with feedback | `PostToolBatch` (the call resolved; no `PostToolUse`) | at once |
| `AskUserQuestion` answered, `ExitPlanMode` decided in the terminal | `PostToolUse` (both end at once) | at once |
| Anything, turn over | `Stop`, `StopFailure`, `UserPromptSubmit`, `SessionEnd` | at once |

No hook fires between a decision and the end of the tool (`PreToolUse` runs
before the permission check, and there is no "permission decided" event), so
a long command approved in the terminal keeps its card until it finishes.
The transcript is no help either: Claude Code writes the call's result, with
how its permission was decided, only when the tool ends. Unibrow does not
read the transcript or other processes to guess sooner.

Matching. `PermissionRequest` carries no `tool_use_id` ("receive `tool_name`
and `tool_input` fields like PreToolUse hooks, but without `tool_use_id`",
hooks reference), so a later event's call is matched to the oldest request
of the same session **and the same agent** (`agent_id`, absent for the main
conversation) with the same tool and the same input
(`PendingRequest.isSameCall`). Two exceptions, because the input changes
between the prompt and the run: for `AskUserQuestion` only `questions` is
compared (the answers are added to the input), and `ExitPlanMode` matches by
tool (Claude Code injects the plan before hooks see it, the user may edit it,
and `PostToolBatch` reports the model's input without it). Each matched
`tool_use_id` is remembered (the last 256), so a call reported twice, by
`PostToolUse` and by `PostToolBatch`, never drops a second, identical card.
One narrow case remains: if a card was answered in the notch and Claude
retries the identical call in its next response, a `PostToolBatch` delayed
past that new request could drop the new card; the terminal prompt is still
there, so nothing is decided by it.

`scripts/hook-timing.sh` logs when each event fires (no inputs or outputs,
only tool names, IDs and input hashes) for one session started with
`claude --settings`, to check these rules against a new Claude Code version.

## Impact notes

For a `PermissionRequest` of `Bash`, the relay asks `CommandImpact` for a
short note before it sends the request. Everything is in the core:

- `ShellWords` reads the command into simple commands and words (quotes,
  escapes, `~` and `$HOME`, chains with `&&`, `||`, `;`, `|`, `&`, newlines,
  redirections dropped). It gives up on subshells, groups, here documents,
  process substitution and control keywords, and marks a word that the shell
  would change (another variable, `$(…)`, a glob) as not literal.
- `RiskyCommand.recognize` follows `cd`, `git -C`, `NAME=value` prefixes,
  `export`, and `sudo`/`env`/`command`/`nohup`/`time`/`exec` without options,
  and recognises force pushes, `reset --hard`, `checkout`/`restore` of paths,
  `clean -f`, `rm -r` (options only before the first operand, since BSD and
  GNU `rm` differ after it) and `gh pr create|merge`, `repo delete|archive`,
  `release create|delete`, `api -X DELETE`. Anything it is not sure about is
  not recognised: no note is better than a wrong one.
- A `cd`/`pushd` moves later commands only when `&&` follows it, it is not
  in a pipeline and no `||` before it in its list could skip it, and only
  until that `&&` chain ends (`cd x && rm a; rm b`: `b` runs whether or not
  `cd` worked, so its folder is unknown). Otherwise the folder is unknown and
  relative targets get no note. `popd` and `pushd` alone make it unknown, and
  so does a `cd` behind `env`, `sudo`, `nohup`, `exec` or `time` (an
  external `cd` does not move the shell; `command`, `builtin` and
  `NAME=value` prefixes keep it a builtin). A
  conditional, piped or background `export` (or an `unset`) of `GH_TOKEN`,
  `GITHUB_TOKEN` or `GH_REPO` makes `gh` lines skip.
- `CommandImpact.note` looks things up through `ImpactProbe` (injectable;
  `live` runs the `git` on `PATH` with `GIT_OPTIONAL_LOCKS=0`,
  `-c core.fsmonitor=false`, `-c core.hooksPath=/dev/null`, and uses `lstat`,
  `realpath` and a `readdir` walk that opens folders with `O_NOFOLLOW`). The
  relay runs before the user approves, so no lookup may start a program the
  config names or touch the network. Every call gets
  `-c protocol.allow=never` and `GIT_NO_LAZY_FETCH=1`. The first call in a
  repository is `git config --list --show-scope --includes -z`
  (`RepositoryGitConfig`): a partial clone (`extensions.partialClone`, a
  `remote.*.promisor` not false) gets no further git call, since an older
  git could fetch missing objects; and every filter driver with a `clean`,
  `smudge` or `process` command in any scope is switched off for
  `git status` (`-c filter.<name>.clean= … .required=false`), the only call
  that could run one. `status` also gets `--ignore-submodules=all`. The whole note has a 300 ms
  budget (`CommandImpact.budget`): a `git` still running at the deadline is
  terminated and its fact left out; counting stops at the deadline or at
  10,000 items and says `10,000+`. Commits that would be overwritten come
  from local remote-tracking refs only (`rev-list --count
  <local>..refs/remotes/<remote>/<branch>`), so the line says "as of last
  fetch". A remote URL keeps only host and path (`RemoteURL`).
- `ImpactNote` escapes and caps every line (3 lines, 160 characters each; a
  long path is shortened in the middle first), both when the relay builds it
  and when the app decodes it.

The note is information only. It is not part of `ToolSummary.Review`, never
enables or disables Allow, and is not computed for any other event or tool.
The card shows it under an "Impact" label.

## Running subagents

`RunningSubagents` keeps, per session, the agents that sent `SubagentStart`
and no `SubagentStop` (keyed by `agent_id`; a repeated start, as for a resumed
agent or a teammate taking a new message, is the same agent). Claude Code
starts subagents in the background by default, they "run concurrently while
you continue working", and their results arrive "in a later turn"
([subagents](https://code.claude.com/docs/en/sub-agents)). So a plain `Stop`
or a new prompt does not clear them. What does: `SubagentStop`; `SessionEnd`;
a `Stop`/`StopFailure` whose `background_tasks` (the session's in-flight
tasks, per the hooks reference) lists fewer `subagent`/`teammate` tasks than
are tracked, which drops the oldest extra entries; and six hours without any
event from the agent (`maxAge`, a net for a missed stop). At most 64 agents
per session and 100 sessions. The app shows the count as a chip on the
session's alerts, updates and finished notices; it never peeks, plays a sound
or counts toward the pending number.

A request card shows who asks instead (`RunningSubagents.label(for:)`):
`subagent: <agent_type>`, and `subagent: <agent_type> #2` once more than one
subagent of that type has started in the session. The number is the place in
start order among that type, given at the first `SubagentStart` of an
`agent_id` and kept after the subagent stops, so it never changes while the
session lives (`SessionEnd` forgets it). A subagent that was never seen
starting gets its type alone. Numbers are kept for the last 256 subagents of
a session, 64 types and 100 sessions. Hooks give no name for a subagent:
`SubagentStart` and `PermissionRequest` carry only `agent_id` and
`agent_type` (Claude Code 2.1.334).

## MCP elicitations

An `Elicitation` hook waits in the same queue as permission requests
(`PendingRequest.elicitation`), so pausing, the 100-request cap, grouping by
project, the one-hour expiry and the connection-closed rule all apply.
`ElicitationRequest` turns the payload into one of three cards:

- **Form.** `ElicitationForm` accepts the MCP schema subset: a flat object of
  `string` (formats `email`, `uri`, `date`, `date-time`, `minLength`,
  `maxLength`), `number`/`integer` (`minimum`, `maximum`), `boolean`, single
  choice (`enum` with optional `enumNames`, or `oneOf` of `{const, title}`)
  and multiple choice (`array` of such `items`, `minItems`, `maxItems`), with
  `required`, `title`, `description` and `default`. Values are validated in
  the core; `content` holds only valid, non-empty values keyed by property
  name. Fields whose name, title or format look like a password or token are
  secure fields. Values are never logged.
- **URL.** `ElicitationLink` parses the URL once with `URLComponents`; the
  scheme, user info, host and the rest shown on the card, and the URL that
  opens, all come from that one parse, so a parser differential cannot show
  one host and open another (`https://good.com\@evil.com`). The host is
  highlighted; an international host is shown as punycode with its Unicode
  form flagged. The link opens only on a click, and only when it is `http` or
  `https`, has a host, no user info, no percent-encoded host, no `\`,
  whitespace, control or format characters, and the parsed URL is exactly
  the text sent (international host to punycode is the only rewrite allowed).
  Otherwise the card says why and offers the terminal. **Open** opens the
  browser and answers `accept`, since Claude Code does not open the URL itself
  once a hook accepted.
- **Unsupported** (another type, a nested or malformed schema, more than 25
  fields or 100 options, a URL request without a URL): the card offers
  **Answer in Terminal** (no output, so Claude Code shows its dialog) and
  Decline. Claude Code 2.1.296 already rejects schemas outside the MCP subset
  before hooks run, so in practice this is mostly the size limits.

Every server string shown (server name, message, titles, descriptions, option
titles, URL parts) is escaped with `ToolSummary`'s rules and capped. Values
sent back (property names, option `const`s, the URL opened) stay exact.

**Measured with Claude Code 2.1.296** (a stdio MCP server in an interactive
session): Claude Code runs the `Elicitation` hook *before* it shows its own
dialog and shows the dialog only if the hook prints nothing. So while a card
waits, the terminal shows "running Elicitation hook" and no dialog; this is
different from a permission request. Pressing Esc in the terminal interrupts
the turn but does not end the hook; the dialog then appears once the hook
returns. The `elicitation_response` notification carries only the server name
in its message text and no elicitation ID, so Unibrow does not use it to drop
cards. A card leaves the notch when it is answered, sent to the terminal, when
the hook ends (EOF), when the session moves on (`UserPromptSubmit`, `Stop`,
`StopFailure`, `SessionEnd`), or at its deadline. Elicitations from
`claude -p` never reach hooks (Claude Code cancels them).

Because the terminal has no dialog while a card waits, an elicitation waits
only briefly: the hook's `timeout` is 120 s (`HookEvent.elicitationHookTimeout`)
and the relay itself stops waiting after 110 s
(`HookEvent.elicitationAnswerSeconds`), prints nothing and exits 0, so Claude
Code shows its own dialog. Ending before the timeout keeps it a clean "no
decision" rather than a hook Claude Code had to cut off. The card shows a
countdown ("Moves to Terminal in 1:42", orange in the last 20 s), and the
socket closing at the deadline drops it; the app also drops it two seconds
after the deadline in case the relay did not. A test checks that the hook the app
writes and the constants agree. Permission requests keep the one-hour timeout: the
terminal shows its own prompt alongside the card.

## Updates and finished notices

Claude Code fires `Stop` at the end of every main-agent turn, also when the
turn ends while background agents or background shells it started keep
running; their results wake the session for a follow-up turn later. So a
`Stop` alone does not mean the session is done.

`FinishedSession(stopPayload:)` decides from the `Stop` payload alone:
`background_tasks` lists the session's in-flight tasks (per Claude Code's
hooks reference: `id`, `type`, `status`, `description`, and per type
`command`, `agent_type`…). `BackgroundWork` counts the entries whose
`status` is not an ended one (`completed`, `failed`, `killed`, `stopped`,
`cancelled`/`canceled`, `error`, compared case-insensitively; a missing or unknown status counts as running):
`subagent` and `teammate` as agents, every other type (`shell`, `monitor`,
`workflow`, `MCP task`…) as background tasks. `session_crons` (scheduled
prompts) do not count: nothing runs until they fire.

- Something still runs: `kind` is `.update(BackgroundWork)`, shown under
  **Updates** in calm blue with a plain line, "Claude Code replied · 2 agents
  still working" / "1 background task still running".
- Nothing runs, or the payload has no `background_tasks` (an older Claude
  Code): `.finished`, as before.

No file is read and nothing polls, so the decision adds no delay. The
transcript is not read either: the payload is the documented source, and the
transcript format is not.

`FinishedSessions` keeps one notice per session, so the follow-up turn's
`Stop` with nothing running replaces the update with a finished notice (the
card moves to **Finished**). Both kinds share everything else: the hover
Open and dismiss, **Clear** (one button for both sections), expiry after 30
minutes, removal on `UserPromptSubmit`, a new request, `StopFailure` or
`SessionEnd`, the peek (not while the session's app is in front) and no
sound. **Show Finished Sessions** turns both off.

## Alerts

`SessionAlert` covers what needs the user without a request to answer:
`StopFailure` (the error type mapped to a readable title and a hint, the
escaped `error_details` and API error text behind **Details**) and
`agent_needs_input` notifications. One alert per session; a new one replaces
the old. It goes away when the user opens or dismisses it, when the session
moves on (`UserPromptSubmit`, `Stop`, `SessionEnd`, a new request; tool
activity also clears an "agent needs input" alert), or after 30 minutes.
Pause hides alerts like everything else. **Show Finished Sessions** does not
apply to them: a failed turn or a waiting agent is not a "done" FYI, it needs
the user. They play the request sound when sounds are on.

## Safety guarantees

**Fail open to the terminal, never closed.** If the app is not running, is
paused, crashes, or anything goes wrong, the relay exits 0 without output and
Claude Code shows its normal prompt. Unibrow can make a prompt easier to answer;
it can never make one disappear or approve anything on its own.

**A card leaves the list when its request is no longer waiting:**

1. the user answers in the notch;
2. Claude Code ends the hook: the socket reaches EOF. It does so when the turn
   is interrupted (Esc, or a refusal without feedback in the terminal), not
   when the prompt is allowed elsewhere (below);
3. a later hook event proves it was handled (tool ran, failed, was denied, the
   agent's batch of tool calls resolved, the turn ended, a new prompt was
   sent, the session ended);
4. the waiting relay notices its parent died and exits within a second;
5. after one hour, the hook timeout.

**Bounded resources.** At most 100 pending requests (the rest go to the
terminal) and 50 update or finished notices, which expire after 30 minutes. A card's data
lives only in that card. Large inputs are capped for display only; Claude Code
always receives the full input.

**Show what is hidden.** `ToolSummary.review` says whether the one-line
headline shows the whole input. If not (several lines, longer than fits, a
separate diff, file contents or plan, escaped characters, non-ASCII in a
command, or input fields the card has no place for), the card marks it and
offers "Show full …". Allow and Always stay enabled (owner's decision: no
forced extra click); `Review.allowsApproval` remains for callers that want to
gate. A Bash call's known settings are said in words (`ToolSummary.settings`):
`dangerouslyDisableSandbox` as "Runs outside the sandbox" and
`run_in_background` as "Runs in the background" on the collapsed card, `timeout`
as "Stops after 15 min" under the opened command; the detail stays the command
itself, wrapped, not JSON. Fields the card does not know (or a known one with
another type) turn the detail into the full input as JSON and are named on the
card, safety-relevant ones highlighted. A capped detail is flagged and points to the
terminal. Control characters (`\r`, ANSI escapes), bidi overrides,
default-ignorable and other invisible characters and non-ASCII spaces are
shown escaped, so text cannot hide or overwrite other text; MCP arguments
are shown as JSON values, so one value cannot pose as another field. Deny is
always available.

**Local and private.** Nothing from a session leaves the Mac; the only network
code is the daily update check and the download the user starts from the
menu (*Self-update* above). The socket lives in a `0700` directory
with mode `0600`, and the server checks the peer's UID. The app never reads
project files, so macOS never asks for access to Documents or Desktop; the relay,
which runs inside the user's terminal, reads the git branch instead, and the
read-only impact lookups run there too.

**Other hooks and mods.** Other `PermissionRequest` hooks run in parallel with
Unibrow's, and a mod can decide a tool call before any `PermissionRequest`
hook runs; see [SECURITY.md](../SECURITY.md#other-hooks-plugins-and-mods).

## Claude Code 2.1.299: hooks that fail closed

Claude Code 2.1.299 changed what happens when a hook fails. Its changelog:
"actions a plugin hook can block to be refused, not let through, when the
hook cannot be handed them or cannot hand back its answer; a tool that
already ran has its result withheld". This note is an
analysis made on 2.1.296; two changes followed from it (a hook without the
app reads its input to the end, and elicitations end before their hook
timeout).

**Why Unibrow's fail-open is not "let through".** When the app is absent,
paused or broken, the relay exits 0 with no output. For `PermissionRequest`
and `Elicitation` that is a documented, valid answer: "no decision, ask the
user". Claude Code then shows its own prompt or dialog. Unibrow never allows
anything by failing, so a fail-closed rule cannot turn a Unibrow failure into
an unwanted approval. The worst case is the opposite: something gets refused.

**What the change most likely covers.** The surrounding 2.1.299 entries are
about the worker that runs hooks written in JavaScript (mods, `next()`,
`.catch`). Unibrow
uses plain command hooks, whose contract in the hooks
reference is unchanged. If the rule also reaches command hooks, these are the
paths that could change from "ask in the terminal" to "refused":

- **Stdin not read** (fixed). A hook that exits without reading stdin can
  make Claude Code's write fail (EPIPE), which could count as "could not hand
  the hook its input" and refuse a permission request or elicitation. The
  hook command reads its input to the end (`cat >/dev/null`) whenever the
  relay link is missing, and the relay always reads it. `HookSettingsTests`
  runs the real command without the app and expects exit 0 and no output.
- **Timeout.** A timed-out hook "cannot hand back its answer": the request
  might be denied or declined instead of falling back to the terminal. An
  elicitation's relay now ends on its own at 110 s, before the 120 s hook
  timeout. A permission request still waits until Claude Code's one-hour
  timeout if nobody answers; there the terminal prompt is visible the whole
  time, so this needs an unanswered prompt for an hour.
- **Crash or kill.** A relay killed by a signal, or a hook command that
  cannot exec the relay (exit 126/127), is a failed hook rather than "no
  output".
- **Async hooks** (`PostToolUse`, `PostToolUseFailure`, `PermissionDenied`,
  `Stop`, `StopFailure`, `Notification`, `UserPromptSubmit`, `SessionEnd`)
  cannot block, so they should be unaffected. "A tool that already ran has
  its result withheld" applies to blocking `PostToolUse` hooks; Unibrow's is
  async. Worth confirming, because a withheld result would break sessions.

**What to test before moving to 2.1.299 or later** (with `claude --debug`
and the hook log):

1. App quit, hooks connected: a Bash permission prompt and an MCP elicitation
   still show the normal terminal prompt and dialog (not a denial), with and
   without the relay link present.
2. App paused: same.
3. A request answered in the terminal while its card waits (the hook keeps
   running until a later event drops the card, see [Requests decided
   elsewhere](#requests-decided-elsewhere)): the tool runs as answered; no
   extra denial.
4. Kill the waiting relay (`pkill -f unibrow-hook`): what Claude Code does
   now (prompt, or deny).
5. A short hook timeout (edit the hook's `timeout` in a test settings file):
   prompt or deny/decline after the timeout.
6. Tools still return their results with the async `PostToolUse` hooks on,
   including large outputs.
7. Allow, Always, Deny, question answers and elicitation Submit/Decline/
   Cancel/Open from the notch still reach Claude Code.

If 1 or 2 still end in a refusal, the stdin drain was not the cause: check
the debug log for what Claude Code reports. If 4 or 5 do, the terminal
fallback no longer covers a crashed or timed-out relay: say so in the docs (a
missing answer refuses), and consider giving the permission relay a deadline
just below its timeout, as the elicitation relay has.

## Finding the session's window

The relay sends its own process ancestry (hook → shell → `claude` → … → app),
collected with `sysctl` so root-owned links such as Terminal's `login` don't
break the chain. tmux servers are followed to their attached clients. The app
picks the first regular, Dock-visible process. To raise the right window it
tries, in order: Accessibility window titles (opt-in, any app), asking the
editor to open the repository root (VS Code family, JetBrains), and finally
activating the app.

## Notch UI library

`UnibrowCore` and `UnibrowNotchUI` are library products, so another app can
show the same notch by depending on this package (pin a commit or tag)
instead of copying the views. Unibrow.app uses them the same way.

The seam is one `@MainActor` protocol, `NotchHost`, which the host's
`@Observable` model adopts. It exposes state as core values (`queue`,
`alerts`, `finished`, `subagents`, `peek`, `showsWindowFocusHint`) and takes
the user's actions (`decide` with a `PermissionChoice`, `answer`,
`answerElicitation`, `openElicitationLink`, `sendToTerminal`,
`bringToFront`, `open`/`dismiss` for alerts and finished notices,
`clearFinished`, `dismissWindowFocusHint`). The views decide nothing about
what an action means: the decision sent to Claude Code, focus and stored
settings stay in the host. `hasContent` comes with the protocol.

Public surface, nothing else:

| Symbol | Role |
|---|---|
| `NotchHost`, `NotchPeek`, `PermissionChoice` | The seam above. |
| `NotchRootView(model:island:)` | The whole island. |
| `IslandState(notchSize:cutout:)` | UI state the panel and the view share: `isExpanded`, `islandFrame` (for hit-testing a click-through panel), `notchSize`, and `cutout` (`ScreenCutout`: `.notch` hangs from the top edge, `.island` floats as a pill `islandTopGap` under it; `ScreenCutout.classify` tells them apart by the gap's width-to-height ratio, since macOS names neither). |
| `EnvironmentValues.beginTyping`, `BeginTypingAction` | Lets a text field ask the panel for the keyboard. |
| `EnvironmentValues.notchArtwork`, `NotchArtwork`, `NotchArtwork.Slot` | The drawings on the notch's left side (below). |
| `NotchIndicator`, `NotchHost.indicator` | What the right wing shows (below). |
| `UnibrowMark` | Unibrow's drawing, its pixel mark. |

### Artwork and indicator

The left wing and every row (cards, alerts, updates, finished notices and
their peek rows) start with a drawing from `\.notchArtwork`. Unibrow's
default, `NotchArtwork.unibrowMark`, draws `UnibrowMark` everywhere:
14 × 8 cells, an orange (#FFB04A) brow over two white eyes, drawn as paths
(no image files), 1.5 pt per cell
(3 px on a Retina display). An embedding app sets its own `NotchArtwork`
(`wingWidth`, `rowWidth`, `draw`) to vary the drawing. `draw` gets a `Slot`
with the neutral data of that place, never art:

| Slot | Carries |
|---|---|
| `.wing(NotchIndicator, expanded:)` | The right wing's state; `expanded` while the list is open. |
| `.request(PendingRequest)` | The request: tool, question, plan approval, elicitation, session. |
| `.failure(SessionAlert)` | A failed turn: `kind` `.stopFailure(StopFailureKind, details:)`, session, branch. |
| `.needsInput(SessionAlert)` | A background agent waiting for input: its title and message. |
| `.update(FinishedSession)` | `kind` `.update(BackgroundWork)` (agent and task counts), summary, session. |
| `.finished(FinishedSession)` | A finished session: summary, session. |

`Slot(_ alert:)` and `Slot(_ notice:)` pick the slot of a row, so a host
that draws elsewhere (a phone, a widget) can map the same data the same way.

The right wing always shows `NotchHost.indicator`, by priority: `.failure`
(red **!**, never hidden by a count), `.waiting(count:)` (orange, requests
plus alerts), `.done` (green **✓**, at least one finished notice),
`.update` (calm blue, only updates left); `nil` when the island is empty.

The panel itself (`NotchPanel`, `NotchPanelController`, `NotchGeometry`),
the menu bar and everything that talks to the socket stay in the app: a
host brings its own. Inside the library, `CardKind` picks a request's card
and `CardActions` binds its buttons to the host; `UnibrowNotchUITests`
covers both.

## App library and extensions

`UnibrowApp` is a library product too:
`UnibrowLaunch.main(artwork:commandLine:extension:)` starts the whole app, or
runs one `unibrow` command and exits (below). The executable in this
repository passes its drawings and nothing else. A build that embeds the app
may pass an `AppExtension` (as a closure, made only when the app starts,
never for a command); it can change only what the protocol lists:

| Member | What it changes |
|---|---|
| `menuSection`, `perform(_:)` | The menu's first section (`MenuSection.comingSoon` without an extension), as plain `MenuEntry` values. |
| `decorate(glyph:)` | The menu bar glyph, drawn over the app's own. |
| `buildNote` | A line under the version in the menu. |
| `installsUpdates` | Whether the app may replace this copy with a newer release (the check and its dot stay; the dialog then points at the releases page). |
| `mirror` | A `NotchMirror` (below). |
| `start()`, `stop()`, `uninstall(_:)` | Lifecycle: quitting waits for `stop()`. Uninstall calls `uninstall(_:)` while the extension still runs and goes on only when it answers `removed`; `cancelled` ends it quietly, `failed` shows the problems. Its `UninstallRequest` says whether it may ask in a dialog (the menu) or not (`unibrow uninstall`, where a question becomes `failed` with what to do), and which of its own flags were passed. |

### The unibrow command

The app's executable is also the `unibrow` command (docs/CLI.md); the bundle
carries `Contents/Resources/bin/unibrow`, a launcher that runs it by its real
path, so a link in PATH keeps the bundle. `CommandLineArguments` decides
before anything starts: no word (or one the system added) starts the app;
`help`, `version`, a command, or a usage error (64). `Commands` runs one
command and returns its exit code; it prints only through `Console`
(UnibrowCore) and reaches everything outside the process through
`CommandContext`: the settings file, the app's folder, the bundle,
`AppControlSending` and `CommandSystem` (open, update, Trash, login item,
`log`), so `CommandsTests` runs every flow with fakes.

What only the running app can do (quit the way the menu does, the login item,
a complete uninstall) goes through `control.sock` in the app's folder
(`AppControl`, one JSON line each way, the peer's uid checked at both ends,
`UNIBROW_CONTROL_SOCKET` overrides the path). `AppControlServer` is opened
only by the copy that owns the hook socket; `AppControlHandler` answers with
the menu's own actions, so the terminal and the menu cannot differ.

`CommandLineExtension` is what another build adds to the command, as plain
values and closures: commands (`ExtraCommand`, listed or not), its part of
`status` (`ExtraStatus`), of `uninstall` (lines, flags, whether it needs the
app running) and of `logs`, and whether `update` may install.

A `NotchMirror` is told about every request (`opened`, with a `deliver`
closure) and how it ended without the mirror (`closed`, with a
`MirrorClose`), and about notices (`recorded`, `retired`, `retiredAll`). Its
answer counts only when it is first: `NotchInbox` takes a request off the
list in one place, so the notch, the hook going away, the tool ending and
the mirror can never all answer. Through `NotchMirrorEndpoint` the mirror may
show a request with no hook behind it (its answer comes back in `answered`),
withdraw it, dismiss a notice by its generation, or report that a session's
dialog was answered in its terminal (the hook is then dropped, never
answered). `UnibrowAppTests` covers the inbox and the mirror through a real
socket.

### Dialogs

Every window the app opens to say or ask something is a `UnibrowDialog`, shown
by `UnibrowDialogs.shared`. Both are public, so an extension's dialogs are the
same component as the app's. They live in `UnibrowApp`, not `UnibrowNotchUI`:
a dialog needs a window and the app's activation, and `UnibrowNotchUI` has no
app code.

```swift
let dialog = UnibrowDialog(
    mark: .asking,                      // .asking, .pleased, .working, .problem
    title: "Remove the old logs?",
    message: "They go to the Trash.",
    detail: "~/Library/Logs/Example",   // optional: a file, a path, a command
    code: nil,                          // optional: a short code, e.g. "493 027"
    footnote: nil,                      // optional: one line of small text
    primary: .init("Remove", emphasis: .destructive),   // or .init("Connect")
    secondary: "Cancel")

// From async code:
if await UnibrowDialogs.shared.present(dialog, id: "example.logs") == .primary { … }
// From a menu action:
UnibrowDialogs.shared.show(dialog, id: "example.logs") { choice in … }
// Work in progress: no buttons, changed as the work goes on.
UnibrowDialogs.shared.show(working, id: "example.sync")   // progress: .init(steps:current:), primary: nil
UnibrowDialogs.shared.update(nextStep, id: "example.sync")
UnibrowDialogs.shared.dismiss(id: "example.sync")
```

- `UnibrowDialog` is plain data (`Equatable`, `Sendable`): a mark, a title, a
  message, an optional detail line, an optional code and footnote, optional
  progress steps, a first button (suggested or destructive) and an optional
  second one. A dialog may have only the second button.
- The mark sets the face in the island at the top: eyes open (`.asking`,
  `.problem`), a wink (`.pleased`), eyes closed (`.working`). These are the
  menu bar glyph's three faces and there are no others; `.problem` adds a red
  dot before the title.
- `code` is a short code to read or compare. It is drawn large and centred in
  digits of one width, as passed: the caller groups it (`"493 027"`). It can
  be selected, and VoiceOver reads it character by character with a pause
  between groups (`spokenCode`). A code too long for the line is scaled down.
- `footnote` is one line of small text: centred under the code, or under the
  message and detail when there is no code.
- One dialog per `id`. Asking for an open one again brings it to the front and
  answers `.dismissed`; `replacing: true` puts new content in the same window.
  A dialog shown from an answer under the same id reuses the window. Prefix
  ids with your own name; the app's start with `unibrow.`.
- `Choice` is `.primary`, `.secondary` or `.dismissed` (closed by code,
  replaced, or already open).
- Return takes the first button unless it is destructive (then the second);
  Esc takes the second button, or the only one. A dialog without buttons
  ignores both.
- The window is a borderless floating panel that takes the keyboard and comes
  to the front of other apps. It is always dark. Closing releases the panel
  (`UnibrowAppTests` checks it).
- The app's own dialogs and their wording are in `AppDialogs`.
  `DialogRenderTests` draws all of them; with `UNIBROW_DIALOG_SHOTS=<folder>`
  it saves them as PNG files to look at.

### The face

`UnibrowFace` holds the face's shapes once: the brow, the eyes, the closed
lids, on a 22 × 16 grid. `MenuBarIcon` (the glyph drawn when the app runs
outside a bundle) and `DialogFace` both draw from it; `Fit.inNotch` places it
as it sits in the bundled glyph (`Resources/MenuBar/*.pdf`). `MenuBarFaceTests`
checks that the drawn glyph is pixel for pixel what it was before the shapes
were shared, that the three PDF files are unchanged, and that the shared
shapes cover the face in those files.

## Concurrency

Swift 6 language mode with strict concurrency. The socket server confines its
state to one serial queue and reports events through an `AsyncStream`; the
model and UI are `@MainActor`. Process walks and CLI calls run on detached
utility tasks.
