<div align="center">

<img src="docs/media/icon.png" width="112" height="112" alt="Unhinged icon" />

# Unhinged

**Out to lunch? Your agent isn't.**

Close your MacBook mid-task and your Claude Code session moves to a cloud sandbox, where it keeps working.<br/>
Open the lid, and the work and the same conversation come back.

<a href="https://github.com/kylemclaren/unhinged/releases/latest"><img src="https://img.shields.io/github/v/release/kylemclaren/unhinged?display_name=tag&color=2e2016&label=release" alt="Latest release" /></a>
<a href="https://github.com/kylemclaren/unhinged/actions/workflows/release.yml"><img src="https://github.com/kylemclaren/unhinged/actions/workflows/release.yml/badge.svg" alt="Release build" /></a>
<img src="https://img.shields.io/badge/macOS%2014%2B-MacBook-000000?logo=apple&logoColor=white" alt="macOS 14 or later, on a MacBook" />
<img src="https://img.shields.io/badge/Claude%20Code-d77757" alt="Claude Code" />
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-6b5a4a" alt="MIT license" /></a>

<br/><br/>

<a href="https://unhinged-media.fly.storage.tigris.dev/film/unhinged-launch.mp4"><img src="docs/media/film-strip.jpg" width="820" alt="Stills from the Unhinged film: the lid closes, the agent works on in the cloud, and the finished session is back on the Mac" /></a>

<sub><a href="https://unhinged-media.fly.storage.tigris.dev/film/unhinged-launch.mp4">Watch the 30-second film</a> · <a href="https://unhinged.fly.dev">unhinged.fly.dev</a></sub>

</div>

---

Unhinged is a macOS menu bar app. The work goes to a cloud sandbox of your own, reached over plain SSH. Two are supported today:

| | Sprites (Fly.io) | boat.dev |
|---|---|---|
| Account | Log in with the `sprite` CLI, which registers your SSH key | Paste an API key (`boat_…`) into setup; it's kept in your Keychain |
| Connect this Mac | A one-time device code at sprites.dev | Automatic: the API authorizes Unhinged's key and hands back the host key to pin |
| Your sandbox | One Sprite per Mac, `unhinged-<hostname>` | One `small` sandbox per Mac |
| Waking | SSH wakes it | Resumed through the API, then the key is authorized again (the address and host key can change on a resume) |
| Sleeping | By itself when idle | An auto-stop timer: your away window (`awayHours`, default 4 h, 2 h on the free trial) while the work is up, 10 minutes once it's back |

The menu bar's sandbox chip shows which one is in use; click it to switch between the ones you've set up.

## Install

```sh
brew install --cask kylemclaren/tap/unhinged
```

Or download `Unhinged-<version>.dmg` from the [latest release](https://github.com/kylemclaren/unhinged/releases/latest) and drag Unhinged to Applications. Each release lists its SHA-256, and signed releases check for updates automatically via Sparkle (Settings → Updates).

Releases aren't notarised yet, so macOS refuses to open the app at first. After installing, clear the quarantine flag:

```sh
xattr -dr com.apple.quarantine /Applications/Unhinged.app
```

## How it works

| Step | What happens |
|---|---|
| Lid goes below 45° | The app reads the hinge angle from the lid sensor (Apple HID 0x8104). Without a sensor it starts at sleep: macOS waits up to 30 s for apps to acknowledge sleep. |
| Before the lid moves | While a Claude session is busy, the app refreshes a copy of its project in the sandbox every 5 minutes (`keepWarmCopy`). macOS gives an app only about 25 s before sleep, and a first copy of a real repository takes longer than that. As the lid passes 75°, the app opens the SSH connection, which also wakes the sandbox. |
| Stop Claude here | Each busy Claude Code CLI session (from `~/.claude/sessions/<pid>.json`) gets SIGTERM, so the conversation has one writer. |
| Copy | Each command over SSH costs a couple of seconds in round trips, so the logins, `.git`, the files and the conversation all go at once. With a warm copy, a hand-over takes about 5 s. The copies are rsync over one shared SSH connection: `.git`, then tracked and untracked files. Files that `.gitignore` excludes, such as `.env`, stay on the Mac. The conversation `.jsonl` goes to the same `~/.claude/projects/…` folder in the sandbox. |
| Your logins go too | Claude Code's login from the Keychain goes to `~/.claude/.credentials.json` in the sandbox. The `gh` token reaches the runner as `GH_TOKEN`, git uses it for github.com, and SSH remotes are rewritten to HTTPS. Your git name and email go too. Everything travels over SSH stdin, never on a command line. |
| Same paths | The project goes to the same absolute path in the sandbox (`/Users/you/…`), because Claude Code finds a conversation by its working directory. |
| Keep working | `~/.unhinged/runner.sh` snapshots the work on a `unhinged/<id>` branch, takes a keep-awake lease on Sprites, and runs `claude --resume <id> -p "carry on"`. When Claude finishes, it commits and releases the lease, and the sandbox sleeps (or, on boat.dev, stops when its timer runs out). |
| Lid goes above 70° | Claude in the sandbox is stopped if it is still working. The branch comes back with `git fetch` and the conversation with rsync. |
| Logins come back off | As soon as Claude in the sandbox stops, its login file and the token are deleted there. If Claude refreshed its login meanwhile, and the Mac still holds the one that went up, the refreshed one replaces it in the Keychain, so neither copy is stranded. |
| Your edits win | If you did not touch the project meanwhile, Claude's changes are applied to your working folder, uncommitted. If you did, your edits stay and Claude's work waits on the `unhinged/<id>` branch. |
| Pick up | The conversation reopens in Terminal with `claude --resume`, including everything Claude did while you were away. |

## Setup

The menu bar drop-down opens on setup the first time. It can hand the whole thing to Claude Code ("Let Claude Code set you up"), or you can tick off the steps by hand:

1. Sign in to Claude Code on this Mac.
2. Choose a sandbox and connect it:
   - **Sprites:** log in with the `sprite` CLI (it registers your SSH key and Unhinged reads your org from it), then approve this Mac with the device code.
   - **boat.dev:** paste an API key. Unhinged checks it with boat.dev and keeps it in your Keychain.
3. Unhinged makes one sandbox for this Mac. There is nothing to sign in to there: your Mac's Claude Code and GitHub logins go with each hand-over and come back off afterwards.

The same checks run from a terminal with `Unhinged setup`. To build the app yourself: `./scripts/bundle.sh`, then open `build/Unhinged.app`.

Settings are in `~/.unhinged/config.json`, hand-overs in `~/.unhinged/handovers.json`, and the log in `~/.unhinged/unhinged.log`. For boat.dev, the sandbox id and its SSH endpoint are in `~/.unhinged/boat.json`.

## Command line

The same binary drives the engine from a terminal, which is how the round trip is tested without a lid:

```
.build/debug/Unhinged status
.build/debug/Unhinged setup
.build/debug/Unhinged up --session <session-id>
.build/debug/Unhinged peek
.build/debug/Unhinged down --resume
.build/debug/Unhinged lid
```

## Limits of this prototype

- Projects must be git repositories.
- Claude Code sessions in a terminal and in the Claude desktop app are handed over, not IDE sessions. A desktop session comes back to the app; the turn that was interrupted shows "process exited with code 143" there, and the session carries on normally. In the sandbox it has no app-only tools (the browser pane, computer use, connectors).
- Claude in the sandbox runs with `permissionMode: bypassPermissions` (set in the config). The sandbox is an isolated VM, but it can reach the network.
- The sandbox runs Linux, so Mac-only builds (Xcode) can be edited there but not built.
- Commits Claude makes in the sandbox are unsigned: a signing key in an SSH agent (such as 1Password) can't be reached while the Mac sleeps.
- One sandbox per Mac means two projects with the same path share the sandbox's copy.

## License

[MIT](LICENSE). The menu bar glyph is ProIcons' "angle", also MIT ([ThirdParty/ProIcons-LICENSE.txt](ThirdParty/ProIcons-LICENSE.txt)).
