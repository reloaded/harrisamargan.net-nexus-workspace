# The default image for a Nexus Workspace: a devcontainer that runs as vscode
# (uid 1000) under Pod Security `restricted`. README.md says what it must do
# and check.sh checks it.
#
# Claude Code is not in it: it is installed in the Workspace, into ~/.local,
# which is first on the PATH below (README.md).
#
# The Workspace's volume is mounted on /home/vscode and hides whatever the
# image puts there, so every tool lives outside $HOME (/usr, /usr/local).
# Nothing here may need $HOME to exist, be populated, or be writable at
# build time.

ARG BASE_IMAGE=mcr.microsoft.com/devcontainers/base:noble
FROM ${BASE_IMAGE}

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Dev tools beyond the base image's (git, curl, wget, zsh, less, ssh client),
# and no sudo: a pod at `restricted` cannot escalate, so sudo could only fail.
# Removing it makes that failure plain (`command not found`) and leaves no
# setuid sudo in the image. Its package refuses removal while root has no
# password unless SUDO_FORCE_REMOVE is set; nothing at run time needs root.
# The vscode user's shell becomes bash: zsh with an empty $HOME opens its
# first-run wizard on every interactive start.
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        jq ripgrep unzip make python3 python3-pip python3-venv \
    && SUDO_FORCE_REMOVE=yes DEBIAN_FRONTEND=noninteractive apt-get purge -y sudo \
    && rm -f /etc/sudoers.d/* \
    && usermod --shell /bin/bash vscode \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# What Playwright's Chromium needs of the system, which only root can install:
# its libraries, a virtual display for headed runs (xvfb-run, xauth), and
# fonts. The lists are Playwright's own for Ubuntu 24.04 (nativeDeps.ts,
# "tools" and "chromium"), so pages look as they do after
# `playwright install-deps chromium`. The browser is not here: a project's
# Playwright downloads the version it needs into $HOME.
# A change of fonts changes how pages are drawn, and so breaks tenants'
# screenshot tests: say so in the release.
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        xvfb xauth \
        fonts-freefont-ttf fonts-ipafont-gothic fonts-liberation \
        fonts-noto-color-emoji fonts-tlwg-loma-otf fonts-unifont \
        fonts-wqy-zenhei xfonts-cyrillic xfonts-scalable \
        libfontconfig1 libfreetype6 \
        libasound2t64 libatk-bridge2.0-0t64 libatk1.0-0t64 libatspi2.0-0t64 \
        libcairo2 libcups2t64 libdbus-1-3 libdrm2 libgbm1 libglib2.0-0t64 \
        libnspr4 libnss3 libpango-1.0-0 libx11-6 libxcb1 libxcomposite1 \
        libxdamage1 libxext6 libxfixes3 libxkbcommon0 libxrandr2 \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Azure CLI and yq (mikefarah's v4), pinned: mounting an Azure Key Vault at
# the start of a Workspace needs both, and Nexus flags an image without them.
# az comes from Microsoft's apt repository, which has it for both
# architectures and keeps old versions; the source is removed again, since
# nothing can use apt at run time.
ARG AZURE_CLI_VERSION=2.94.1
RUN curl -fsSL https://packages.microsoft.com/keys/microsoft.asc -o /etc/apt/keyrings/azure-cli.asc \
    && . /etc/os-release \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/azure-cli.asc] https://packages.microsoft.com/repos/azure-cli/ $VERSION_CODENAME main" \
        > /etc/apt/sources.list.d/azure-cli.list \
    && apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        "azure-cli=${AZURE_CLI_VERSION}-1~${VERSION_CODENAME}" \
    && rm -f /etc/apt/sources.list.d/azure-cli.list /etc/apt/keyrings/azure-cli.asc \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# yq is one static binary; its sha256 per architecture is the release's own.
# A new version needs both new sums.
ARG YQ_VERSION=4.55.1
ARG YQ_SHA256_AMD64=6e92be74575f4a03255b0aff9f7fcba37071a26c955387d4f62ca21ed4e190e9
ARG YQ_SHA256_ARM64=69d0349df0e6b6bcedc7261d4672c09169505fbbbce277e4a20dcec8ee7580e9
RUN arch="$(dpkg --print-architecture)" \
    && case "$arch" in \
        amd64) sum="$YQ_SHA256_AMD64" ;; \
        arm64) sum="$YQ_SHA256_ARM64" ;; \
        *) echo "no yq checksum for $arch" >&2; exit 1 ;; \
    esac \
    && curl -fsSL "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_linux_${arch}" -o /usr/local/bin/yq \
    && echo "$sum  /usr/local/bin/yq" | sha256sum -c - \
    && chmod 0755 /usr/local/bin/yq

# The GitHub CLI, for signing Git in with a token, and kubectl, for
# a Workspace that has cluster access. Keep kubectl within one minor version
# of the cluster's. Both are single binaries checked against their release's
# sha256 per architecture; a new version needs both new sums.
ARG GH_VERSION=2.108.0
ARG GH_SHA256_AMD64=09e70fd99387e52be0194131aafbac111d3404970ccc0a936f77654bba5f691e
ARG GH_SHA256_ARM64=46bb1b078dc84ce817b6a14dc1eeb3e1d7c7e6c16f61a84b73ed8a2f4466df02
ARG KUBECTL_VERSION=1.37.2
ARG KUBECTL_SHA256_AMD64=c04487523e7aa7d1493f7808174c899db93d7a9cf57531420cd76b9bd415f8f4
ARG KUBECTL_SHA256_ARM64=fcc16f63186659d9722014b7e02d5fdd2d4e669cb8c0ab66365d7d3b8ba03509
RUN arch="$(dpkg --print-architecture)" \
    && case "$arch" in \
        amd64) gh_sum="$GH_SHA256_AMD64"; kubectl_sum="$KUBECTL_SHA256_AMD64" ;; \
        arm64) gh_sum="$GH_SHA256_ARM64"; kubectl_sum="$KUBECTL_SHA256_ARM64" ;; \
        *) echo "no gh and kubectl checksums for $arch" >&2; exit 1 ;; \
    esac \
    && curl -fsSL "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_${arch}.tar.gz" -o /tmp/gh.tar.gz \
    && echo "$gh_sum  /tmp/gh.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/gh.tar.gz -C /tmp "gh_${GH_VERSION}_linux_${arch}/bin/gh" \
    && install -o root -g root -m 0755 "/tmp/gh_${GH_VERSION}_linux_${arch}/bin/gh" /usr/local/bin/gh \
    && rm -rf /tmp/gh.tar.gz "/tmp/gh_${GH_VERSION}_linux_${arch}" \
    && curl -fsSL "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/${arch}/kubectl" -o /usr/local/bin/kubectl \
    && echo "$kubectl_sum  /usr/local/bin/kubectl" | sha256sum -c - \
    && chmod 0755 /usr/local/bin/kubectl

# ~/.local/bin first, so what a Workspace installs there goes before the
# image's own copy, also for a program started without a login shell.
# No updates in the background: a version changes when the Workspace starts,
# never while an agent works. NEXUS_UPGRADE_TOOLS has Nexus install or upgrade
# Claude Code and gh into ~/.local/bin at every start; a value set on the
# Workspace goes before this one.
ENV PATH=/home/vscode/.local/bin:$PATH \
    HOME=/home/vscode \
    DISABLE_AUTOUPDATER=1 \
    NEXUS_UPGRADE_TOOLS="claude gh"

USER 1000:1000
WORKDIR /home/vscode
CMD ["sleep", "infinity"]
