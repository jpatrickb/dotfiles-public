#!/bin/bash
# Checks that this machine is set up the way the dotfiles intend, and prints one PASS / WARN / FAIL line per thing,
# with a hint on how to fix each problem. Read-only: it changes nothing (tmux checks use a private, throwaway server).
#   bash "$(chezmoi source-path)/scripts/doctor.sh"
# Short output on purpose, so a photo or a copy-paste of it is enough to see what is off.
set -uo pipefail
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.fzf/bin:$HOME/.atuin/bin:/usr/local/bin:$PATH"
pass=0; warn=0; fail=0
ok()   { printf '  \033[32mPASS\033[0m  %s\n' "$1"; pass=$((pass+1)); }
wrn()  { printf '  \033[33mWARN\033[0m  %s\n' "$1"; [ -n "${2:-}" ] && printf '        -> %s\n' "$2"; warn=$((warn+1)); }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; [ -n "${2:-}" ] && printf '        -> %s\n' "$2"; fail=$((fail+1)); }
hdr()  { printf '\n\033[1m%s\033[0m\n' "$1"; }
vge()  { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$2" ]; }   # vge HAVE NEED: HAVE >= NEED
ver()  { "$@" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1; }
ms()   { local s e; s=$(date +%s%N); "$@" >/dev/null 2>&1; e=$(date +%s%N); echo $(( (e - s) / 1000000 )); }

hdr "Machine"
. /etc/os-release 2>/dev/null
fam=$(chezmoi data --format json 2>/dev/null | grep -oE '"family": *"[^"]*"' | cut -d'"' -f4 | head -1)
env_=$(chezmoi data --format json 2>/dev/null | grep -oE '"env": *"[^"]*"' | cut -d'"' -f4 | head -1)
printf '  %s | glibc %s | chezmoi family=%s env=%s\n' "${PRETTY_NAME:-$(uname -s)}" "$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}')" "${fam:-?}" "${env_:-?}"
[ -n "$fam" ] || bad "chezmoi has no machine class" "run: chezmoi init"
pending=$(chezmoi status 2>/dev/null | grep -v '^ R' || true)
[ -z "$pending" ] && ok "chezmoi: nothing pending" || wrn "chezmoi: files differ from the repo ($(echo "$pending" | wc -l))" "see: chezmoi status / chezmoi diff; apply: chezmoi apply"

hdr "Tools (installed AND able to run)"
for t in nvim tmux git zsh starship atuin zoxide fzf eza bat rg fd delta lazygit direnv mise uv go node npm cargo tree-sitter tldr mdcat gh jq btop terraform; do
  p=$(command -v "$t" 2>/dev/null) || {
    case "$t" in mdcat|btop) wrn "$t: not installed (optional)";;
      *) bad "$t: not installed" "re-run: bash \"\$(chezmoi source-path)/run_once_before_02-upstream-tools.sh\"";; esac
    continue; }
  case "$t" in go) vflag=version;; tmux) vflag=-V;; *) vflag=--version;; esac
  if out=$(timeout 10 "$t" "$vflag" 2>&1 </dev/null); then
    ok "$t $(echo "$out" | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?[a-z]?' | head -1)  ($p)"
  else
    case "$out" in
      *GLIBC*) bad "$t: built for a newer glibc, does not run ($p)" "remove it and re-run the upstream-tools script (it picks a compatible build)";;
      *ermission*) bad "$t: permission denied ($p)" "sudo chmod -R a+rX \"$(dirname "$(dirname "$(readlink -f "$p")")")\"";;
      *) bad "$t: fails to run ($p): $(echo "$out" | head -1 | cut -c1-80)";;
    esac
  fi
done

hdr "Minimum versions the config needs"
v=$(ver tmux -V);       vge "${v:-0}" 3.2  && ok "tmux $v >= 3.2"  || bad "tmux ${v:-none} < 3.2: most key bindings are rejected" "re-run the upstream-tools script (builds tmux into ~/.local), then: tmux kill-server"
v=$(ver nvim --version); vge "${v:-0}" 0.12 && ok "nvim $v >= 0.12" || bad "nvim ${v:-none} < 0.12"
v=$(ver fzf --version);  vge "${v:-0}" 0.48 && ok "fzf $v >= 0.48"  || bad "fzf ${v:-none} < 0.48 (shell key bindings need it)"
v=$(ver git --version);  vge "${v:-0}" 2.30 && ok "git $v"          || wrn "git ${v:-none} is old"

hdr "Shell"
case "${SHELL:-}" in *zsh) ok "SHELL is zsh ($SHELL)";; *) wrn "SHELL is ${SHELL:-unset}, not zsh" "on Red Hat ~/.bashrc hands over to zsh; open a new terminal";; esac
if command -v zsh >/dev/null; then
  errs=$(zsh -ic exit 2>&1 >/dev/null | grep -viE "can't change option: zle" | head -3)
  [ -z "$errs" ] && ok "zsh starts without errors" || bad "zsh startup prints errors: $(echo "$errs" | head -1 | cut -c1-90)" "full list: zsh -ic exit"
  t=$(ms zsh -ic exit); [ "$t" -lt 1000 ] && ok "zsh startup ${t} ms" || wrn "zsh startup is slow: ${t} ms" "profile: zsh -ic 'zmodload zsh/zprof; source ~/.zshrc; zprof' | head -20"
  for pl in zsh-autosuggestions fast-syntax-highlighting; do
    [ -d "$HOME/.zsh/plugins/$pl" ] || [ -d /opt/homebrew/share/$pl ] || [ -d /usr/share/zsh/plugins/$pl ] && ok "zsh plugin: $pl" || bad "zsh plugin missing: $pl" "re-run: bash \"\$(chezmoi source-path)/run_once_03-zsh-plugins.sh\""
  done
fi
if command -v atuin >/dev/null; then
  t=$(ms atuin history start -- true); [ "$t" -lt 500 ] && ok "atuin per-command hook ${t} ms" || bad "atuin adds ${t} ms to EVERY command" "pkill -f 'atuin daemon'; rm -f ~/.local/share/atuin/atuin.sock ~/.atuin/data/atuin-daemon.pid"
fi
command -v starship >/dev/null && { t=$(ms starship prompt); [ "$t" -lt 300 ] && ok "starship prompt ${t} ms" || wrn "starship prompt is slow: ${t} ms" "starship timings"; }

hdr "tmux (private throwaway server, your sessions are not touched)"
if command -v tmux >/dev/null && [ -r "$HOME/.config/tmux/tmux.conf" ]; then
  S="doctor$$"
  tmux -L "$S" -f /dev/null new-session -d 2>/dev/null
  errs=$(tmux -L "$S" source-file "$HOME/.config/tmux/tmux.conf" 2>&1)
  n=$(printf '%s' "$errs" | grep -c . )
  [ "$n" -eq 0 ] && ok "tmux.conf loads with no errors" || bad "tmux.conf: $n error line(s), e.g. $(echo "$errs" | head -1 | cut -c1-70)" "usually an old tmux, see above"
  [ "$(tmux -L "$S" show -gv prefix 2>/dev/null)" = C-Space ] && ok "prefix is C-Space" || bad "prefix is $(tmux -L "$S" show -gv prefix 2>/dev/null), not C-Space"
  for k in "root M-Enter" "root M-1" "root C-M-Left" "prefix v" "prefix h" "prefix q" "copy-mode-vi v"; do
    set -- $k; tmux -L "$S" list-keys -T "$1" 2>/dev/null | grep -qE "[[:space:]]$2[[:space:]]" && ok "key bound: $1 $2" || bad "key not bound: $1 $2"
  done
  tmux -L "$S" kill-server 2>/dev/null; rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$S"
  # Your own tmux server, if one is running: a server keeps the version it was started with, so one started by an
  # older tmux still rejects the new bindings until it is restarted. Checked through /proc rather than by talking to
  # it: a newer client cannot talk to an old server, and the attempt can hang.
  want=$(readlink -f "$(command -v tmux)")
  for pid in $(pgrep -u "$(id -u)" tmux 2>/dev/null); do
    exe=$(readlink -f "/proc/$pid/exe" 2>/dev/null) || continue
    case "$exe" in *tmux*) ;; *) continue;; esac
    if [ "$exe" != "$want" ]; then
      wrn "a tmux server from $exe is still running (installed: $want)" "restart it to get the new version and bindings: tmux kill-server"; break
    fi
  done
else
  bad "tmux or ~/.config/tmux/tmux.conf missing"
fi

hdr "Neovim"
if command -v nvim >/dev/null; then
  lock="$HOME/.config/nvim/lazy-lock.json"; lazy="$HOME/.local/share/nvim/lazy"
  if [ -r "$lock" ]; then
    names=$(grep -oE '^ *"[^"]+": *\{' "$lock" | cut -d'"' -f2); total=$(echo "$names" | grep -c .); missing=""
    # obsidian.nvim is in the lock file but only enabled when a notes vault exists (lua/plugins/notes.lua).
    for n in $names; do [ -d "$lazy/$n" ] || [ "$n" = obsidian.nvim ] || missing="$missing $n"; done
    if [ -z "$missing" ]; then
      ok "lazy.nvim: all $total plugins from the lock file are installed"
      # Only now load the config (with nothing missing it installs nothing): any error at startup shows up here.
      out=$(timeout 30 nvim --headless +qa 2>&1 </dev/null | grep -v '^$' | head -1)
      [ -z "$out" ] && ok "nvim config loads without errors" || bad "nvim prints at startup: $(echo "$out" | cut -c1-90)" "run nvim and read the first error"
    else
      bad "lazy.nvim: $(echo $missing | wc -w) of $total plugins missing (e.g.$(echo "$missing" | cut -d' ' -f1-3))" "open nvim and let lazy install them, or run :Lazy restore"
    fi
  else
    bad "no ~/.config/nvim/lazy-lock.json" "chezmoi apply"
  fi
  mb="$HOME/.local/share/nvim/mason/bin"
  n=$(ls "$mb" 2>/dev/null | wc -l); [ "$n" -gt 10 ] && ok "Mason: $n tools installed" || wrn "Mason: only $n tools installed" "open nvim and wait for :Mason to finish, then restart nvim"
  for t in "$mb"/*; do [ -x "$t" ] || continue; o=$(timeout 5 "$t" --version 2>&1 </dev/null | head -3); case "$o" in *GLIBC*) bad "Mason tool needs a newer glibc: $(basename "$t")";; esac; done
fi

hdr "Git"
[ -n "$(git config user.email 2>/dev/null)" ] && ! grep -q 'FILL ME IN' "$HOME/.gitconfig.local" 2>/dev/null && ok "git user: $(git config user.name) <$(git config user.email)>" || bad "git name/email not set" "edit ~/.gitconfig.local"
[ "$(git config core.pager 2>/dev/null)" ] && command -v "$(git config core.pager | awk '{print $1}')" >/dev/null && ok "git pager: $(git config core.pager | awk '{print $1}')" || wrn "git pager $(git config core.pager) not found"

printf '\n%d passed, %d warnings, %d failed\n' "$pass" "$warn" "$fail"
[ "$fail" -eq 0 ]
