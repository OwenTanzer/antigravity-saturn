# Antigravity Saturn

A lightweight Windows desktop Saturn driven by Google Antigravity 2.0 hooks and a lifecycle-managed plugin sidecar.

## What it does

- Antigravity hooks write privacy-safe state events to `~/.gemini/antigravity-saturn/events/`.
- The resident sidecar renders Saturn as a 148 px topmost, non-activating window.
- Active conversations show up to three compact privacy-safe cards, with a `+N` overflow count when more are active. Desktop and CLI conversations remain independent even if their hashed conversation keys match. Default titles are `Antigravity Desktop [abcd]` and `Antigravity CLI [abcd]`; an unrecognized generic source uses `Antigravity [abcd]`. Desktop cards use a pale blue tint, CLI cards retain the cream treatment, and generic cards use gray. State-dot colors keep the same working, attention, and done meanings. The pencil button saves a source-specific custom local name.
- CLI hooks tag their own Windows Terminal session with a Saturn-specific title derived from a short hash of `WT_SESSION`. Clicking a CLI card searches every Terminal window for that card's exact marker, selects its own tab, then restores and focuses its owning window. Clicking any desktop card restores and foregrounds the Antigravity application; multiple desktop cards intentionally share that target without claiming in-app conversation selection. A stationary click on Saturn always prefers an open Antigravity desktop window, then falls back to the freshest unexpired CLI card's exact Terminal tab. Missing or ambiguous targets fail honestly instead of activating an unrelated window.
- A deliberate drag moves Saturn and remembers its independent position.
- A card's `x` dismisses only that conversation until its next activity, which automatically resurfaces it. Double-click Saturn or a card, or use **Show status cards** in the right-click menu, to collapse/restore the whole stack. The global choice is remembered.
- A failed focus attempt gives honest shake feedback instead of activating an unrelated window.
- The resident uses its own mutex, PID file, position file, data root, and event namespace, so it does not share Claude Moon state.

## Install

Requires Windows, Antigravity 2.0, Node.js, and built-in Windows PowerShell (`powershell.exe`). PowerShell 7 (`pwsh`) is not required.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\install.ps1
```

The installer copies only runtime files to `~/.gemini/config/plugins/antigravity-saturn/`, enables the `antigravity-saturn/saturn-resident` sidecar in `~/.gemini/config/config.json`, and backs up an existing config as `config.json.saturn-backup`. Restart Antigravity if it does not discover the plugin immediately.

Antigravity sidecars are disabled until explicitly enabled; the installer performs that opt-in. See the official [plugin](https://www.antigravity.google/docs/plugins), [hook](https://www.antigravity.google/docs/hooks), and [sidecar](https://www.antigravity.google/docs/sidecars) documentation.

Terminal targeting follows Microsoft's documentation for [shell-controlled tab titles](https://learn.microsoft.com/windows/terminal/tutorials/tab-title) and Windows Terminal's per-session [`WT_SESSION` marker](https://learn.microsoft.com/windows/terminal/tutorials/new-tab-same-directory).

## Event mapping

| Antigravity event | Saturn state | Notes |
| --- | --- | --- |
| `PreInvocation` | working | model invocation began |
| `PostInvocation` | working | the execution loop may continue |
| `PreToolUse` | working | adapter always returns `allow`; it never gates tools |
| `PostToolUse` | working | tool completed successfully |
| `PostToolUse` with `error` | attention | reliable error evidence; uses the working frame plus motion |
| clean `Stop` with `fullyIdle: false` | done | the execution loop ended; background activity remains recorded as metadata |
| idle `Stop` | done | done expression and card remain available for thirty minutes |
| errored `Stop` | attention | reliable execution-error evidence |

There is no documented universal “waiting for user” event. Saturn does not scrape the UI or guess. `attention` is reserved for explicit hook errors.

Before writing an event, the adapter classifies the transcript root in memory:

| Transcript root | Persisted `sourceKind` |
| --- | --- |
| `~/.gemini/antigravity/` | `antigravity-desktop` |
| `~/.gemini/antigravity-cli/` | `antigravity-cli` |
| missing or unrecognized root | `antigravity` |

The unrecognized case deliberately fails closed to a generic Antigravity source instead of guessing CLI. The raw transcript path is discarded after classification.


## Privacy and storage

The adapter deliberately does not persist prompts, tool arguments, transcript paths, artifact paths, workspace paths, raw conversation IDs, or observed tab titles. It stores only the hook name, normalized source kind and state/reason, selected numeric counters, workspace count, timestamps, and a short SHA-256 conversation key. CLI records additionally store local process IDs used for terminal focusing and a ten-character hash of Windows Terminal's per-tab `WT_SESSION` identifier; desktop and generic records do not store a Terminal target. Card names and dismissals use the normalized source kind plus conversation key, so no raw identifier is introduced. State writes are atomic unique-file renames. The event directory is capped opportunistically at 500 files and pruned back to 400.

## Uninstall

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\uninstall.ps1
```

Runtime data is retained by default. Add `-RemoveData` to remove `~/.gemini/antigravity-saturn/` too. Restart Antigravity if the lifecycle manager has not yet stopped the resident.

## Verify

```powershell
node tests\hook-adapter.test.js
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\card-model.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\verify-package.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\install-roundtrip.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\measure-coexistence.ps1 -Seconds 30
```

`tests/card-model.ps1` verifies mixed desktop/CLI grouping, composite identities, source-specific titles and treatments, exact focus routes, priority, overflow, TTL expiry, dismissal, rename state, and independent CLI targets. `tests/verify-package.ps1` checks the native plugin schema, unique coexistence identifiers, 360×360 alpha assets, source-aware routing markers, and a non-GUI resident smoke path.
