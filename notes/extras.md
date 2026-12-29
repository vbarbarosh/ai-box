# Extras: big tools in a folder beside the image

Built 2026-10-07 (`files/bin/extras-fill`, `bin/build`, `bin/run`); on the
host since 2026-10-11. It serves [build-and-run](build-and-run.md): the image
keeps what changes weekly, a host folder keeps the browsers, the speech model
and the two CLIs. Sizes are from [audit-2026-10-07](audit-2026-10-07.md).

## The folder

`data/extras/` in the ai-box clone, next to `data/claude` and `data/images`.
Every entry is named by its version, so a new version is a new folder beside
the old one, never a change inside it:

```
data/extras/
  versions                     what is here, one name=version a line
  ms-playwright/ubuntu26.04/   a folder per Ubuntu release, for its WebKit
    chromium-1255/             Playwright 1.65.2's revisions, as Playwright names them
    chromium_headless_shell-1255/
    firefox-1572/
    webkit-2388/
    chromium-1228/             Playwright 1.61.1's, for projects that pin it
    chromium_headless_shell-1228/
  cypress/16.5.0/
  huggingface/                 faster-whisper-small, in Hugging Face's own layout
  chrome/
    154.0.8037.97/             unpacked from the .deb
    current -> 154.0.8037.97
  npm/
    2.1.329-0.171.0-0.3.329-1.6.0/   claude-code + codex + claude-agent-sdk + pi, installed together
    current -> 2.1.329-0.171.0-0.3.329-1.6.0
```

1.25 + 0.68 + 0.46 + 0.44 + 0.67 = 3.5 GB, stored once on the host for every
box. The image goes from 6.1 to ~2.6 GB.

## Filling it

`bin/build` fills the folder after the image, by running the new image with
the folder mounted writable and one script in it, `extras-fill`:

| entry | how | downloads when |
|---|---|---|
| Playwright browsers | `playwright install chromium firefox webkit`, the headless shell with them, plus the pinned release's Chromium | `PLAYWRIGHT_VERSION` changes |
| Cypress | `cypress install` | `CYPRESS_VERSION` changes |
| Whisper model | `WhisperModel(...)` once, as the build does today | `WHISPER_MODEL` changes |
| Chrome | the .deb from Google's repository, checksum as today, `dpkg-deb -x` | weekly, with the full refresh |
| CLIs and the Agent SDK | `npm install` into a new `npm/<claude>-<codex>-<sdk>-<pi>/`, the SDK without its own Claude Code, pi without its dependencies' install scripts | daily, when one of them releases |

Each step looks for its version first and does nothing when it is there.
When the image, the CLIs and Chrome are all the last fill's (`.filled`),
the fill skips its probes too, removes the old versions whose days are over
and prints the versions.
So the daily build is: no image rebuild, a CLI install into a new folder,
`current` moved. The weekly build is the image, then the same fill, which then
also fetches Chrome.

A step installs into a temporary name and renames it when its check passed
(`claude --version`, `cypress verify`, a real Chrome launch), so a failed or
interrupted fill leaves the previous version in place. Playwright's own
clean-up is off (`PLAYWRIGHT_SKIP_BROWSER_GC`): it would delete the pinned
release's Chromium, whose Playwright is a throwaway copy. Instead `.wanted`
records when each entry was last current, and an entry is removed three days
after that (`KEEP_DAYS`), so a box started before the fill still finds the
version it started with.

## Mounting it

`bin/run` mounts it once, `-v data/extras:/opt/extras:O`:

- the host folder is the lower layer and is never written by a box;
- a box may write there (a project's own `npx playwright install`); the
  writes go to a throwaway layer that ends with the box, as writes into the
  image do today. Tested with the nested podman, then on the host.

No agent CLIs in it: `bin/run` stops with "run bin/build". No `versions`
file (the last fill failed after the CLIs): it starts with a warning.

## How the agent knows

Mostly it does not have to: **every tool stays where it is today.** The agent
types the same commands and finds the same paths; only the bytes behind them
moved. That is the point of doing it by convention: nothing new to learn,
nothing to tell it.

| the agent uses | today | with extras |
|---|---|---|
| `claude`, `codex` | `~/.local/bin` | `/opt/extras/npm/current/bin`, on `PATH` before `~/.local/bin` |
| Playwright | `PLAYWRIGHT_BROWSERS_PATH=~/.cache/ms-playwright` | the same variable, `=/opt/extras/ms-playwright` |
| Cypress | `CYPRESS_CACHE_FOLDER=~/.cache/Cypress` | `=/opt/extras/cypress` |
| `transcribe`, faster-whisper | `HF_HOME=~/.cache/huggingface` | `=/opt/extras/huggingface` |
| `google-chrome`, Puppeteer | `/opt/google/chrome` | `/opt/google/chrome` is a link to `/opt/extras/chrome/current` |

Three places cover the rest:

1. **What is installed: `/etc/ai-box/versions`.** It is the file an agent
   (or `bin/self-check --versions`) already reads for the image's versions.
   Its last line becomes `# browsers, speech model, claude, codex:
   /opt/extras/versions`, and that file has the same format, written by the
   fill. One `cat` and the agent sees both halves.
2. **When something is missing, the error says where and why.** Playwright
   and Cypress print their own "run npx playwright install", which works
   (into the throwaway layer). `google-chrome` and `transcribe` check their
   folder first and say: "Chrome lives in /opt/extras/chrome, which has no
   version: run bin/build on the host". The agent learns about extras the
   moment it matters, and not before.
3. **Writes do not last**, the same as anywhere outside `/app` today. Not new,
   so nothing to say.

Not proposed: an instructions file for agents in the box (Claude Code reads a
machine-wide `/etc/claude-code/CLAUDE.md`). It would be the first such file
ai-box puts in front of the agent, and it would repeat what the paths and the
errors already say.

## Decisions

- Chrome's libraries stay in the image: it installs the
  `google-chrome-stable` package's `Depends` with `apt-get satisfy`, not the
  package. The package's own extras, an apt source and a daily cron job, are
  of no use in a box. Its `chrome-sandbox` loses the setuid bit: in the box
  Chrome sandboxes itself with user namespaces ("adequately sandboxed" on
  chrome://sandbox with the setuid helper disabled).
- Chrome moves on weekly, with the image's libraries: `bin/build` passes
  `REFRESH=1` to the first fill of a week (`data/extras/refresh`).

## Open

- The `:O` mount on the host's native overlay, rootless: tested only with the
  nested podman. The kernel calls changes to an overlay's lower folder while
  it is mounted undefined; the fill only adds folders, moves `current` links
  and removes what has been unused for three days. Seen on the host
  2026-10-11: a box started the day before listed the new `chromium-1228` as
  `d?????????`, "No such file or directory". `bin/build` now names the running
  boxes to restart after a fill that wrote anything.
