#!/usr/bin/env bash
# Checks a built Workspace image against its contract (README.md), running it
# the way a pod at Pod Security `restricted` does: uid 1000, no capabilities,
# no privilege escalation, and an empty volume of its own on /home/vscode, from
# which programs can run, as from a Workspace's (Docker's tmpfs is noexec
# unless told otherwise).
#
#   ./check.sh <image>
#
# Needs Docker. Exits non-zero at the first failed check.
set -euo pipefail

image="${1:?usage: $0 <image>}"

run() {
  docker run --rm \
    --user 1000:1000 \
    --cap-drop ALL \
    --security-opt no-new-privileges \
    --tmpfs /home/vscode:exec,uid=1000,gid=1000,mode=0755 \
    "$image" "$@"
}

fail() { echo "FAIL: $*" >&2; exit 1; }

uid="$(run id -u)"
[[ "$uid" == 1000 ]] || fail "runs as uid $uid, not 1000"
echo "ok: uid 1000 ($(run id -un))"

if [[ "$(docker image inspect --format '{{.Config.User}}' "$image")" != 1000:1000 ]]; then
  fail "the image's USER is not 1000:1000"
fi
echo "ok: image USER is 1000:1000"

home="$(run sh -c 'echo "$HOME"')"
[[ "$home" == /home/vscode ]] || fail "HOME is '$home', not /home/vscode"
run sh -c 'touch "$HOME/.probe"' || fail "HOME is not writable on an empty volume"
echo "ok: HOME=/home/vscode, writable when it is an empty volume"

run sh -c '! command -v claude' > /dev/null || fail "claude is in the image: a Workspace installs it"
echo "ok: Claude Code is not in the image"

tools="$(run sh -c 'echo "$NEXUS_UPGRADE_TOOLS"')"
[[ "$tools" == "claude gh" ]] || fail "NEXUS_UPGRADE_TOOLS is '$tools', not 'claude gh'"
echo "ok: NEXUS_UPGRADE_TOOLS=claude gh, so a Workspace installs Claude Code and gh when it starts"

run sh -c '! command -v sudo' > /dev/null || fail "sudo is installed"
if run sh -c 'ls /etc/sudoers.d/ 2> /dev/null | grep -q .'; then
  fail "/etc/sudoers.d is not empty"
fi
echo "ok: no sudo"

for tool in bash git curl jq rg ssh make python3 unzip; do
  run sh -c "command -v $tool" > /dev/null || fail "$tool is missing"
done
echo "ok: bash git curl jq rg ssh make python3 unzip"

# Python packages go in a venv: Ubuntu's Python refuses a pip install outside one.
run sh -c 'python3 -m venv "$HOME/venv" && "$HOME/venv/bin/pip" --version' > /dev/null \
  || fail "python3 cannot make a venv with pip in it"
pip="$(run python3 -m pip --version)" || fail "pip does not run"
echo "ok: python3 makes a venv with pip; ${pip%% from*}"

# Run, not only looked for: az is a Python program that writes to $HOME, so it
# can be on the PATH and still not start as uid 1000 on an empty volume.
az="$(run az version --output tsv --query '"azure-cli"')" || fail "az does not run"
[[ -n "$az" ]] || fail "az version printed nothing"
echo "ok: az $az, with an empty HOME"

# mikefarah's yq reads this expression; the Python tool of the same name does not.
yq="$(run yq --null-input --output-format json --indent 0 '.a = 1')" || fail "yq does not run"
[[ "$yq" == '{"a":1}' ]] || fail "yq is not mikefarah's v4: it printed '$yq'"
yq="$(run yq --version)" || fail "yq --version does not run"
echo "ok: $yq"

gh="$(run gh --version)" || fail "gh does not run"
[[ -n "$gh" ]] || fail "gh --version printed nothing"
echo "ok: ${gh%%$'\n'*}"
kubectl="$(run kubectl version --client)" || fail "kubectl does not run"
[[ -n "$kubectl" ]] || fail "kubectl version printed nothing"
echo "ok: kubectl, ${kubectl%%$'\n'*}"

# What a Workspace does when it starts: both go into ~/.local without root, and
# are then the ones found by name.
installed="$(run bash -c '
  set -euo pipefail
  curl -fsSL https://claude.ai/install.sh | bash > /tmp/claude.log 2>&1 || { cat /tmp/claude.log >&2; exit 1; }
  install -m 755 "$(command -v gh)" "$HOME/.local/bin/gh"
  [[ "$(command -v claude)" == "$HOME/.local/bin/claude" ]]
  [[ "$(command -v gh)" == "$HOME/.local/bin/gh" ]]
  claude --version')" || fail "Claude Code or gh cannot be installed into ~/.local"
echo "ok: installs into ~/.local without root: claude $installed"

echo "PASS: $image"
