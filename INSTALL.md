# Installing Token Meter for someone: the guide for their agent

You are a coding agent, and a person asked you to install, update, repair or remove Token Meter on their Mac. This page is everything you need. The person may never have opened Terminal: do the work yourself, say what you do in their language and in plain words, and do not show them commands unless they ask.

Token Meter is a Mac app that shows how many tokens coding agents use, and what that would cost at API prices. What it reads and sends is in the [README](README.md).

## What needs the person

Ask, and wait for a clear yes, before each of these:

1. **Installing.** Tell them first that Apple has not checked this app: installing it means trusting the person who wrote it. The code is public, in this repository.
2. **Changing a setting of Claude Code** (step 3).
3. **Erasing their history**, when removing the app.
4. **Reporting a problem** on GitHub: it is public, and it goes out under their name. Show them the text first.

Run `brew`, `token-meter` and `open` **outside your sandbox**, if you have one, with the approval you usually ask for: they write in the Applications folder and look at which apps are open. Inside a sandbox they fail, and what they say of the Mac is wrong.

Only the person can type their Mac password or click **Open Anyway** in System Settings. Never turn off or get around a protection of macOS (Gatekeeper, the quarantine mark) for this app.

## Install

### 1. Check the Mac

```bash
sysctl -n hw.optional.arm64
sw_vers -productVersion
command -v brew || ls /opt/homebrew/bin/brew
xcode-select -p
```

- The first line must be `1` (Apple silicon), the second `26` or higher. Otherwise stop: the app cannot run there. Tell the person which of the two is missing.
- If `brew` is only in `/opt/homebrew/bin`, run `eval "$(/opt/homebrew/bin/brew shellenv)"` first, in every new shell.
- With no Homebrew at all, the person has to install it, because it asks for the password of an administrator of the Mac. The simplest way for them is the installer to double-click, the `.pkg` file on <https://github.com/Homebrew/brew/releases/latest>. Ask before you download it or open that page, then wait until they say it is done.
- If `xcode-select -p` fails, Homebrew lacks Apple's Command Line Tools. Run `xcode-select --install`: a window of Apple opens, where the person clicks Install. It takes a few minutes; wait until they say it is done.

### 2. Install and open

```bash
brew install thomasflenet-73/apps/token-meter
token-meter
token-meter status
```

`token-meter` copies the app into `~/Applications` and opens it. It asks nothing. `token-meter status` must say `running: yes`.

- **`running: unknown`**: you are in a sandbox. Run it again outside.
- **`running: no`**: wait five seconds and ask again. If it is still `no`, macOS has probably blocked the app. Open the right place for the person:

  ```bash
  open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
  ```

  Ask them to scroll down to the message about Token Meter, click **Open Anyway**, and type their password if macOS asks. Then run `token-meter` again. On a Mac managed by a company, this may be refused for good: stop there.
- **Still `no`, and no such message**: repair once (see below). If that changes nothing, stop, tell the person, and offer to report it (see "Report a problem").

If `token-meter` itself ends with an error, the reason is printed: see "When something goes wrong".

### 3. Keep the history of Claude Code

Do this if the person uses Claude Code. By default, it deletes its conversations after 30 days, without a message, and Token Meter cannot count what is already gone. Those started in the Claude desktop app are normally kept, and Codex does not delete its own. Once installed, Token Meter keeps its own copy of the figures, as long as it is opened at least once a month.

Read the setting:

```bash
f="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
if [ -e "$f" ]; then osascript -l JavaScript -e 'function run(a) { const v = JSON.parse(a[0]).cleanupPeriodDays; return v === undefined ? "missing" : v }' "$(cat "$f")"; else echo "no file"; fi
```

- **365 or more**: nothing to do.
- **`missing` or `no file`**: the 30 days apply. Offer to change it, as below.
- **A smaller number**: someone chose it, perhaps to keep little on this Mac. Say so, and ask whether to raise it. Never lower it.
- **An error**: the file is not valid JSON. Do not touch it and do not rewrite it: tell the person, and go on without this step.

Tell the person: conversations can be kept for ten years instead of 30 days; in return they take more and more room on the disk and stay readable there; what was deleted before does not come back.

Only if they say yes, add `"cleanupPeriodDays": 3650` at the top level of that file. Change nothing else in it. With no file, create it with `{"cleanupPeriodDays": 3650}`. Then run the command above again: it must print `3650`. If your own rules do not let you change this file, do not go around them: tell the person. On a Mac managed by a company, the company's value wins.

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

If `token-meter status` shows how to use the command instead, it is version 1.0.1 or older: the update brings `status`.

## Repair

When the app does not open, or is damaged. The history is kept:

```bash
token-meter uninstall --keep-data && brew reinstall thomasflenet-73/apps/token-meter && token-meter
```

If the app used to open at login, the person turns it on again in Settings > General.

## Remove

Ask whether to erase the history too. Once erased, the days whose logs are gone are lost. Without a clear yes, keep it:

```bash
brew update && brew upgrade thomasflenet-73/apps/token-meter
token-meter uninstall --keep-data && brew uninstall token-meter
```

The first line brings the options below to an older version. Keep the `&&` of the second one: `brew uninstall` removes the `token-meter` command itself, so **never run it when `token-meter uninstall` has failed**, or the app stays on the Mac with nothing to remove it.

With a clear yes, use `--erase-data` instead of `--keep-data`: the history goes to the Trash. The logs of the agents are never touched.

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

- **"outside its sandbox"**, or « hors de son bac à sable »: run the command again outside your sandbox. Nothing was changed.
- **"could not be changed"**, or « n’a pas pu être modifié »: first make sure you are outside your sandbox. If you are, macOS did not let your terminal replace the app: the person allows it in System Settings > Privacy & Security > App Management, then you run `token-meter` again.
- **"The copy failed"**, or « La copie a échoué »: the disk is full, or the package is damaged (see Repair).
- **"Another app is already named Token Meter"**: leave that app alone, and ask the person.
- **No figures in the app**: it reads `~/.claude/projects` and `~/.config/claude/projects` (or `CLAUDE_CONFIG_DIR`), and `~/.codex` (or `CODEX_HOME`). It cannot read Cursor, Warp, Kiro, Devin, Windsurf or Amp.
- **Anything else**: report it, as below.

## Report a problem

Problems are reported as issues, on <https://github.com/thomasflenet-73/token-meter/issues>. Look there first: the answer may already be written.

1. If the app opens, ask the person to choose Help > Report a Problem and to click Copy: that text holds no project name and no usage figure. Otherwise, take the output of `token-meter status` and `sw_vers`, and replace the name of their account in the paths with `someone`.
2. Add what they were doing, and the exact message. Leave out project names, amounts, file contents and anything else that is theirs.
3. Show them the whole text, and say that anyone will be able to read it. With a clear yes, send it with `gh issue create --repo thomasflenet-73/token-meter` if `gh` is signed in to their account. Otherwise open <https://github.com/thomasflenet-73/token-meter/issues/new> for them to paste it: they need a GitHub account, which is free.
