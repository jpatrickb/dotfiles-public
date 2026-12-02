#!/bin/bash
# [custom] dnf package baseline for the Red Hat family: RHEL, Rocky, AlmaLinux, CentOS Stream and Fedora (native
# or a VM). No-ops instantly anywhere dnf isn't the package manager. Same role as run_once_before_01-apt-packages.sh;
# run_once_before_02 then installs the tools these repos don't ship (or ship too old) from upstream.
set -euo pipefail

command -v dnf >/dev/null 2>&1 || exit 0

. /etc/os-release
echo "==> Installing dnf packages (${PRETTY_NAME:-$ID})..."

# EPEL ("Extra Packages for Enterprise Linux") carries most of the CLI tools below on the RHEL clones; Fedora has
# them in its own repos. EPEL also wants the CRB repo (CodeReady Builder) for some dependencies. Best-effort: a VM
# whose network or Satellite server blocks EPEL still gets the base packages, and run_once_before_02 installs
# ripgrep, fd, bat, delta, lazygit... from upstream instead.
# Company VMs often get EPEL from their own Satellite server (a repo named like rhel-10-epel-...), with no
# epel-release package: then there is nothing to add.
if [ "${ID:-}" != fedora ] && ! rpm -q epel-release >/dev/null 2>&1 && ! dnf -q repolist --enabled 2>/dev/null | grep -qi epel; then
  echo "==> Enabling EPEL..."
  major="$(rpm -E %rhel)"
  if [ "${ID:-}" = rhel ]; then
    # Real RHEL: CRB comes from the subscription; EPEL is installed straight from Fedora's server.
    sudo subscription-manager repos --enable "codeready-builder-for-rhel-${major}-$(uname -m)-rpms" >/dev/null 2>&1 \
      || echo "  (could not enable CodeReady Builder -- fine for most packages; your admin may manage repos)"
    sudo dnf install -y "https://dl.fedoraproject.org/pub/epel/epel-release-latest-${major}.noarch.rpm" \
      || echo "  (EPEL install failed -- continuing; upstream fallbacks cover the important tools)"
  else
    # Rocky / Alma / CentOS Stream ship epel-release in their own extras repo.
    sudo dnf install -y dnf-plugins-core || true
    sudo dnf config-manager --set-enabled crb >/dev/null 2>&1 || true
    sudo dnf install -y epel-release || echo "  (EPEL install failed -- continuing; upstream fallbacks cover the important tools)"
  fi
fi

# Base packages: all in BaseOS/AppStream on RHEL 9/10 and in Fedora. curl is left out on purpose: RHEL ships
# curl-minimal, and asking for `curl` conflicts with it (chezmoi was fetched with curl, so it is there).
# python3 includes venv on this family (no separate python3-venv like Debian). libatomic: the official Node.js build
# (run_once_before_02) links against it and a minimal RHEL lacks it -- without it node/npm and every npm-based Mason
# tool (prettier, pyright, vtsls...) fail with "libatomic.so.1: cannot open shared object file".
sudo dnf install -y \
  git unzip xz tar gzip jq zsh tmux fontconfig gcc gcc-c++ make python3 findutils which procps-ng libatomic

# RHEL 9's system python3 is 3.9 (RHEL 8's 3.6), too old for current releases of some Mason Python tools (sqlfluff needs 3.10+).
# AppStream ships python3.12 alongside it (it does not replace /usr/bin/python3); Mason finds python3.12 itself
# when the default python3 is too old. EL10 and Fedora already have 3.12+ as python3.
if [ "${ID:-}" != fedora ] && { [ "$(rpm -E %rhel)" = 8 ] || [ "$(rpm -E %rhel)" = 9 ]; }; then
  sudo dnf install -y python3.12 || echo "  (python3.12 install failed -- optional; only sqlfluff in Neovim needs it)"
fi

# Optional extras, installed one by one: most come from EPEL on the clones, and one missing package must not abort
# the rest (run_once_before_02 installs upstream fallbacks for ripgrep, fd, bat, delta and lazygit; btop, gum and
# inotify-tools have none: the shell functions that need them then just report the missing command).
#   util-linux-user: provides chsh (run_once_05 switches the login shell to zsh); not a separate package everywhere.
#   fastfetch: not on EL8, where EPEL's build segfaults on VMware VMs (it ran on every new shell via the banner).
extras="util-linux-user ripgrep fd-find bat git-delta fastfetch btop lazygit gum inotify-tools"
if [ "${ID:-}" != fedora ] && [ "$(rpm -E %rhel)" = 8 ]; then extras="${extras/fastfetch /}"; fi
for p in $extras; do
  if dnf -q list --available "$p" >/dev/null 2>&1 || dnf -q list --installed "$p" >/dev/null 2>&1; then
    sudo dnf install -y "$p" || true
  fi
done

# gh (GitHub CLI): Fedora and EPEL package it; otherwise use GitHub's own rpm repo.
if ! command -v gh >/dev/null 2>&1; then
  if dnf -q list --available gh >/dev/null 2>&1; then
    sudo dnf install -y gh || true
  else
    echo "==> Adding the GitHub CLI rpm repo..."
    sudo curl -fsSLo /etc/yum.repos.d/gh-cli.repo https://cli.github.com/packages/rpm/gh-cli.repo \
      && sudo dnf install -y gh || echo "  (gh install failed -- optional; see https://github.com/cli/cli/blob/trunk/docs/install_linux.md)"
  fi
fi

# xclip: clipboard for the pbcopy/pbpaste aliases and Neovim's clipboard=unnamedplus.
# Needs an X display (a desktop session), so skip headless servers.
if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
  sudo dnf install -y xclip || true
fi

# Node/npm are NOT installed here: run_once_before_02 installs the official Node LTS tarball into ~/.local
# (EL's nodejs module streams lag, and mixing module streams with the tarball is confusing).

# fd-find installs its binary as `fd` and bat as `bat` on this family (unlike Debian's fdfind/batcat), so no
# symlinks are needed.
mkdir -p "$HOME/.local/bin"
