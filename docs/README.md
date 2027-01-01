# ai-box

An ephemeral environment for coding agents. It carries the toolchain they
reach for -- Node, Python, Chrome, Playwright, ImageMagick, whisper -- and it
can run containers inside itself, so an agent can `docker build` and
`docker compose up` the project it is working on without any of it touching the
host. Everything it creates is discarded when you leave.

**The safest way is the default.** What protects the host is on without
being asked for: `.git` is read-only, `.env` and `data/env` files are hidden,
a folder that is no repository does not become one in the box, no hook runs
for the box. What gives the box more (`GIT=commit`, `AGENTDIR`, a wider
`REPOS`, `GPU=1`) is what you name when you start it.

## What the host needs

No Docker, no root daemon, no `/dev/kvm`. The environment runs under **rootless
Podman**, so the host needs Podman and the pieces rootless mode depends on.
`bin/configure` installs them: `podman`, `uidmap`, `passt`, `slirp4netns`,
`crun`, `catatonit`, `socat`, `git` and `dbus-user-session`, and `nodejs` for
`bin/usage` on a host that has no node.

Podman has to be **4.3 or newer**: `bin/run` starts the box with
`--userns=keep-id:uid=1000,gid=1000`. That is Ubuntu 24.04 (podman 4.9);
Ubuntu 22.04 has podman 3.4.4 and no `passt`, so upgrade it first
(`sudo do-release-upgrade`). `bin/configure` and `bin/self-check` say so.

Plus, from the kernel and your user account:

| requirement | why |
|---|---|
| cgroup v2 | Podman's rootless mode; default on any current distro |
| unprivileged user namespaces enabled | the whole sandbox is one |
| `/dev/fuse` (`modprobe fuse`) | passed in, so the inner engine can stack an overlay on the sandbox's own overlay |
| `/dev/net/tun` (`modprobe tun`) | passed in, for the inner network namespace's uplink |
| **at least 65536 subuids/subgids** for your user in `/etc/subuid` and `/etc/subgid` | the inner engine carves its own range out of the one the sandbox is given. A short range is the one host-side setting that quietly breaks nesting |

One command sets all of it up:

```bash
bin/configure      # installs the packages, loads fuse/tun, starts the bus
                   # that brings a box its limits, grants the subuids you
                   # lack (a range that is too short it names, for you),
                   # keeps your git out of a repository a box wrote
bin/self-check     # or just tell me what is missing, change nothing
```

`bin/configure` is idempotent -- every step checks first, so re-running it is a
no-op that reports what is already in place. `bin/configure --dry-run` prints
what it would do. Both are safe under `sudo`: the subordinate range is granted
to `$SUDO_USER`, not to root.

Verified on Ubuntu 26.04, kernel 7.0, Podman 5.7 on the host. The image is
x86_64 only; `bin/build` says so on another machine. And ai-box itself must
lie in a path with no space in it: its scripts start from the rulebook's
header, which does not quote its own path. A workspace may have spaces.

If Podman prints `OCI Runtime crun is in use by a container, but is not
available` on every command, `crun` is missing while existing containers still
name it. `bin/configure` installs it, and they work again; none has to be
removed.

## Usage

```bash
bin/configure      # install what the host is missing (idempotent)
bin/self-check     # report what is here and what is not; --deep also starts
                   # boxes: a container inside one, the boundary tried from
                   # inside (.git, the masks, the relay, a folder mounted
                   # twice, the end), the image's tools started as the
                   # box's user, the box's limits read from inside, the
                   # video card opened where the host has one, and
                   # PROXY=tor's one way out, which needs Tor's network
bin/build          # build the image (tag: ai-box), fill data/extras, check it
                   # with self-check --deep, remove what no box uses; a build
                   # that does not finish leaves the previous image as it was
bin/images         # list the shared image store; add: bin/images mysql:8.0
bin/images --remove mysql:8.0
                   # ...and take one out again
bin/clean          # delete the image and all that is not committed, but data/:
                   # what is left is a fresh clone, and data/ as it was, for
                   # bin/configure and bin/build to set up
bin/clean --remove-data
                   # ...with data/ gone too, and every agent's sessions in it

bin/run            # open the box on the current directory
bin/run claude     # ...and go straight into an agent
bin/run make test  # ...or run one command and exit
bin/run-fresh      # programs only: no workspace, saved settings or login
bin/run-fresh codex
FRESH=1 bin/run    # the same fresh mode through the ordinary launcher
FRESH=app bin/run-fresh
                   # fresh settings, with the current folder at /app
AGENTDIR=~/agents/<id> bin/run claude
                   # ...with an agent's folder of Visual Agency at /agentdir
AGENTDIR=~/agents/<id> READWRITE='/agentdir/documents' bin/run claude
                   # ...the same folder read only, but for its documents/
AGENTS=~/agents bin/run claude
                   # ...with every agent's folder at /agents, read only
AGENTDIR=~/agents/<id> AGENTS=~/agents/<other> \
READWRITE='/agentdir/sending /agentdir/data=/agents/data' bin/run claude
                   # ...with the other agent's data/ at /agentdir/data,
                   # writable, in place of its own
REPOS=~/w bin/run claude
                   # ...with ~/w at /repos instead of ~/repos; REPOS= for none
REPOS_PICK='rules infra' bin/run claude
                   # ...with only those two at /repos; REPOS_PICK= for none
SOCKETS=~/w/sockets bin/run claude
                   # ...with ~/w/sockets at /sockets instead of ~/sockets;
                   # SOCKETS= for none
GIT=commit bin/run claude
                   # ...letting the agent commit, tag, push and pull the
                   # branch you are on, through the host; see Commit, push
                   # and pull
TOR=1 bin/run claude
PROXY=tor bin/run claude
                   # ...either command sends every connection of the box
                   # through Tor. See All traffic through Tor or your server
PROXY=me@my-vps bin/run claude
                   # ...the same through your own server, over ssh, as if
                   # the box ran there
GPU=1 bin/run claude
                   # ...with the host's video card to draw and compute on;
                   # see The video card
CLAUDE_CODE_OAUTH_TOKEN=... bin/run claude
                   # ...signed in to that account instead of the shared one;
                   # ANTHROPIC_API_KEY for a key of the Claude Console;
                   # CODEX_API_KEY for `codex exec` alone, not for codex's
                   # own screen; GROQ_API_KEY and the like for pi; see Its
                   # own sign-in

bin/usage          # rate-limit usage of the agents the box is logged in to,
                   # Claude and GPT side by side; reads data/, starts nothing
bin/run --help     # what a command takes; each one here answers -h and --help
```

`bin/run` refuses to start from `$HOME`, from any directory that contains it,
or from `/`, because `$PWD` is handed to the box read-write and from there
that would be every dotfile and key at once. Paths are resolved first, so a
symlink does not get around it.

Your ssh-agent stays outside too. `SSH_AUTH_SOCK` is not passed into the box,
and `bin/run` refuses to start when the workspace, `REPOS`, `SOCKETS`,
`AGENTDIR` or `AGENTS` holds the agent's socket (a box started from `/tmp`
would see `/tmp/ssh-*/agent.*` and could use every key in it). `pull` and
`push` use the agent on the host.

Your proxy goes in, with a password that is in it: without `PROXY` or `TOR`,
Podman hands the box `http_proxy`, `https_proxy`, `ftp_proxy` and `no_proxy`,
and the same names in capitals, when they are set where you start it.
`env -u https_proxy bin/run` leaves one out.

`REPOS`, `SOCKETS`, `AGENTDIR` and `AGENTS` are each refused, with the
reason, when the path is not a folder, is `/`, or holds your home directory.
So is a default `~/repos` or `~/sockets` that is a link to such a folder.
The workspace and `AGENTDIR`, the two writable ones, are refused when they
hold the folder of the run itself (`ai-box.*` under `$XDG_RUNTIME_DIR`, or
under `/tmp` without it): the host runs the relay scripts kept there. So is a
folder of `AGENTS` that `READWRITE` puts under `/agentdir`.
`GIT=rw` and the old `AI_BOX_*` names are refused too, each with the name to
use in its place.

`codex` starts in two ways, and they differ. Typed in the box's shell it is
an alias, `codex -a never -s danger-full-access` (the image's `~/.bashrc`):
Codex asks no approval and its own sandbox is off. `bin/run codex` and
`bin/run-fresh codex` run the program itself, with no shell and so no alias:
there Codex keeps its own approvals and sandbox. For the same as in the
shell, say it: `bin/run codex -a never -s danger-full-access`. `claude` has
no alias; it starts the same both ways.

### A fresh environment

`bin/run-fresh` is a shortcut for `FRESH=1 bin/run`. It keeps the installed
programs, but starts without your workspace, saved Claude/Codex settings or
logins, repositories, service sockets, agentdir, other agents' notes, Git
relays or shared image store. `/app` is an empty writable temporary
filesystem. The image's defaults stay in place, network access stays on, and
the box's files disappear on exit. No image rebuild is needed.

`FRESH=app bin/run` (or `FRESH=app bin/run-fresh`) also mounts the current
folder. This keeps the ordinary home-directory and ssh-agent checks, read-only
`.git` and secret-file masks. Without that mount, the workspace checks are
skipped, so a fresh box may start from your home directory or `/`. When the
workspace contains ai-box's `data/`, an empty temporary mount hides that state;
a workspace inside `data/` is refused. Files written to the mounted workspace
stay on the host; the fresh home and temporary files disappear on exit.

The one host directory still mounted is `data/extras`, at `/opt/extras` with
the ordinary temporary overlay: the agents and browsers live there, and the
box cannot change the host copy. This is not a zero-mount image. The launcher
still writes its command to `data/logs/run.log`, outside the box.

Fresh mode refuses nonempty `GIT`, `REPOS`, `REPOS_PICK`, `SOCKETS`, `AGENTDIR`
or `AGENTS` rather than silently dropping a request to mount something.
`MASK` is allowed only with `FRESH=app`. Unset or empty `FRESH` keeps
`bin/run`'s ordinary behavior; other values are errors. `bin/run-fresh`
defaults an unset or empty `FRESH` to `1` and passes commands and their
arguments to `bin/run` unchanged.

Fresh mode forwards every nonempty variable of
[Its own sign-in](#its-own-sign-in), just like ordinary mode. They are passed
by name, so their values do not appear in the launch command or its log.
Saved sign-ins stay outside the box. For example, with the variable already
exported:

```bash
bin/run-fresh claude    # uses ANTHROPIC_API_KEY, else CLAUDE_CODE_OAUTH_TOKEN
bin/run-fresh codex exec --skip-git-repo-check 'Reply with OK.'
                        # uses CODEX_API_KEY
```

`bin/run-fresh codex`, Codex's own screen, does not read `CODEX_API_KEY` and
shows its sign-in menu: [Its own sign-in](#its-own-sign-in) has the command
that signs it in with the key first.

Unset or empty credentials leave the fresh box signed out. To test a token
entered inside the box, unset any exported credentials first:

```bash
env -u CLAUDE_CODE_OAUTH_TOKEN -u ANTHROPIC_API_KEY -u CODEX_API_KEY \
    -u OPENAI_API_KEY bin/run-fresh
```

Then enter the token **inside that shell**:

```bash
read -rsp 'Access token: ' test_token; echo
printf '%s' "$test_token" | codex login --with-access-token
unset test_token
codex exec --skip-git-repo-check 'Reply with OK.'
```

For an API key use `codex login --with-api-key` in place of
`--with-access-token`. Stay in the same box for login and the request: a new
`bin/run-fresh` invocation starts clean again. A login-status check only shows
that credentials are present; a successful request verifies access for that
request. Authentication, quota, model access and network failures are distinct.
See [the official Codex login reference](https://learn.chatgpt.com/docs/developer-commands?surface=cli#codex-login).

### What `bin/run` gives the box

| path | mode | |
|---|---|---|
| `$PWD` → `/app` | rw | the project |
| `$PWD/.git` | **ro** | mounted over the writable workspace, always, and with it a folder beside it that a `.git` file names. Where the workspace has none, an empty read-only folder stands there: `git init` is yours, on the host. The folder is empty and gone when the box ends |
| `.env`, `.env.*`, `data/env` in `$PWD`, at any depth | hidden | each replaced with `/dev/null`, so they never enter the box; not searched for in a `node_modules`, `vendor` or `.git` below it, and taken at the start: one made later is in sight, one you save later is not. A named pipe in its place, which 1Password puts there, is hidden as a file is. `data/env` is hidden with or without a `.env` that is a link to it, but it is not found where `data` itself is a link. `.env.example`, `.sample`, `.template` and `.dist` stay, as templates, and so does a folder of that name, which a Python environment often is. `MASK="a.pem keys"` hides more, files and folders, patterns too: a folder reads as empty. A name it cannot hide (not there, outside the workspace) gets a line on stderr and the box starts without it |
| `~/repos` → `/repos` | ro | or `$REPOS` when set; set but empty, no `/repos`. `REPOS_PICK="a b"` mounts only those repositories of it, each at `/repos/<name>`, a missing or symlinked one skipped with a line on stderr; set but empty, no `/repos`. Every `.env`, `.env.*` and `data/env` in it is hidden as the workspace's are, at any depth, and so is what `MASK` hides, wherever the workspace shows here too |
| `~/sockets` → `/sockets` | ro | or `$SOCKETS` when set; set but empty, no `/sockets`; with `PROXY` or `TOR` only when named. The host's sockets for the box to talk to: read-only still connects, and the folder is mounted rather than each socket, so a service that starts again with a new socket is still reached |
| `$AGENTDIR` → `/agentdir` | rw | an agent's folder of Visual Agency, when `AGENTDIR` is set |
| `$AGENTS` → `/agents` | ro | the app's folder of agents, each by its id, when `AGENTS` is set: one agent reads the others' conversations, plans and documents and changes none. Its own folder in it stays read-write at `/agentdir` and is read-only at `/agents/<id>` |
| `$READONLY` | ro | space-separated paths in the box, each a folder under `/agentdir` or `/app`, mounted again read-only after the other bind mounts |
| `$READWRITE` | rw | space-separated paths in the box, each a folder under `/agentdir`: with it `/agentdir` is mounted read-only, and only these folders of it read-write. `/agentdir/data=/agents/data` puts that folder of `AGENTS` there in place of its own |
| `data/claude{,.json}` → `~/.claude{,.json}` | rw | so the agent keeps its login and history; one folder for every box, whatever its project |
| `data/codex{,.json}` → `~/.codex{,.json}` | rw | same |
| `data/images` → `/var/lib/shared` | rw | the shared image store, when it exists |
| `data/extras` → `/opt/extras` | overlay | browsers, whisper model, Chrome, `claude`, `codex`, `pi`, the Claude Agent SDK; writes end with the box. See [Browsers, model and agent CLIs](#browsers-model-and-agent-clis) |
| sockets → `/run/git` | ro | with `GIT=commit`: `commit`, `push` and `pull` ask the host |
| `/dev/dri/renderD*` | rw | with `GPU=1`: the host's video card, where it opens for you. See [The video card](#the-video-card) |
| `/dev/kfd` | rw | with `GPU=1`: what ROCm computes through on an AMD card, where it opens for you |

Agent state is kept out of your home dotfiles: a box logs in, keeps its
history and rewrites its config without touching the `~/.claude` or
`~/.codex` you use outside it. It is one state for every box, whatever
project the box was started on, and every project is at `/app`, so the
agents keep them as one: a box reads and rewrites the saved sessions, the
notes and the settings of all the others, and a command written into the
settings runs in every later box. ai-box mounts the folder and decides
nothing more about it; a box that must see none of it is started with
`FRESH=app` and signs in by a token ([Its own sign-in](#its-own-sign-in)).
`bin/run` creates the two directories and the two JSON files on first run,
because a bind mount whose source does not exist would otherwise be created
as a directory and the agents want files there.

Those paths are relative to **this repo**, not to the directory you run from --
see [Where the box keeps its state](#where-the-box-keeps-its-state).

`READONLY='/agentdir/messages /app/reference' bin/run` makes those folders
read-only while their siblings stay writable. Host additions and renames
inside them remain visible immediately. Unset or empty, it adds no mounts;
missing folders, files and paths under an unset `AGENTDIR` are skipped, and a
folder inside a hidden one stays hidden.
Paths must name descendants of those two mounts: `/etc`, the mount roots,
`.` or `..` components, repeated slashes, colons and symlink paths are
refused. A trailing slash is allowed; duplicate paths add only one mount.
Spaces in folder names cannot be represented in this list.
Name folders right under `/app` or `/agentdir`, which stay where they are. One
further down, as `/app/docs/reference`, keeps its files, but a box can move it
away with `docs` and put a folder of its own in its place.

`READWRITE='/agentdir/data /agentdir/sending' bin/run` turns the agent's
folder round: `/agentdir` is read-only as a whole, whatever it holds or gets
later, and only the folders named are writable. What the host changes in it, a
file renamed over another included, the box reads at once. The paths are
checked as those of `READONLY` are, and only ones under `/agentdir` are taken;
a missing folder is skipped, and the box cannot make it. What is protected
otherwise stays so inside a named folder: the folders of `READONLY`, the
workspace's `.git` and every hidden file. Each named folder is a mount of its
own, so a file cannot be renamed from one of them into another, only copied:
make it in the folder where it is to appear. Unset or empty, `/agentdir` is
read-write as a whole.

`READWRITE='/agentdir/sending /agentdir/data=/agents/data' bin/run` lets an
agent work in another one's files while that one runs: `/agentdir/data` is then
the `data/` of `AGENTS`, read-write, and a script there that names itself by its
whole path runs in both boxes. `/agents` stays read-only. The agent's own
`data/` is out of sight, but has to exist, since the mount stands on it: leave
it in place on the host while the box runs. What cannot be mounted so stops the
start with an error, and is never skipped: a folder missing on either side, no
`AGENTS`, one that is the agent's own, a place named twice, a folder hidden or
read-only in this box. `READONLY='/agentdir/data/x'` protects what stands there
now, the other agent's `x`.

Name only what no box running at the time can replace: a folder right under the
agent's own or the other one's, with every box on either started with
`READWRITE`, so that its `/agentdir` is read-only. A box that can replace one
could put a link in its place just as this box starts, and bring in another
folder of the host.

Of the repositories in such a folder only the workspace's own has its `.git`
read-only. Another one is writable, even when the other agent's box has it
read-only, and your next `git` beside it runs what it names.
`READONLY='/agentdir/documents/.git'` protects one, where that is a folder.

A folder of the host may stand in the box twice: the workspace inside
`REPOS`, `AGENTDIR` or `AGENTS` (an agent that works in its own
`documents/`), holding them (the app's own repository), or being one of them.
It is protected at both paths: the workspace's read-only `.git` has the same
mount under `/agentdir`, and every hidden file, the workspace's and those of
`/repos`, is hidden again wherever `/repos`, `/agentdir` and `/agents` show
it. So it is in a folder of `AGENTS` that `READWRITE` puts under `/agentdir`.
`READONLY` is not followed this way: it protects the paths it names, so name
both.

A disk or a share that the host has mounted somewhere below a folder comes
into the box with it. It is searched for `.env` as the folder is, and is
read-only where the folder is. The search is part of the start: a large disk
below the workspace makes every start slower.

What is hidden or read-only stays so when you replace it while a box runs: a
`.env` saved by an editor that renames a new file into place, a `.git` made
again, a folder of `READONLY` put there anew. A mount goes with the file or
folder it stands on, so `bin/run` looks at the box's mounts every two seconds
and makes the missing ones again; until then the new one is open to the box. A
`.git` you remove and do not make again leaves its place to the box: end the
box first. A named pipe put there anew is not hidden again: start another box.

`.git` may be a file that names the repository. A folder it names in the
workspace is read-only as `.git` is (a bare clone with its worktrees around
it, `git init --separate-git-dir`), and has to lie right beside `.git`: one
further down the box could move away. A `.git` that is a link is refused,
since a mount cannot hold a link and the box could put a `.git` of its own in
its place; `bin/run` says how to write it as a file.

git takes a folder for a repository without a `.git` too, when `HEAD`,
`objects/` and `refs/` lie in it, and a box can write those, with a config of
its own. So `bin/configure` sets `safe.bareRepository=explicit` in your git,
the default from git 3.0 on: git then refuses such a folder. A bare repository
of yours has to be named from then on: `git --git-dir=. log`.

A submodule is a repository in the work tree, and a box can put a `.git` of its
own in its place. At the top of the project `git status`, `git diff`,
`git fetch` and `git pull` go into submodules by themselves, so `bin/configure`
sets `diff.ignoreSubmodules=dirty` and `fetch.recurseSubmodules=no` in your
git, and they stay out. `git status` then shows a submodule that stands at
another commit, and no longer one with changed files in it. A pull leaves the
submodule's new commits to `git submodule update`, which goes in whatever is
set. `submodule.recurse=true` in your settings lets the rest of git in again.

A `.git` the box makes in a subfolder of the workspace can be stopped by no
mount and no setting: `git` run inside that subfolder reads the config the box
wrote and runs what it names. Look at a `.git` you did not make before you run
git beside it.

At the top of the workspace, too, your git reads what a box can write where
your own `.git/config` says so: hooks in the work tree, which `core.hooksPath`
names, as husky has it, and a file of the work tree that `include.path` names.

`FRESH=1` refuses nonempty `READONLY` and `READWRITE`, since it has no host
workspace or agent folder. `FRESH=app` allows workspace folders but refuses
paths into the saved state it hides. Existing `.git` protection and
secret-file masks still apply. `READONLY` and `READWRITE` protect paths in the
box; another writable mount of the same host folder, as when the agent's
folder is the workspace too, would still allow writes through that other path.

#### Its own sign-in

A box can sign in to an account of its own instead of the shared one in
`data/`. Both ordinary and fresh modes pass each of these into the box when
it is set and not empty, by name only (`--env NAME`), so the value never
appears on a command line or in `data/`. In ordinary mode, the shared sign-in
keeps renewing itself:

| variable | for | |
|---|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | `claude` | the long-lived token of `claude setup-token`; `claude auth status` inside says `oauth_token` |
| `ANTHROPIC_API_KEY` | `claude`, `pi` | an API key of the Claude Console, used in place of a sign-in, and before `CLAUDE_CODE_OAUTH_TOKEN` when both are set; `claude auth status` inside says `api_key`. `pi --provider anthropic`. See below |
| `CODEX_API_KEY` | `codex exec` | an API key; `codex exec` sends it, beside the shared sign-in too. Codex's own screen never reads it: see below |
| `OPENAI_API_KEY` | `pi`, other tools | an API key of OpenAI, `pi --provider openai`; codex 0.167 does not sign in with it, alone or beside the shared sign-in |
| `GEMINI_API_KEY` | `pi` | an API key of Google Gemini, `pi --provider google` |
| `XAI_API_KEY` | `pi` | an API key of xAI, `pi --provider xai` |
| `DEEPSEEK_API_KEY` | `pi` | an API key of DeepSeek, `pi --provider deepseek` |
| `MOONSHOT_API_KEY` | `pi` | an API key of Moonshot AI, the Kimi models, `pi --provider moonshotai`; not Kimi For Coding's, `KIMI_API_KEY`, which is not passed |
| `GROQ_API_KEY` | `pi` | an API key of Groq, `pi --provider groq` |
| `OPENROUTER_API_KEY` | `pi` | an API key of OpenRouter, `pi --provider openrouter` |

Unset or empty, the agent uses the shared sign-in in ordinary mode; a fresh
box has no shared sign-in. `bin/self-check` says which are set, never their
values.

`ANTHROPIC_API_KEY` is the name the Anthropic SDKs read too, so a shell may
have it exported for other work. Every box started from that shell gets it:
`claude -p` then runs on the key without asking, and `claude` on its screen
asks once whether to use it (No is the default) and keeps the answer, by the
key's last 20 characters, in its `.claude.json`: `data/claude.json` in an
ordinary box, shared by every box. Visual Agency writes the answer Yes into
its account's own folder, so its agents are not asked. To keep a key out of
one box, start it with `env -u ANTHROPIC_API_KEY bin/run claude`.

`pi` has no shared sign-in in `data/`: it signs in with the keys the table
gives it, each for its own provider, and with none of them set, with the
token or not, it starts with "No models available". With `ANTHROPIC_API_KEY`,
`bin/run pi --provider anthropic --model claude-opus-5-5` runs it on that
model; inside, `pi auth check --provider groq` says `ready` once
`GROQ_API_KEY` came in. The names are pi's own (pi 1.6.0, its Providers
page); a provider of pi's not in the table, Mistral say, needs its variable
added to `bin/run`'s list first. Like `ANTHROPIC_API_KEY`, they are names
other tools read too: a shell that exports one for other work gives it to
every box it starts, and `env -u GROQ_API_KEY bin/run pi` keeps it out of
one.

Codex's own screen, `codex` with no `exec`, signs in from
`$CODEX_HOME/auth.json` and from nothing else (codex 0.167). With only
`CODEX_API_KEY` set, `codex` in an ordinary box goes on working on the shared
sign-in, and in a fresh box it shows its sign-in menu. `codex doctor` says
auth mode `api_key` in both, which is what `codex exec` would use;
`codex login status`, and `/status` on the screen, say what the screen runs
on. To put the screen on the key, sign it in with the key first, in a folder
of its own:

```bash
CODEX_API_KEY=... bin/run sh -c '
    export CODEX_HOME=$HOME/.codex-key && mkdir -p "$CODEX_HOME" &&
    printenv CODEX_API_KEY | codex login --with-api-key && exec codex'
```

`codex login` writes the key into `$CODEX_HOME/auth.json`. Without a
`CODEX_HOME` of its own that file is the shared sign-in,
`data/codex/auth.json`, and the key takes its place for every box.
`~/.codex-key` is in the box's own home: the key goes with the box, and this
Codex starts with none of the shared one's settings or history. A folder
under `~/.codex` is kept in `data/codex` instead, the key in it too. The same
command works with `bin/run-fresh`.

`--shm-size=2g` is set for Chrome/Playwright. `$PWD/.git`, `$PWD/.env`,
`~/repos` and `~/sockets` are mounted only when they exist, so a bind mount
never silently creates an empty directory in your home.

### Commit, push and pull

```bash
GIT=commit bin/run claude
```

`.git` stays read-only. A box that could write it could rewrite history, move
or delete any branch and drop your stashes, and an agent did: it rewrote
commits you had already pushed. So the host does the git work, and the box
asks. `commit`, `tag`, `push` and `pull` inside the box each connect to a
relay `bin/run` starts beside it, and the host runs a fixed script in the
workspace, for the branch checked out when the box started:

| in the box | on the host |
|---|---|
| `commit <file.patch>` | the patch applied on `HEAD` and committed; a `git format-patch` email brings its message, a plain diff takes `-m <message>` |
| `commit -m <message> <path>...` | the same, with the patch made in the box from those files; a `.patch` or `.diff` inside `/app` is such a file, and a folder is refused |
| `tag <name>` | a new tag on `HEAD`; `tag -m <message> <name>` makes an annotated one |
| `push` | `git push --no-follow-tags origin refs/heads/<branch>:refs/heads/<branch>`, and with it the tags `tag` made in this box |
| `pull` | `git fetch` of `<branch>` into `origin/<branch>`, then `git merge` |

One patch, one commit. The host applies it to a scratch index on `HEAD`, so
your working tree is not changed, and of your staging only the paths of the
commit, which are set to it: the files
already hold the change, and the patch is what gets recorded. Commits are
yours: your `user.name`. Your hooks do not run, for `commit`, `push` or
`pull`: a hook is a file of the work tree (husky's `.husky/`) or runs one
(`npm test`), the box writes the work tree, and the host would run the box's
code as you. What a hook checks, the agent runs in the box, or you run before
you take its work. A patch that does not apply to `HEAD` as it is now is
refused, and so is one touching a file the box sees masked (`.env`, `MASK`),
or one that adds or changes a submodule entry or `.gitmodules`: the folder of
a submodule is a repository the box writes, and your git would read its
config. Submodules are yours to commit and to push: none of the four goes into
one, whatever `submodule.recurse` and `push.recurseSubmodules` say in your
settings.
From paths, the agent names every file, new, changed or deleted. A name is
taken as it is, `src/[id].vue` for that one file, and a link is a file whatever
it leads to; no globs, no `-a`. No force, no other branch, no amend, rebase or
reset: there is no command for them. If you switch the branch on the host,
`commit`, `tag` and `pull` refuse until you switch back. They refuse as well
while a merge, a cherry-pick, a revert or a `git am` of yours is under way
there: finish it or undo it first.

`tag` puts a new tag on the commit the branch is at, and the next `push` sends
it to origin with the branch: `commit`, `tag v1.2.3`, `push` is a release from
the box. A name that is taken on another commit is refused, and there is no
way to move or delete a tag. `push` sends the tags made by `tag` in this box
and no others. A tag you made yourself stays yours to push, unless the agent
asks for one of its name on the same commit: that one counts as made. Where a
pushed tag starts a release in CI, the agent can start one: that is what `tag`
is for.

`pull` merges on the host: a fast-forward or a merge commit goes through. A
conflict does not. `pull` undoes the merge, lists the files, tells the agent
to stop and ask you, and exits 2. A rejected push (the remote moved on) comes
back to the agent as git printed it; `pull` and a second `push` follow.

`git commit`, `git push` and `git pull` in the box say which command to run
instead, and so does `git tag` when it would make or delete one; listing tags
is plain git. The relays end with the box; after a bare `kill -9` of
`bin/run` they stay, as the box does.

What it needs:

- a branch checked out on the host; `bin/run` stops on a detached HEAD;
- `socat` and `git` on the host (`bin/configure` installs them);
- `.git` as a folder of the workspace, not the file of a linked worktree or
  a submodule checkout, and a remote named `origin`;
- a push and a fetch that work from your terminal with no passphrase typed:
  the relays have no terminal to ask on. ssh-agent covers it.

### All traffic through Tor or your server

```bash
TOR=1 bin/run claude             # through Tor
PROXY=tor bin/run claude         # same as TOR=1
PROXY=me@my-vps bin/run claude   # through your server, over ssh
```

The box then has one way to the network, and no other. `bin/run` makes a
podman network for this run alone, `--internal`: no route leads out of it
and it has no DNS. On it stand the box and a gateway, a second container of
the same image, which is also on podman's own network and is the only one
of the two that reaches out: through Tor, or through `ssh -D` to your
server, with Privoxy in front of either. The box gets `http_proxy`,
`https_proxy` and `all_proxy` (and their capitals) pointed at Privoxy,
`NODE_USE_ENV_PROXY=1` for Node's own `fetch`, and `AI_BOX_PROXY` set to
`tor` or `ssh`.

What follows from it:

- What honours the proxy variables works as before: `curl`, `git` over
  HTTPS, `npm`, `pip`, the agent CLIs, Chrome, the inner engine's pulls.
  Names are resolved at the far end, by Tor or by your server.
- What does not honour them fails at once and goes nowhere else: `git` over
  ssh, a name looked up in the box, UDP and `ping`. Nothing falls back to
  the direct way.
- The host's services and your LAN are out of reach, `host.containers.internal`
  among them, and the default `~/sockets` is not mounted: a service of the
  host would be a way out past the gateway. `SOCKETS=<dir>` still mounts
  one, by name.
- `GIT=commit` stays what it is: a push or a pull from the box is the host's
  own, on the host's connection and from its address, not through the
  gateway. `bin/run` says so at the start.
- The box starts once the way is open: Tor bootstrapped (it starts from
  nothing each time, which takes a few seconds; where the relays it picked do
  not answer, it is started again after 40 seconds with others), or ssh logged
  in. `bin/run` shows the wait as it goes, on one line cut to the
  terminal's width: the gateway's step, Tor's percent, the seconds so far,
  then `open in N s`. If the way does not open within two minutes of the
  gateway's start, `bin/run` stops with the gateway's last lines.
- When Tor, ssh or Privoxy ends, the gateway ends, and every connection of
  the box fails from then on. A lost ssh connection is made again after
  5 seconds; one that fails the first time ends the start.
- Some services refuse Tor or ask it for a captcha, and an account signed in
  from ever-changing exit addresses may be asked to prove itself. Your own
  server keeps one address.
- `ipinfo` and `speedtest` in the box show the way out as the box has it:
  with `PROXY=tor` the exit's address, whether Tor knows it as one, its
  country and network, and how fast Tor is at that moment. A service that
  refuses the exit is named, with its answer, on the line that failed.
- `bin/build` tries `PROXY=tor` in its last step, `bin/self-check --deep`:
  a box that reaches no address and looks up no name around the gateway,
  and that Tor's own check, `check.torproject.org`, sees coming from Tor.
  An answer lost in Tor is asked for again through a new gateway, three times
  in all. It adds the time Tor takes to open, and needs Tor's network: on a
  host that cannot reach it the build fails there with the gateway's last line,
  and the previous image stays `ai-box`. `PROXY=<server>` is not tried.

Through your server, the gateway runs `ssh` with your `~/.ssh` read-only
and your ssh-agent when one runs; the box sees neither, only Privoxy's port.
The box then reaches what your server reaches, as a program started there
would: the server's own network, and what listens on its 127.0.0.1.
It needs:

- `ssh` on the host: the login name is the one `ssh -G` resolves there;
- the server's host key in your `known_hosts`: the gateway asks nothing;
- a login with no passphrase typed: a key the ssh-agent holds, or one with
  none;
- `AllowTcpForwarding` on the server (OpenSSH's default).

The gateway and its network go when `bin/run` ends, also when it is ended
by a signal and killed a moment later. After a bare `kill -9` of `bin/run`
they stay, as the box does, which keeps its way out; once that box has
ended, the next start with `PROXY` or `TOR` removes them.

### The video card

```bash
GPU=1 bin/run claude
```

The box gets the host's video card to draw and compute on: OpenGL, a
browser's WebGL, Vulkan. What goes in is the card's render nodes,
`/dev/dri/renderD*`, each that opens for you, and never `/dev/dri/card*`,
which holds the screen. In the box `AI_BOX_GPU=1` says so. Where the host has
no card, or one closed to you, `bin/run` warns and the box starts without.

With an AMD card `/dev/kfd` goes in too, where it opens for you: ROCm computes
through it, and so does what is built on ROCm: HIP, its OpenCL, PyTorch,
Blender's Cycles. It is one node for all of the host's cards, and opens none
whose render node is not in the box. Where it is closed, a warning says so and
the box has the card without ROCm.

`bin/self-check` says whether these nodes open. Most hosts keep them for the
group `render`. This opens them to every account of the host, at once and
after every reboot:

```bash
printf '%s\n' 'SUBSYSTEM=="drm", KERNEL=="renderD*", MODE="0666"' 'SUBSYSTEM=="kfd", MODE="0666"' | sudo tee /etc/udev/rules.d/70-render-node.rules
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=drm --subsystem-match=kfd --sysname-match='renderD*' --sysname-match=kfd
```

`sudo usermod -aG render $USER` opens them to you alone, from your next login
on, but then the box gets your groups too, as said below.

- **The host's kernel.** A program in the box talks to the card's driver,
  which is a part of that kernel: a fault in it is a way out of the box, and
  a program that hangs the card hangs it for everyone who uses it. `/dev/kfd`
  opens more of that driver.
- **Your groups.** Where the card opens for you by a group, the box has every
  group you have on the host, since podman leaves it all of them or none. A
  file or a socket in a mounted folder that one of them opens is then open to
  the box. With the rule above it has none of them. `/dev/kfd` alone brings
  none in: where it opens by a group and the card without one, it stays closed
  in the box until the rule opens it too.
- **Memory.** What a program takes on an AMD card built into the processor is
  the host's RAM, up to half of it, and no limit of the box counts it.
- **Drivers.** The image has OpenGL for AMD and Intel cards. Vulkan is
  `apt-install mesa-vulkan-drivers`, 136 MB; HIP is
  `apt-install libamdhip64-7`, 230 MB. CUDA needs more of the host than these
  nodes, and `GPU=1` does not give it.
- **A headless Chrome** takes the card only when told to:
  `--use-angle=gl-egl --ignore-gpu-blocklist`, both.

### Where the box keeps its state

Everything the box keeps between runs lives in this repo, under `data/`:

```
data/claude/  data/claude.json     the agents' state and logins, one for all boxes
data/codex/   data/codex.json
data/images/                       shared image store, for inner docker run
data/extras/                       browsers, whisper model, Chrome, agent CLIs
data/refresh                       the ISO week of the last image build
data/cut-off-boxes                 the boxes a build will remove, and since when it names them
data/logs/                         each build's output; run.log, every bin/run's podman command;
                                   three months of both are kept
```

The names lose their leading dots on this side of the mount -- nothing here is
hidden from the person who owns it, and `ls data/` should show what the box is
keeping. They arrive as `~/.claude` and `~/.codex` inside the box.

`data/logs` keeps three months, this one and the two before it. `run.log`
holds the current month: at the first start of a month `bin/run` moves the
lines of the months before to `run-<year>-<month>.log`, a file for each. A
build removes the build logs and the months that are older, by the month in
their names; nothing else in the folder is touched.

Codex's background server keeps its own program in `data/codex/packages`, about
480 MB a version: the current one and the one before. It deletes the older
ones itself as it updates, going by a time that `stat` prints. So the image's
`stat` is GNU's: with the Rust one of Ubuntu 26.04, which prints that time
wrong, no version is ever deleted.

This is not an app you install once. You pull the repo and rebuild it, often
more than once a day, so its state belongs beside the tree it was built from:
one directory holds all of it, and `bin/clean --remove-data` is the whole
reset. `data/` is gitignored, and `.dockerignore` keeps it out of the build
context.

One box sees all of it: a box started on the ai-box checkout itself has
`data/` at `/app/data`, read-write, as part of its workspace: the logins,
the host's copy of `data/extras` (not the overlay), the image store, the
logs. An agent at work there edits the launcher too, so it is trusted with
the host either way. `FRESH=app` hides `data/` from such a box.

The path is anchored to the scripts, not to `$PWD`, so `bin/run` from any
workspace finds the same state. Two clones are two boxes: separate logins,
separate image stores. The image is one for both: each builds and starts
`ai-box`, so a build in one clone is the image the other starts next,
beside the `data/extras` its own last build filled, and it clears away the
other's previous image. Two builds take turns, in one clone or in two. Build
in the clone you start boxes from. Deleting a clone deletes its state with it
-- and a fresh clone starts logged out, so keep the clone you use.

The other side of state living in an ignored directory: `git clean -xdf` in
this repo takes it, but for the image store, where it stops, and `bin/clean
--remove-data` takes all of it. The logins, the images and `data/extras`, about
4 GB, can be had again; the agents' sessions and memory cannot. `bin/clean`
alone leaves `data/` as it is, and so do `git pull` and a rebuild, the daily
path.

Either way `bin/clean` removes the image `ai-box`, and deletes nothing while a
box is there, of this clone or another, open or cut off: an agent works in it,
or left its work in it. It names each with its folder. `podman stop` ends one
that runs; `podman rm` deletes one that was cut off, once its work is taken
out ([What a build removes](#what-a-build-removes)).

### Browsers, model and agent CLIs

They are not in the image. Playwright's browsers, Cypress's Electron, the
whisper model, Chrome and the three agent CLIs are 3.5 GB of the 6 the image
used to be, and they change at their own pace: the CLIs daily, the rest
weekly or less. So they live in `data/extras`, each under its version:

```
data/extras/
  versions          what is here, name=version, as in /etc/ai-box/versions
  ms-playwright/    ubuntu26.04/, a folder for each Ubuntu release, whose
                    WebKit is built for it; in it chromium-1260/ with its
                    headless shell, firefox-1589/, webkit-2413/, and
                    1.61.1's chromium-1228/ with its own
  cypress/          16.6.0/
  huggingface/      the whisper model
  chrome/           159.0.8154.112-1/, current -> 159.0.8154.112-1
  npm/              2.1.353-0.179.0-0.3.353-1.10.0/ (claude-code, codex,
                    claude-agent-sdk and pi), current -> ...
```

- **`bin/build` fills it**, at the end, by running `extras-fill` in the new
  image, and writes its whole output to `data/logs/build-<time>.log`. What
  is there at the right version costs nothing: a daily build installs a new
  Claude, Codex, Agent SDK or pi beside the old ones, moves `npm/current`, and
  the image itself, unchanged, is not copied again. The first build of a week
  also takes a new Chrome. Each entry is checked (a real launch, a real
  transcription, `--version`, an import): the agent CLIs, the SDK and Chrome
  before they are renamed into place, the browsers and the model right after
  their own tools have put them there.
- **`bin/run` mounts it** at `/opt/extras` as an overlay (`:O`): the host's
  folder is not written through it, and what a box writes there -- a
  project's own `npx playwright install` -- ends with it. Without the agent
  CLIs `bin/run` stops and says to run `bin/build`; without the rest it starts
  with a warning, since the fill installs the agents first. A box sees the
  folder as it was when it started: what a later fill adds is listed but
  cannot be opened, so `bin/build` names the running boxes to restart.
- **Inside, nothing moved.** `claude`, `codex` and `pi` are on the `PATH`;
  `PLAYWRIGHT_BROWSERS_PATH`, `CYPRESS_CACHE_FOLDER` and `HF_HOME` point into
  `/opt/extras`; `/opt/google/chrome` and `/usr/bin/google-chrome` lead there.
  `google-chrome` and `transcribe` say "run bin/build" when their part is
  missing.
- **The Claude Agent SDK** is on no module path: a program imports it by
  its full path,
  `/opt/extras/npm/current/lib/node_modules/@anthropic-ai/claude-agent-sdk/sdk.mjs`.
  It comes without its own Claude Code, 380 MB: the program gives it the
  box's, `pathToClaudeCodeExecutable: '/opt/extras/npm/current/bin/claude'`.
  Without that option `query()` stops at once: "Claude Code native binary for
  linux-x64 not found".
- **pi** keeps its settings and sessions in `~/.pi`, which starts empty in
  every box and ends with it: `pi -c` finds no session of an earlier box.
  Its file search takes the image's `rg` and `fdfind` (Ubuntu's fd-find),
  so it downloads neither into it.
- **Old versions** stay three days after they stop being current, for boxes
  started before the fill, then the next build removes them, one with nothing
  new to fill too. `KEEP_DAYS=7 bin/build` keeps them seven.

The design and its reasons: [notes/extras.md](../notes/extras.md).

### Limits on the box

The inner engine has no cgroups of its own, so nothing inside the box can
limit itself. `bin/run` limits the box as a whole instead, through whatever
cgroup controllers systemd has delegated to your session (`bin/self-check`
reports which):

| variable | default | |
|---|---|---|
| `PIDS` | 4096 | `--pids-limit`; a fork bomb inside stops here |
| `MEMORY` | three quarters of the host's RAM | `--memory` and `--memory-swap`, the same value: all the box gets, with no swap past it; there the kernel ends a program in the box |
| `CPUS` | unlimited | `--cpus` |

Set one to `0` to lift it. A limit whose controller is not delegated is
left out without a word, and the box starts all the same: `bin/self-check`
says which are delegated. `bin/self-check --deep` reads the limits from
inside a box: each delegated one must have arrived, the memory one with no
swap past it.

Together, all your boxes on a machine have one more limit: three quarters of
its RAM. Several boxes, each under its own, can fill the RAM between them,
and then the whole machine stands still, ssh included. So they stand in one
slice of your systemd session, `aibox.slice`, and the limit is the slice's:
when the boxes reach it, the kernel ends the largest program in one of them,
and the last quarter of the RAM stays the host's. The boxes may stand still
for some seconds before that; the machine does not.

```bash
systemctl --user status aibox.slice
                   # the boxes, and the memory they use together
sudo journalctl -k -g 'Killed process'
                   # what the kernel has ended, and when
systemctl --user set-property aibox.slice MemoryMax=50G
                   # another limit for all of them, a size or a percentage
                   # of the RAM: at once, and after every reboot
```

A box given more than that by `MEMORY`, or `MEMORY=0`, stands outside the
slice: it has what you named, and the others keep their limit.

A box also has a limit on the host's UDP ports. One program on the host
carries its network, `pasta` with podman 5 and `slirp4netns` with podman 4,
and holds a port there for each conversation of the box, a name lookup too,
until it has been silent for a while. With no limit one box can take all
28,232, and then no program on the host or in another box can look up a name.
So podman starts the two by way of `files/bin.podman/`, with a limit of open
files:

| | open files at most | a silent port comes back after | lookups a second, for hours |
|---|---|---|---|
| `slirp4netns` | 4096 | 10 s after an answered lookup, 4 minutes otherwise | 400 |
| `pasta` | 16384 | 3 minutes | 90 |

A TCP connection takes one of them as well, two with `pasta`. A box at its
limit opens nothing new and looks up no name until older conversations of its
own end; the host and the other boxes keep their ports. Several at their limit
at once could still take them all: seven boxes, or two with `pasta`. With
`PROXY` a box has no way out of its own, and the gateway has no such limit.
`bin/self-check --deep` reads the limit of a box that runs.

`bin/run` also puts a real init at PID 1 (`--init`, Podman's own
`catatonit`) whenever the host has it, so orphaned processes are reaped and
`podman stop` ends the box at once.

### The box ends with `bin/run`

`podman run` is only a client: the container runs under `conmon`, and a
`podman run` that is killed leaves it running. So `bin/run` keeps podman in
the background and, on SIGHUP, SIGTERM or SIGINT (the terminal closed, a
`kill`, Visual Agency ending an agent), stops the container: SIGTERM to its
init, SIGKILL 3 s later. The stop is detached from `bin/run`, so it finishes
even when `bin/run` is killed meanwhile, as Visual Agency does 3 s after its
SIGTERM. The box's exit status is `bin/run`'s.

`bin/run` ends as soon as the box has: the container is removed after it,
detached too, with the gateway and its network under `PROXY`. A removal
deletes all the box wrote outside its mounts, its own containers' images
among them: under a second for most boxes, half a minute for one that ran
for days. With `podman run --rm` the terminal stayed open for all of it,
keys echoed and Ctrl-C lost on a box already gone.

Two things `bin/run` cannot catch. A bare SIGKILL leaves the box running:
`podman stop` ends it. A power cut ends every box, and none is removed. Such a
box stays in `podman ps -a` with all it wrote, until a build removes it.

### What a build removes

A build that has passed its checks removes, of podman's store on the host, what
no box uses:

- **the previous images**, with their build steps. One a box still uses stays,
  and the next build tries again;
- **a box that was not removed**, a week after a build first named it. Until
  then what its agent wrote in it can be taken out:
  `podman cp <box>:/home/ubuntu/x .`;
- **what a build stopped half way left**, a day after: a container for each of
  its steps, which hold the images of all of them. Ctrl-C leaves them too.

Your other containers, images and builds stay as they are. The end of the
build's output names what is removed and what is kept, each box with its folder
and the day it goes, and the space that came free.

### Helpers on the `PATH`

`files/bin/` is installed to `~/bin` inside the box, so these are just there:

| | |
|---|---|
| `hwdata` | CPU, memory and disks of the host underneath |
| `diskusage` | one CSV row per real filesystem: inodes, bytes, percentages |
| `diskusage-warn` | the same, filtered to whatever is over 85% |
| `now` | timestamp, for pasting into notes |
| `diskperf` | how fast the disk under `$PWD` writes: two 400 MB files, removed after |
| `ipinfo` | the address the internet sees the box at: a Tor exit or not, where it is, whose network; asks check.torproject.org and ipinfo.io |
| `speedtest` | how fast the box's way out is: latency, then download and upload, 10 s each, at most 100 MB down and 1 GB up, against speed.cloudflare.com |
| `showhomedir` | what the box's home holds |
| `g` | recursive `ag` search: `g pattern` |
| `templ` | the skeleton these scripts start from: `templ > new && vi new` |
| `extras-fill` | fills `/opt/extras`; `bin/build` runs it with `data/extras` mounted writable |
| `commit` | one patch, one commit, through the host: `commit <file.patch>` or `commit -m <message> <path>...`; a `GIT=commit` box only |
| `tag` | a new tag on the commit the branch is at, through the host: `tag <name>` or `tag -m <message> <name>`; a `GIT=commit` box only |
| `push` | push the branch the box was started on, and the tags made by `tag`, through the host; a `GIT=commit` box only |
| `pull` | fetch that branch and merge it, on the host; stops on a conflict; a `GIT=commit` box only |
| `git` | git itself, except that `git commit`, `push`, `pull` and a `git tag` that makes one point at the four above in a `GIT=commit` box |

`hwdata` reports what it can: `parted` is not in the image, so the partition
table check is skipped. `g` with no argument wants an X clipboard the image does
not have and says so. Scripts that only make sense on a real host -- `netdata`,
`osdata`, `showmyip`, `showufw` -- live in `files/bin.host/` and are not copied
into the image.

Two more, from `files/bin.ai/`, are in `/usr/local/bin`: `tts [--voice NAME]
<out.mp3> <text|->` speaks a text into a file through the Edge voices (it
needs the network), and `transcribe <file>...` turns the speech of an audio or
video file into text, with `--plain`, `--lang` and `--model`.

### Installing a package

There is no sudo in the box. Ubuntu's packages install with `apt-install`:

```bash
apt-install ffmpeg imagemagick
```

It runs `apt-get update`, then `apt-get install -y --no-install-recommends`,
as root, and nothing else. It is the box's one way to root, so it takes
package names alone (an option, a file, a version, or a name ending in `-`,
which apt-get reads as "remove", is refused) and drops the caller's
environment before apt-get starts, keeping only the proxy `PROXY` gave the
box: `APT_CONFIG` alone would hand apt-get a hook to run as root. A name that
no package has is an error; apt-get by itself takes the dot in `node.js` for a
pattern, and installs all that matches. It is a small C program with the setuid
bit, `files/apt-install.c`, since Linux ignores the bit on a script.

- What it installs lands in the box's own `/usr`, `/etc` and `/var` and ends
  with the box. A tool every box needs belongs in the Dockerfile.
- The image keeps no package lists, so the first `apt-install` in a box
  fetches them, about 28 MB.
- Root in the box is not root on the host: it is the first id of your
  `/etc/subuid` range, with the box's capabilities and no more (no mounts,
  no network settings); apt-install starts apt-get in `/`, away from
  `/app`. The install scripts of Ubuntu's signed packages run as that root,
  and a package may bring a setuid program of its own into the box.
- Agents learn of it two ways: Claude Code reads `/etc/claude-code/CLAUDE.md`
  in every session, and that file says so; and `sudo` in the box is a script
  that answers `sudo apt-get install x` with `apt-install x`.

There is no database server in the image. MySQL, Redis and MinIO run as
containers, and `bin/images mysql:8.0 redis:7 minio/minio` on the host puts
their images in the shared store so `docker run` inside needs no pull.

## Running containers inside it

`bin/run` used to be `docker run --rm -it a`, and `docker` inside it did not
work: the image installs `dockerd`, but `dockerd` needs `--privileged`, and
`--privileged` is host-root-equivalent. Binding `/var/run/docker.sock` was the
other usual answer, and that is worse — the containers are then siblings on the
host, they outlive the environment, and `--rm` stops meaning anything.

The environment now runs under **rootless Podman** and the engine *inside* it is
Podman too -- Ubuntu 26.04's `podman` 5.7 and `podman-compose` 1.5.
`podman-docker` provides a real `docker` command, so nothing you type
changes.

## Why this clears every constraint at once

The decisive property is that **Podman has no daemon**. Docker-in-Docker spends
its first second booting `dockerd` — the old entrypoint polled for it for up to
ten seconds. With nothing to boot, that whole phase disappears, which is how the
environment opens in a quarter of a second while still giving you a working
`docker`.

| requirement | result |
|---|---|
| `docker run` inside | works |
| `docker build` inside | works |
| `docker compose` inside | works — services up, published ports reachable, and services resolve each other by name |
| opens in < 1 s | **0.25–0.40 s** (5-run spread on a from-scratch build), well under budget; `bin/self-check --deep` times it |
| terminated ⇒ environment gone | SIGKILL with 2 inner containers, 3 inner images and 220 MB of nested state: host storage byte-identical, no stray mounts, no leftover netns, no held ports, workspace untouched |
| no `--privileged`, no docker socket | neither appears; the sandbox is rootless and unprivileged, and no capabilities are added |

Bonus: files you create in `/app` come back owned by **you**, not by `root`.
`ubuntu` inside is your own uid outside.

## What had to change

**`Dockerfile`** — `docker-ce`/`containerd.io` out, `podman` + `podman-docker` +
`podman-compose` in, plus four things that are easy to miss:

- `netavark`, `aardvark-dns`, `nftables` are **Recommends**. The image builds
  with `--no-install-recommends`, so they were silently absent, and the failure
  mode is not obvious: compose comes up and published ports work, but services
  cannot resolve each other by name. `aardvark-dns` is that resolver; netavark
  shells out to `nft`.
- `setcap cap_setuid+ep` on `newuidmap` and `cap_setgid+ep` on `newgidmap`. Ubuntu ships them
  setuid-root, Fedora ships them with file capabilities, and **only the
  capability form can write a nested `uid_map`**. Without it the inner `docker`
  dies with `newuidmap: ... Operation not permitted`.
- `/etc/subuid` + `/etc/subgid` for `ubuntu`, carved out of the range the outer
  rootless container already maps.
- The nesting config goes in `/etc/containers/containers.conf.d/`, **not** over
  `/etc/containers/containers.conf` — replacing that file discards the distro's
  own settings, including where Podman looks for `netavark`.

`usermod -aG docker ubuntu` is gone: there is no daemon and no socket, and
membership in a `docker` group was itself root-equivalent.

**`files/docker-entrypoint`** — nothing to start and no poll loop to wait
through; `DOCKER_DIND` is gone. It now creates `/run/user/1000` before dropping
privileges, because an inner engine with no runtime directory of its own drops
a pause-process file into `$PWD` — straight into your mounted workspace.
Until it drops them it runs as root, so the image starts it on the system's
`PATH`, not on the box's, which begins with two folders a box can write; the
program it starts gets the box's `PATH` back.

**`bin/run`** — `podman run` with the flags that make nesting work. Each is
there for one specific reason; see the comments in the script.

**`bin/build`** — `docker build` → `podman build`. BuildKit's cache mounts,
`--mount=type=cache`, work unchanged.

## Two things that behave differently

- **No cgroup limits inside.** `docker run --memory=...` in the environment is a
  no-op, because the sandbox's `/sys/fs/cgroup` is read-only. Limit the
  environment as a whole from outside instead.
- **`docker buildx` is gone.** It was only ever called to print its version.
  `docker build` and `docker compose` are unaffected.

## One of each

There used to be four Chromiums in the image and two ImageMagicks. Now:

- **One Chrome.** `google-chrome-stable`, unpacked into `data/extras/chrome`,
  is it. Puppeteer is pointed at it with
  `PUPPETEER_EXECUTABLE_PATH` instead of downloading its own copy, which is the
  same browser a couple of patch releases behind. `puppeteer.launch()` needs no
  argument; `extras-fill` asserts `executablePath()` resolves there.
- **One Chromium for Playwright, with its headless shell.** A plain
  `chromium.launch()` starts the shell, a 282 MB build whose only job is to be
  the headless one; `channel: 'chromium'` starts the full browser's headless
  mode. Both are there, so a project's own config runs as it is. The shell
  was left out while the browsers were in the image, copied with every new
  one; in `data/extras` it is stored once.
- **One older Chromium, for a project with its own Playwright.** A suite that
  runs the `@playwright/test` its lockfile pins needs that release's Chromium
  (`PLAYWRIGHT_PINNED_VERSION`): the full browser for `channel: 'chromium'`,
  379 MB, and the headless shell for a plain launch, 262 MB.
- **One ImageMagick, version 7.** The apt package (version 6) is gone. `magick`
  is the AppImage; the legacy names — `convert`, `identify`, `mogrify`,
  `composite`, `montage`, `compare` — are a wrapper that runs `magick <name>`,
  so each is the same ImageMagick as `magick`. `convert` still works, with
  upstream's one-line deprecation warning on stderr. (The AppImage's own
  launcher only tells the names apart under FUSE, which the box does not have.)
  The AppImage unpacks its folders for their owner alone, and in the build
  that is root: the build opens them to every user, and tries each of the
  probes as `ubuntu`, the user of the box.

That was 925 MB measured — 652 + 262 + 11 — off the image as it then was.
Since then all the browsers have left it: with Cypress's Electron (679 MB),
Firefox and WebKit (595 MB) and the whisper model they live in `data/extras`
([Browsers, model and agent CLIs](#browsers-model-and-agent-clis)), so none
of them is in the copy `bin/build` makes of the image.

`seccomp=unconfined` on the sandbox is worth knowing about: the inner runtime
calls `sethostname(2)`, which the default profile blocks. It widens the syscall
surface, but the sandbox is still rootless and user-namespaced — this is not
host root. A narrow custom profile adding just `sethostname` would recover most
of it; ai-box ships none, and the box runs with no seccomp filter at all.
`unmask=ALL` is in the same category: the inner runtime mounts a fresh
`/proc` for every container it starts, and the kernel refuses that while any
part of the box's own `/proc` is masked, so a narrower unmask is not enough.
ai-box adds one way to the box's own root, `apt-install`, and it only
installs Ubuntu's packages ([Installing a package](#installing-a-package)).
The box also has full outbound network; the agent needs registries and APIs.
That reaches the host's own services too, those that listen beyond
127.0.0.1 (`host.containers.internal`), your LAN, and on a cloud machine its
metadata address. `PROXY` takes all of it away but the one way out it names
([All traffic through Tor or your server](#all-traffic-through-tor-or-your-server)).
Podman also copies the host's `/etc/hosts` into the box:
the names you gave the machines of your network are readable there, and
resolve.

### What the image was built with

Six versions are pinned as build arguments (Node, Playwright, Puppeteer,
Cypress, ImageMagick, oxipng), each declared just above the step that uses
it, so a bump rebuilds the image from that step on and leaves the package
layer alone. They move only by hand: nothing bumps them and nothing reminds
of them. A seventh is in the Dockerfile itself: the older Playwright whose
Chromium is kept for projects that pin it (`PLAYWRIGHT_PINNED_VERSION`). Everything else -- the Python and npm libraries,
phpredis, Composer, yt-dlp, tailcat, ast-grep, Chrome, three agent CLIs and the Claude
Agent SDK -- asks its upstream for the current release at build time, so two
builds a week apart differ. Each layer records what it resolved in `/etc/ai-box/versions`;
`extras-fill` records Chrome, the browsers, the model, the CLIs and the SDK in
`/opt/extras/versions`, in the same format. `bin/self-check --versions` prints
both. `bin/self-check --deep` starts every tool of the first file in a box, as
the box's user, for the build tries most of them as root: a tool recorded
there has its probe in `bin/self-check`, or the check says which has none.
Every download the Dockerfile and the fill make themselves is
checksum-verified (Node, Composer, yt-dlp, oxipng, tailcat, ast-grep, ImageMagick, Chrome);
phpredis, Playwright's browsers, Cypress and the model come by their own
tools. The checksum comes from the same publisher as the artifact: that guards against corruption and torn releases, not against a
compromised upstream. Chrome's goes one step further: its package list is
checked against the repository's signed Release, and the signature against
the fingerprint of Google's key written in the Dockerfile and in
`extras-fill`. npm, pip and apt add their own registry-side integrity
checks on top.

## Faster inner runs

Inner `docker run <image>` pulls by default. Pre-seed a read-only store on the
host and `bin/run` mounts it automatically:

```bash
podman --root "$PWD/data/images" pull alpine:latest python:3.12-slim
```

(from the root of this repo -- `--root` wants an absolute path)

Inner containers then start with no pull and no network.

The store is mounted read-write, not read-only. Building FROM an image that
lives only in it makes the inner engine create and remove a transient
mountpoint inside the store, and read-only turns every such `docker build` into
`removing mount point ...: read-only file system`. The inner engine writes
only those transient mountpoints and leaves the images untouched; the mount
itself does not hold a box to that. A process in one box can change the
layers another box runs, so the store is as trusted as the least trusted
agent you start.
