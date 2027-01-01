# Installing Token Meter for someone: the guide for their agent

You are a coding agent, and a person asked you to install, update, repair or remove Token Meter on their Mac. This page is everything you need. The person may never have opened Terminal: do the work yourself, say what you do in their language and in plain words, and do not show them commands unless they ask.

Token Meter is a Mac app that shows how many tokens coding agents use, and what that would cost at API prices. What it reads and sends is in the [README](README.md).

## What needs the person

Ask, and wait for a clear yes, before each of these:

1. **Installing.** Tell them first that Apple has not checked this app: installing it means trusting the person who told them about it.
2. **Changing a setting of Claude Code** (step 3).
3. **Erasing their history**, when removing the app.

Only they can type their Mac password or click **Open Anyway** in System Settings. Never turn off or get around a protection of macOS (Gatekeeper, the quarantine mark) for this app.

## Install

### 1. Check the Mac

```bash
sysctl -n hw.optional.arm64
sw_vers -productVersion
command -v brew || ls /opt/homebrew/bin/brew
```

- The first line must be `1` (Apple silicon), the second `26` or higher. Otherwise stop: the app cannot run there. Tell the person which of the two is missing.
- If `brew` is only in `/opt/homebrew/bin`, run `eval "$(/opt/homebrew/bin/brew shellenv)"` first, in every new shell.
- With no Homebrew at all, the person has to install it, because it asks for their Mac password. The simplest way for them is the installer to double-click, the `.pkg` file on <https://github.com/Homebrew/brew/releases/latest>. Ask before you download it or open that page, then wait until they say it is done.

### 2. Install and open

```bash
brew install thomasflenet-73/apps/token-meter
token-meter
token-meter status
```

`token-meter` copies the app into `~/Applications` and opens it. It asks nothing. `token-meter status` must say `running: yes`.

If it says `running: no`, wait five seconds and ask again. If it is still `no`, macOS has probably blocked the app. Open the right place for the person:

```bash
open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
```

Ask them to scroll down to the message about Token Meter, click **Open Anyway**, and type their password if macOS asks. Then run `token-meter` again. On a Mac managed by a company, this may be refused for good: stop there.

### 3. Keep the history of Claude Code

Do this if the person uses Claude Code. It deletes its conversations after 30 days, without a message, and Token Meter cannot count what is already gone. Once installed, Token Meter keeps its own copy of the figures, as long as it is opened at least once a month.

```bash
plutil -extract cleanupPeriodDays raw "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
```

- **A number of 365 or more**: nothing to do.
- **A smaller number**: someone chose it, perhaps to keep little on this Mac. Say so, and ask whether to raise it. Never lower it.
- **An error**: the setting or the file is missing, so the 30 days apply.

Tell the person: conversations can be kept for ten years instead of 30 days; in return they take more and more room on the disk and stay readable there; what was deleted before does not come back. If they say yes, set `"cleanupPeriodDays": 3650` at the top level of that file. Change nothing else in it, and check that it is still valid JSON:

```bash
plutil -convert json -o /dev/null "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" && echo valid
```

Conversations started in the Code tab of the Claude desktop app are kept anyway. Codex does not delete its own.

### 4. Tell the person what they have

- Token Meter is open, and its first figures come within seconds. It is in the Applications folder of their account, and Spotlight finds it.
- An amount is what the tokens would cost at API prices, not a bill.
- Closing the window does not quit the app; Command-Q does. To have it open by itself: Settings > General > Open Token Meter at Login.
- It has three desktop widgets: Control-click the desktop, Edit Widgets, then Token Meter.

## Update

```bash
brew update && brew upgrade thomasflenet-73/apps/token-meter && token-meter
token-meter status
```

`brew upgrade` alone is not enough: `token-meter` is what replaces the app in `~/Applications`, then opens it again. In the end, `package` and `installed` must show the same version. The history is kept.

## Remove

Ask whether to erase the history too. Once erased, the days whose logs are gone are lost. Without a clear yes, keep it. In this order, because the second command removes the first one:

```bash
token-meter uninstall --keep-data
brew uninstall token-meter
```

With a clear yes, use `token-meter uninstall --erase-data` instead: the history goes to the Trash. The logs of the agents are never touched.

If a widget was used, macOS keeps a small protected folder, `~/Library/Containers/org.tokenmeter.app.widget`. It is harmless, and only the person can remove it, from the Finder.

## The command

| Command | What it does |
| --- | --- |
| `token-meter` | Puts the app in `~/Applications` if its version changed, and opens it |
| `token-meter status` | Says what is installed, in English, one `name: value` per line. Changes nothing |
| `token-meter uninstall --keep-data` | Removes the app, asks nothing, keeps the history |
| `token-meter uninstall --erase-data` | Removes the app and its history, asks nothing |
| `token-meter uninstall` | Asks about the history, and keeps it without an answer |

It ends with 0 when all went well, 1 when something failed (the reason is printed), 2 when it was typed wrong. Its other messages are in French on a Mac in French, in English elsewhere.

## When something goes wrong

- **"could not be changed"**, or « n’a pas pu être modifié »: macOS did not let your terminal replace the app. The person allows it in System Settings > Privacy & Security > App Management, then you run `token-meter` again.
- **"Another app is already named Token Meter"**: leave that app alone, and ask the person.
- **No figures in the app**: it reads `~/.claude/projects` and `~/.config/claude/projects` (or `CLAUDE_CONFIG_DIR`), and `~/.codex` (or `CODEX_HOME`). It cannot read Cursor, Warp, Kiro, Devin, Windsurf or Amp.
- **Anything else**: in the app, Help > Report a Problem prepares a text without project names or figures, which the person can send to whoever told them about Token Meter.
