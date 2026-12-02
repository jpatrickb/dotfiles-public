# Red Hat / Linux (native or VM)

For RHEL, Rocky Linux, AlmaLinux, CentOS Stream and Fedora. Same dotfiles and the same steps as the
[Ubuntu guide](linux.md); only the package manager differs (`dnf` instead of `apt`). The shell here is **zsh**.
Company VMs log you in through a directory account (LDAP / Active Directory) whose login shell `chsh` cannot change,
so `~/.bashrc` gets a small managed block that hands every interactive bash over to zsh (with `SHELL` set, so tmux
and Neovim's terminal use zsh too). `scp`, `rsync` and `ssh host command` keep plain bash. For plain bash
interactively: `bash --norc`.
`chezmoi init` detects the distro from `/etc/os-release` (`family = "rhel"`), so there is nothing to choose.
Supported: RHEL 8, 9 and 10 and their clones (tested end to end in Rocky Linux 8, 9 and 10 containers,
`DISTRO=rhel .test/run.sh`), and Fedora. RHEL 8 works with two differences: Neovim comes from the
[neovim-releases](https://github.com/neovim/neovim-releases) build (same version, built for RHEL 8's older glibc),
and two Mason tools need a newer glibc: `stylua` (formats Lua, only used when editing the Neovim config) and
`checkmake` (lints Makefiles). RHEL 9 and 10 have neither limitation. On RHEL 8 and 9, the optional `mdcat`
(prints Markdown in the terminal) is skipped: its release binary needs RHEL 10's glibc.

## Check what is set up

To see what works and what doesn't (tools, versions, zsh, tmux bindings, Neovim plugins, git identity):
```bash
bash "$(chezmoi source-path)/scripts/doctor.sh"
```
It changes nothing and prints a fix next to each problem. After an update that rebuilt tmux, run `tmux kill-server`
once: a tmux server that is already running keeps its old version and key bindings.

## Before you start

- **sudo.** The package step needs it. Check with `sudo -v`.
- **git.** A minimal RHEL install may not have it: `sudo dnf install -y git`. (`curl` is always there.)
- **Repos.** `dnf repolist` must list some (BaseOS and AppStream at least). On a company VM they often come from
  the company's Satellite server even when `subscription-manager status` says "not registered" -- that is fine.
  If it shows no repos at all, ask whoever gave you the VM how to register it.

## Install

1. Install chezmoi and apply from the public mirror (no key or login; accept the `sudo`
   prompt; takes a few minutes):
   ```bash
   sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin init --apply https://github.com/jpatrickb/dotfiles-public.git
   ```
   This enables [EPEL](https://docs.fedoraproject.org/en-US/epel/) (skipped on Fedora, and when a company repo
   already provides it),
   installs the dnf packages, then Neovim, Go, Node, Rust, Terraform and the shell tools from upstream, exactly as
   on Ubuntu. The font is installed locally if a GUI is present.
   `chezmoi init` asks whether to install the AWS CLI and the GCP CLI (default: no). To add
   either later, run `chezmoi init --prompt`, answer yes, then `chezmoi apply`.
2. Edit `~/.gitconfig.local` (created automatically): set your git name and email.
3. Open a new terminal (or log out and back in): you land in zsh. Then:
   ```bash
   hash -r && chezmoi status        # expect only R lines
   ```
4. First launch: same as [the Ubuntu guide, step 4](linux.md) (`tmux`, `nvim`, wait for `:Mason`, restart nvim).

## If something did not install

- **"Not installed (usually a blocked download host): ..."** at the end of the upstream-tools step: a company proxy
  or firewall refused that tool's download (curl reports `403`). Everything else still installed and the apply
  carried on. Once the host is reachable (or `https_proxy` is set, below), retry just the missing tools with
  `bash "$(chezmoi source-path)/run_once_before_02-upstream-tools.sh"`.

- **EPEL blocked** (no internet to `dl.fedoraproject.org`, or a Satellite server that only serves approved repos):
  the base packages still install, and ripgrep, fd, bat, delta, lazygit, eza and the rest come from their GitHub
  releases instead. Only `btop`, `gum`, `inotify-tools` and `fastfetch` are then missing (all optional).
  Re-run the package step after fixing the repos with `chezmoi state delete-bucket --bucket=scriptState && chezmoi apply`.
- **"could not change the login shell"** during the install is expected on a company VM: the `~/.bashrc` block
  starts zsh instead.
- **Behind a company proxy**: export `https_proxy` (and `http_proxy`) before step 1, and keep them with
  `sudo`: `sudo visudo -f /etc/sudoers.d/proxy` with `Defaults env_keep += "http_proxy https_proxy no_proxy"`.

## Alternative: private repo (needs the deploy key)

Same as on Ubuntu: see [linux.md](linux.md#alternative-private-repo-needs-the-deploy-key).
