# ai-box

An ephemeral environment for coding agents: `bin/build` makes the image,
`bin/run` starts an agent in a box on the current directory. How it works is in
[docs/README.md](docs/README.md); audits and working notes are in
[notes/](notes/).

## The safest way is the default

What protects the host is on without being asked for; what gives the box
more is an option the author names when starting it. A change that widens
what a box reaches by default is said before it is made, with the narrower
way beside it.

## Checks

- `.github/workflows/lint.yml` runs on every push: `bash -n` and shellcheck
  over the bash scripts, the same over the scripts `bin/run` and
  `bin/self-check` write at run time (each quoted heredoc, read on its own),
  hadolint, `node --check` and the python compile, the executable bits, and
  the rules linter over the node scripts. A script whose first line none of
  these steps reads fails the run.
- The acceptance test is `bin/build` on a real host, whose last step is
  `bin/self-check --deep`; the image is too big for CI.
- `bin/clean` is the rulebook's (PROJ-32) with guards of its own, each with its
  reason beside it: a newer copy keeps them. It is tried in a throwaway clone,
  never in a checkout in use: it deletes all that is not committed, an agent's
  work too, and with `--remove-data` also `data/`, every agent's sessions,
  memory and sign-ins.

## A box opens in under a second

The limit covers all `bin/run` does until the first program in the box runs.
A check added there is timed against the script without it, starts in turn,
and its cost is said with the change. `bin/self-check --deep` says when a
start goes over.

## The Dockerfile

Podman caches a build step by its exact text, and every new image gets a full
copy, about 2.5 GB, for `bin/run`'s id mapping. A re-indent, or an edit under
`files/`, rebuilds from that step on. Leave the Dockerfile's layout alone
unless the change needs it, and say when a change will rebuild the image.

<!-- rules: begin https://github.com/vbarbarosh/rules 5576f675673c09df36a9c850cd42188c72babcbf 2026-12-29 -->

## Rules

Every change follows the rulebook,
https://vbarbarosh.github.io/rules/docs/rules.html (the repository
vbarbarosh/rules): read the rules that touch your change before you make it,
as they stand that day, for they change.

Its guides say how to work. Read them before your first change:

- [Consequences first](https://github.com/vbarbarosh/rules/blob/5576f675673c09df36a9c850cd42188c72babcbf/agents/consequences_first.md):
  what a change leads to is looked at before the first edit.
- [One example, all cases](https://github.com/vbarbarosh/rules/blob/5576f675673c09df36a9c850cd42188c72babcbf/agents/one_example_all_cases.md):
  a request that shows one case is about every case like it.
- [Every state before done](https://github.com/vbarbarosh/rules/blob/5576f675673c09df36a9c850cd42188c72babcbf/agents/every_state_before_done.md):
  a screen is tried with every text and value it can get.
- [Every point of view](https://github.com/vbarbarosh/rules/blob/5576f675673c09df36a9c850cd42188c72babcbf/agents/every_point_of_view.md):
  what the user, the builder and an attacker each see in one task.
- [Data as a picture](https://github.com/vbarbarosh/rules/blob/5576f675673c09df36a9c850cd42188c72babcbf/agents/data_as_a_picture.md):
  which diagram a reply gives its data.
- [Fixing](https://github.com/vbarbarosh/rules/blob/5576f675673c09df36a9c850cd42188c72babcbf/agents/fixing.md):
  the failure happens on demand before the fix, and the fix goes to its cause.
- [Review before the commit](https://github.com/vbarbarosh/rules/blob/5576f675673c09df36a9c850cd42188c72babcbf/agents/review_before_commit.md):
  the diff is read against the rules of its files.
- [Keep the changelog](https://github.com/vbarbarosh/rules/blob/5576f675673c09df36a9c850cd42188c72babcbf/agents/keep_the_changelog.md):
  for a project with releases; ai-box has none.

## Rule groups

Apply:

- **CORE** all: CORE-01 to CORE-04.
- **NAME, VAR, FN, FLOW** all, over the bash, node and python scripts alike.
- **FMT** all over the node scripts; by hand where a rule reaches bash.
- **FILE** for the two node executables, `bin/usage` and `files/bin.ai/tts`:
  FILE-02 to FILE-16, FILE-19, FILE-25, FILE-26. Not FILE-01, FILE-18,
  FILE-20, FILE-21, FILE-23, FILE-24: ai-box has no library module. Not
  FILE-17: it is the rulebook's own module format (LINT-07 leaves it to the
  project; ai-box's node scripts are CommonJS). FILE-27 concerns PHP
  classes, which ai-box has none of.
- **PROJ** PROJ-01, PROJ-02, PROJ-05, PROJ-12 to PROJ-24, PROJ-26 to
  PROJ-28 and PROJ-30 to PROJ-33. Exclude PROJ-03 (no node project), PROJ-04
  (the build makes an image, no `build/` or `dist/`), PROJ-06 (ai-box reads
  no environment file), PROJ-07 to PROJ-11 (no `config/`, `src/`, unit tests
  or `tests/`), PROJ-25 (no website), PROJ-29 (no demos). Of PROJ-14's files,
  not `.env.example`, `package.json` or `CHANGELOG.md`: ai-box reads no
  environment file, is no node project and has no releases.
- **GIT** GIT-01 to GIT-05. Not GIT-06: a changelog is for a project with
  releases.
- **DOC** DOC-06 to DOC-10 for the audit notes in `notes/`, DOC-12 for edits
  to ordinary documents, DOC-15 and DOC-16 for links and concise writing.
  Not the others: no document here has an author's half, a glossary or a GIF.
- **LINT** LINT-01 to LINT-04, LINT-06, LINT-07, over the node scripts. Not
  LINT-08 to LINT-12: classes and Vue.

Do not apply:

- **REL**: no release, so no `dist/` and no changelog; the image is built on
  each host.
- **LOG**: no service or job writes an event log. `data/logs/run.log` is
  one line for each start, the podman command for the author to read back,
  in local time; the build log is a transcript of the terminal.
- **CSS, SQL, VUE, UI, UIM, ANIM**: no stylesheet, query, component or page.
- **ERR**: no program that answers requests.
- **HIST, CMD**: no database, and no app of its own above the scripts.

## Lint

The linter finds the node scripts by their first line:

```bash
npx --allow-git=all -y vbarbarosh/rules bin files
```

The bash scripts follow the rulebook's `bin/templ` (PROJ-15); the linter does
not read bash, so shellcheck and review do.

<!-- rules: end -->
