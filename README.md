# Token Meter

[Lire en français](README.fr.md)

A Mac app that shows how many tokens your coding agents use, what that would cost at API prices, and where it goes: by day, by project, by model.

![The Overview page of Token Meter, with made-up figures](docs/images/overview-en.png)

## Install

You can ask your coding agent to do it: "Install Token Meter by following https://github.com/thomasflenet-73/token-meter". Or do it yourself.

You need a Mac with Apple silicon, macOS 26 or later, and [Homebrew](https://brew.sh). In Terminal, type these two commands, one after the other:

```bash
brew install thomasflenet-73/apps/token-meter
```

```bash
token-meter
```

The first one downloads the app. The second one puts it in the Applications folder of your account and opens it.

**Apple has not checked this app.** It has no Apple certificate, which costs money every year. Installing it means trusting the person who told you about it, and the code is here for anyone to read.

**If macOS blocks it**, open System Settings > Privacy & Security, scroll down to the message about Token Meter, and click **Open Anyway**. So far the app has only been installed on its author's Mac, so you may be the first to see this message. A Mac managed by a company may refuse it for good.

## Keep your history

**Claude Code deletes its conversations after 30 days**, without a message, and Token Meter cannot count what is already gone. Once installed, it keeps its own copy of the figures, as long as you open it at least once a month. To be safe, tell Claude Code to keep its conversations longer, by adding this line to `~/.claude/settings.json`:

```json
"cleanupPeriodDays": 3650
```

That is ten years. In return, your conversations take more and more room on your disk, and stay readable there. What was deleted before does not come back.

Conversations started in the Code tab of the Claude desktop app are not deleted after 30 days. Codex does not delete its own.

### If you are an agent installing this for someone

1. Before installing, tell the person that Apple has not checked this app.
2. Read `cleanupPeriodDays` in their Claude Code settings (`~/.claude/settings.json`, or the folder of `CLAUDE_CONFIG_DIR`). If it is missing or short, explain what is above, what it costs in disk space, and offer to set it to 3650.
3. Change it only after they say yes. Change this line alone, keep every other setting, and never lower a value they have chosen.

## The agents it reads

| Agent | Precision | Checked |
| --- | --- | --- |
| Claude Code | Exact: each response has its tokens and its date | On real logs |
| Codex | Exact, or Incomplete when some sessions kept no token counts (those of `codex exec`, for example) | Not yet on real logs, only on test logs, against another tool (ccusage) |

It cannot read Cursor, Warp, Kiro, Devin, Windsurf or Amp. When one of them is on your Mac, the app says why.

**An amount is not a bill.** It is what your tokens would cost at API prices, even if you pay for a subscription.

## What it reads, and what it sends

- It reads the logs these agents already keep on your Mac, and never changes them.
- It keeps the tokens, the model, the date, the session and the project's folder of each response. It never keeps what you write, what the agent answers, or your sign-in details.
- Its history stays on your Mac, even after an agent erases its old logs.
- **It sends nothing about you or your usage.** Once a day, it downloads two public files: the price table (from models.dev, or LiteLLM on GitHub if that fails) and the number of the latest version (from GitHub). You can turn both off in Settings. As with any download, those sites see your IP address.

## Good to know

- There are three desktop widgets: Heatmap, Projects, and Day by Day. To add one, Control-click the desktop, choose Edit Widgets, and look for Token Meter.
- Closing the window does not quit the app: it stays in the background to keep the widgets up to date. Command-Q quits it. After a restart, open it again, or turn on Open Token Meter at Login in Settings > General.

## Update

The app tells you when a new version is out. Then type:

```bash
brew update && brew upgrade thomasflenet-73/apps/token-meter && token-meter
```

## Remove

In this order, because the second command removes the first one:

```bash
token-meter uninstall
```

```bash
brew uninstall token-meter
```

The first one puts the app in the Trash, and asks before erasing your history. If you used a widget, macOS also keeps a small protected folder. To put it in the Trash: in the Finder, choose Go > Go to Folder, type `~/Library/Containers`, and look for `org.tokenmeter.app.widget` (the Finder may show it as Token Meter). It does no harm if you leave it.

## A problem?

In the app, Help > Report a Problem prepares a text without your project names or your figures. Copy it and send it to the person who told you about Token Meter.

The app is shared as is, with no promise of support. [MIT License](LICENSE), [credits](CREDITS.md) (in French).
