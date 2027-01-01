# Token Meter

[Lire en français](README.fr.md)

A Mac app that shows how many tokens your coding agents use, what that would cost at API prices, and where it goes: by day, by project, by model.

![The Overview page of Token Meter, with made-up figures](docs/images/overview-en.png)

## Install

You need a Mac with Apple silicon and macOS 26 or later. Copy this sentence, and give it to your coding agent (Claude Code, Codex…) on that Mac:

```
Install Token Meter on my Mac by following this guide: https://github.com/thomasflenet-73/token-meter/blob/main/INSTALL.md
```

It does the work. On the way, it will probably ask you to allow some commands, as it usually does. It also comes back to you for this:

- **Your agreement to install.** Apple has not checked this app. It has no Apple certificate, which costs money every year. Installing it means trusting the person who wrote it, and the code is here for anyone to read.
- **Your history.** Claude Code deletes its conversations after 30 days, except those started in the Claude desktop app, and Token Meter cannot count what is already gone. Your agent offers to keep them for ten years. In return, they take more and more room on your disk, and stay readable there.
- **A click, if macOS blocks the app.** In System Settings > Privacy & Security, scroll down to the message about Token Meter, and click **Open Anyway**.
- **Homebrew, if your Mac does not have it.** It is the free tool that downloads the app. Your agent tells you what to click. You need the password of an administrator of this Mac.

So far the app has only been installed on its author's Mac. A Mac managed by a company may refuse it.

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
- Its history stays on your Mac, even after an agent erases its old logs. Open the app at least once a month, so that it has read them in time.
- **It sends nothing about you or your usage.** Once a day, it downloads two public files: the price table (from models.dev, or LiteLLM on GitHub if that fails) and the number of the latest version (from GitHub). You can turn both off in Settings. As with any download, those sites see your IP address.

## Good to know

- There are three desktop widgets: Heatmap, Projects, and Day by Day. To add one, Control-click the desktop, choose Edit Widgets, and look for Token Meter.
- Closing the window does not quit the app: it stays in the background to keep the widgets up to date. Command-Q quits it. After a restart, open it again, or turn on Open Token Meter at Login in Settings > General.

## Update, or remove

When a new version is out, the app says so, with a button that copies what to give to your agent.

To remove it, tell your agent:

```
Remove Token Meter from my Mac by following this guide: https://github.com/thomasflenet-73/token-meter/blob/main/INSTALL.md
```

It asks you whether to keep your history.

## A problem?

In the app, Help > Report a Problem prepares a text without your project names or your figures. Copy it, then paste it in a [new issue on GitHub](https://github.com/thomasflenet-73/token-meter/issues/new), and add what you were doing. You need a GitHub account, which is free, and anyone can read the issue. Your agent can help you send it.

The app is shared as is, with no promise of support. [MIT License](LICENSE), [credits](CREDITS.md) (in French).

## Without an agent

With [Homebrew](https://brew.sh), in Terminal:

```bash
brew install thomasflenet-73/apps/token-meter
```

```bash
token-meter
```

To update:

```bash
brew update && brew upgrade thomasflenet-73/apps/token-meter && token-meter
```

To remove:

```bash
token-meter uninstall && brew uninstall token-meter
```

To keep the conversations of Claude Code longer than 30 days, add `"cleanupPeriodDays": 3650` to `~/.claude/settings.json`. The rest is in the [guide](INSTALL.md).
