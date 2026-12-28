# Nexus Workspace image

The default devcontainer image for a Nexus Workspace: a container that keeps
running, as uid 1000 and without root, for people and coding agents.

Published as `ghcr.io/reloaded/harrisamargan.net-nexus-workspace` for
`linux/amd64` and `linux/arm64`.

## What is in it

Ubuntu Noble (the `devcontainers/base` image) with `git`, `gh`, `az`, `yq` (v4),
`kubectl`, `jq`, `ripgrep`, `make`, `unzip`, and Python 3 with `pip` and `venv`.
Also what Playwright's Chromium needs of the system: libraries, fonts and a
virtual display ([Browser tests](#browser-tests)).
`az`, `yq`, `gh` and `kubectl` are pinned in the `Dockerfile`.

**Only public tools go in.** Nothing private, no settings of any company, and
no credentials: anyone can download it.

## What a Workspace adds when it starts

The image sets `NEXUS_UPGRADE_TOOLS="claude gh"`, so at every start Nexus
installs or upgrades Claude Code and `gh` into `~/.local/bin`, before it mounts
the key vaults and signs Git in. A start without internet, or with a failed
download, goes on with what is there. To hold Claude Code at a version, or to
switch the step off, set the same variable on the Workspace (`claude=2.1.358 gh`,
or `off`): it goes before the image's. This needs a Nexus that has the step
(the start's log shows `tool_installed`, `tool_upgraded` or `tool_current`); an
older one ignores the variable, and Claude Code is then missing.

| Tool | Where it comes from | How it gets newer |
| --- | --- | --- |
| Claude Code | installed into `~/.local` when the Workspace starts; not in this image | at a start |
| `gh` | this image, so it is there without a download | a newer one in `~/.local` at a start |
| `git`, `az` and the rest | this image | a new release of this image: they cannot be installed without root |

`~/.local/bin` is first on the `PATH`. Nothing updates itself while the
Workspace runs.

## Browser tests

A project's Playwright downloads its own Chromium into the home folder; the image
has what only root could add. With Node.js installed in the Workspace
(it is not in the image):

```bash
npx playwright install chromium   # not install-deps: that needs root
npx playwright test               # headless
xvfb-run -a npx playwright test --headed
```

- **Chromium's own sandbox stays off**, as Playwright has it by default: it cannot
  start without more rights than a Workspace has. The Workspace is the boundary.
- **`xvfb-run` hangs as a container's first process**, as in
  `docker run <image> xvfb-run ...` in CI: add `--init`. In a Workspace it never is.
- **Firefox and WebKit** need more libraries, which are not here.
- **Screenshot tests need expected pictures made in this image.** Those made on
  Windows or macOS differ in their fonts, and Playwright names them apart
  (`-win32`, `-linux`). Make and compare them in the same mode (headless or
  headed) and the same version of the image, in CI too.

## Rules it keeps

- Runs as uid 1000 (`vscode`) with no capabilities, no privilege escalation and
  no `sudo`.
- `HOME` is `/home/vscode`, where the Workspace mounts its storage. Nothing the
  image needs is in there, because the storage hides it.
- Published for both architectures.

`check.sh` runs an image the way a Workspace does and checks each of them:

```bash
docker build -t workspace:local . && ./check.sh workspace:local
```

## Releasing

A release that changes fonts or browser libraries says so: it can break tenants'
screenshot tests.

Push a `release/X.Y.Z` branch from `main`
([the workflow](.github/workflows/image.yml) says what it does). A new version of
`yq`, `gh` or `kubectl` also needs its sha256 for both architectures.

**Workflows here never use a self-hosted runner.** The repository is public, so
a pull request from anyone would run on it.

## License

MIT, for the files in this repository ([LICENSE](LICENSE)). The tools in the image
keep their own licenses.
