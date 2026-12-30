#!/bin/bash
# applebox setup - works for a first install, a new Mac, or a repair.
# Run on your Mac with:  bash ~/Downloads/applebox-network-setup.sh
# It backs up any existing applebox files first, then installs everything and
# builds the box. Your client homes (logins, caches) are not touched.

set -euo pipefail

CFG="$HOME/.config/applebox"
STAMP=$(date +%Y%m%d-%H%M%S)
BK="$HOME/.config/applebox-backups/$STAMP"

say() { printf '\n==> %s\n' "$*"; }

command -v container >/dev/null || { echo "The 'container' command is not installed. Run: brew install container"; exit 1; }

say "1/7 Backing up your current files to $BK"
mkdir -p "$CFG" "$BK"
[ -f "$CFG/Containerfile" ] && cp -p "$CFG/Containerfile" "$BK/Containerfile"
[ -f "$HOME/.zsh_applebox" ] && cp -p "$HOME/.zsh_applebox" "$BK/zsh_applebox"
[ -f "$CFG/CLAUDE.md" ] && cp -p "$CFG/CLAUDE.md" "$BK/CLAUDE.md"
[ -d "$CFG/allow" ] && cp -Rp "$CFG/allow" "$BK/allow"
echo "Done."

say "2/7 Keeping your extra tools (python, tmux, etc.) from the old recipe"
EXTRA=$(grep -E '^RUN ' "$CFG/Containerfile" 2>/dev/null \
  | grep -v -E 'claude\.ai/install\.sh|corepack enable|npm install -g npm|iptables tinyproxy|chmod 755 /usr/local/bin/applebox-start' || true)
if [ -n "$EXTRA" ]; then
  echo "Keeping these lines:"
  echo "$EXTRA"
else
  echo "No extra lines found."
fi

say "3/7 Writing the proxy settings"
cat > "$CFG/tinyproxy.conf" <<'TP_EOF'
User tinyproxy
Group tinyproxy
Port 8888
Listen 127.0.0.1
Timeout 600
Allow 127.0.0.1
MaxClients 100
LogFile "/tmp/tinyproxy.log"
LogLevel Notice
ConnectPort 443
DisableViaHeader Yes
TP_EOF
echo "Done."

say "4/7 Writing the box startup script"
cat > "$CFG/applebox-start" <<'START_EOF'
#!/bin/bash
set -uo pipefail

# Root phase: never trust anything the user can write (home folder, project folder).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root
umask 022
grep -qE "^::1[[:space:]].*\blocalhost\b" /etc/hosts 2>/dev/null || echo "::1 localhost" >> /etc/hosts 2>/dev/null
USERPATH=/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/home/applebox/go/bin

NET="${APPLEBOX_NET:-locked}"
[ "$NET" = "open" ] || NET=locked
CLIENT="${APPLEBOX_CLIENT:-home}"
case "$CLIENT" in *[!a-z0-9-]*|"") CLIENT=home ;; esac
ALLOWDIR=/etc/applebox/allow
RUN=/run/applebox
mkdir -p "$RUN"
chmod 755 "$RUN"

die() {
  echo "applebox: $*" >&2
  echo "applebox: stopped for safety. Only use --open if you trust this project." >&2
  exit 1
}

U="${APPLEBOX_UID:-}"
G="${APPLEBOX_GID:-}"
for id in "$U" "$G"; do
  case "$id" in ""|0*|*[!0-9]*) die "no valid user id was passed in (start the box with the applebox command)" ;; esac
done
getent group "$G" >/dev/null || groupadd -g "$G" applebox
getent passwd "$U" >/dev/null || useradd -u "$U" -g "$G" -M -d /home/applebox -s /bin/bash dev 2>/dev/null
[ "$(stat -c %u /home/applebox)" = "$U" ] || chown -R -h "$U:$G" /home/applebox

cp /etc/applebox/tinyproxy.conf "$RUN/tinyproxy.conf"
if [ "$NET" = "locked" ]; then
  cat "$ALLOWDIR/base.txt" "$ALLOWDIR/$CLIENT.txt" 2>/dev/null \
    | sed 's/#.*//' | tr -d ' \t\r' | tr 'A-Z' 'a-z' \
    | grep -E '^[a-z0-9-]+(\.[a-z0-9-]+)+$' | sort -u > "$RUN/allow.list"
  sed 's/\./\\./g; s/^/^/; s/$/(:[0-9]+)?$/' "$RUN/allow.list" > "$RUN/filter"
  printf 'Filter "%s/filter"\nFilterType ere\nFilterDefaultDeny Yes\n' "$RUN" >> "$RUN/tinyproxy.conf"
fi
rm -f /tmp/tinyproxy.log
: > /tmp/tinyproxy.log
chown tinyproxy /tmp/tinyproxy.log
chmod 644 /tmp/tinyproxy.log
tinyproxy -c "$RUN/tinyproxy.conf" || die "could not start the proxy"
for i in $(seq 1 25); do
  curl -q -s -o /dev/null --noproxy '*' http://127.0.0.1:8888/ && break
  sleep 0.2
done

asuser() { setpriv --reuid="$U" --regid="$G" --init-groups env HOME=/home/applebox PATH="$PATH" "$@"; }

if [ "$NET" = "locked" ]; then
  fw() { "$@" || die "firewall setup failed: $*"; }
  fw iptables -F OUTPUT
  fw iptables -A OUTPUT -o lo -j ACCEPT
  fw iptables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
  fw iptables -A OUTPUT -m owner --uid-owner tinyproxy -p udp --dport 53 -j ACCEPT
  fw iptables -A OUTPUT -m owner --uid-owner tinyproxy -p tcp -m multiport --dports 53,80,443 -j ACCEPT
  fw iptables -A OUTPUT -j REJECT
  fw iptables -P OUTPUT DROP

  if ip6tables -F OUTPUT 2>/dev/null; then
    fw ip6tables -A OUTPUT -o lo -j ACCEPT
    fw ip6tables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    fw ip6tables -A OUTPUT -m owner --uid-owner tinyproxy -p udp --dport 53 -j ACCEPT
    fw ip6tables -A OUTPUT -m owner --uid-owner tinyproxy -p tcp -m multiport --dports 53,80,443 -j ACCEPT
    fw ip6tables -A OUTPUT -j REJECT
    fw ip6tables -P OUTPUT DROP
  elif [ -r /proc/net/if_inet6 ] && awk '$4=="00" && $6!="lo"' /proc/net/if_inet6 | grep -q .; then
    die "IPv6 internet is available but its firewall could not be set"
  fi

  if asuser curl -q -s -m 5 --noproxy '*' -o /dev/null https://1.1.1.1; then
    die "firewall test failed: direct internet access is still open"
  fi
  if asuser getent ahosts example.com >/dev/null 2>&1; then
    die "firewall test failed: DNS lookups are still open"
  fi
  if asuser curl -q -s -m 15 -o /dev/null -x http://127.0.0.1:8888 https://registry.npmjs.org/; then
    echo "applebox: network LOCKED - $(wc -l < "$RUN/allow.list") allowed sites, firewall tested OK"
  else
    echo "applebox: network LOCKED - firewall OK, but the npm registry could not be reached (check your internet or the allowlist)"
  fi
  echo "applebox: see blocked sites with: applebox blocked -c $CLIENT"
else
  echo "applebox: network OPEN - no limits this session"
fi

if [ "$#" -gt 0 ]; then
  exec setpriv --reuid="$U" --regid="$G" --init-groups --no-new-privs --bounding-set=-all env HOME=/home/applebox PATH="$USERPATH" "$@"
fi
exec setpriv --reuid="$U" --regid="$G" --init-groups --no-new-privs --bounding-set=-all env HOME=/home/applebox PATH="$USERPATH" bash
START_EOF
chmod 755 "$CFG/applebox-start"
echo "Done."

say "5/7 Writing the allowed-sites lists"
mkdir -p "$CFG/allow"
cat > "$CFG/allow/base.txt" <<'BASE_EOF'
# applebox base allowlist: used by every project and every client.
# One exact site per line (subdomains are NOT included - list each one you need).
# After editing, run: applebox rebuild

# npm, yarn, pnpm, corepack
registry.npmjs.org
registry.yarnpkg.com
repo.yarnpkg.com
nodejs.org

# GitHub downloads (read-only file hosts)
codeload.github.com
objects.githubusercontent.com
release-assets.githubusercontent.com
raw.githubusercontent.com
# github.com and api.github.com are NOT here on purpose: they accept uploads,
# so malware could use them to send data out. If a project installs packages
# straight from GitHub (git dependencies), add github.com to that client's file.

# Go modules
proxy.golang.org
sum.golang.org

# Python packages
pypi.org
files.pythonhosted.org

# Claude Code
api.anthropic.com
claude.ai
platform.claude.com
console.anthropic.com

# Google Fonts (used by next/font)
fonts.googleapis.com
fonts.gstatic.com
BASE_EOF
if [ ! -f "$CFG/allow/home.txt" ]; then
  cat > "$CFG/allow/home.txt" <<'HOME_EOF'
# Extra allowed sites for your personal box (on top of base.txt).
# Each client gets its own file: allow/CLIENT.txt is used by applebox -c CLIENT.
# One exact site per line, for example api.stripe.com. After editing, run: applebox rebuild
HOME_EOF
fi
echo "Done. Lists are in $CFG/allow/"

say "6/7 Writing the new recipe and the applebox command"
[ -f "$CFG/CLAUDE.md" ] || touch "$CFG/CLAUDE.md"
if ! grep -q 'applebox network' "$CFG/CLAUDE.md"; then
  cat >> "$CFG/CLAUDE.md" <<'CM_EOF'

## applebox network
- Internet access in this box is limited to an allowlist through a proxy.
- If a download or request fails with a proxy error or 403, do not try to work around it.
  Tell me the exact domain that was blocked so I can decide whether to allow it.
CM_EOF
fi

{
cat <<'CF_EOF'
FROM node:24
COPY --from=golang:1 /usr/local/go /usr/local/go
RUN curl -fsSL https://claude.ai/install.sh | bash && cp -L /root/.local/bin/claude /usr/local/bin/claude
RUN apt-get update && apt-get install -y --no-install-recommends iptables tinyproxy && rm -rf /var/lib/apt/lists/*
RUN npm install -g npm --before="$(date -d '3 days ago' +%F)"
RUN corepack enable && mkdir -p /home/applebox
CF_EOF
if [ -n "$EXTRA" ]; then echo "$EXTRA"; fi
cat <<'CF_EOF'
ENV HOME=/home/applebox
ENV GOPATH=/home/applebox/go
ENV PATH=/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/home/applebox/go/bin
ENV GOFLAGS=-buildvcs=false
ENV DISABLE_AUTOUPDATER=1
WORKDIR /app
COPY applebox-start /usr/local/bin/applebox-start
COPY tinyproxy.conf /etc/applebox/tinyproxy.conf
COPY allow/ /etc/applebox/allow/
COPY CLAUDE.md /etc/claude-code/CLAUDE.md
CF_EOF
} > "$CFG/Containerfile"

cat > "$HOME/.zsh_applebox" <<'FN_EOF'
_applebox_scan() {
  ( cd "$1" 2>/dev/null || exit 0
    find . \( -path ./.git -o -name node_modules \) -prune -o \
      \( -name .git -o -name .mcp.json -o -name '*.code-workspace' -o -path '*/.claude/settings*.json' \) -print 2>/dev/null \
    | LC_ALL=C sort | while IFS= read -r p; do
        if [[ -f "$p" ]]; then
          print -r -- "$p $(shasum "$p" 2>/dev/null | cut -c1-16)"
        else
          print -r -- "$p (folder)"
        fi
      done )
}

applebox() {
  local cfg="$HOME/.config/applebox"
  local px="http://127.0.0.1:8888"
  local penv=(-e "HTTP_PROXY=$px" -e "HTTPS_PROXY=$px" -e "http_proxy=$px" -e "https_proxy=$px" -e "NO_PROXY=localhost,127.0.0.1,0.0.0.0,::1" -e "no_proxy=localhost,127.0.0.1,0.0.0.0,::1" -e "NODE_USE_ENV_PROXY=1" -e "YARN_HTTP_PROXY=$px" -e "YARN_HTTPS_PROXY=$px" -e "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1")
  local name="home"
  [[ "$2" == "-c" && -n "$3" ]] && name="$3"

  case "$1" in
    -h|--help|help)
      cat <<'HELP_EOF'
applebox - safe coding box (cheat sheet)

START  (Mac Terminal, inside a project in ~/Developer)
  applebox                       personal box, ports 5173 + 8080
  applebox 3000                  pick ports (one or more)
  applebox 3000 -c CLIENT        client box (one home per client name)
  applebox -c CLIENT --open      no network lock this session (trusted only)
  applebox join [-c CLIENT]      second terminal in the running box

INSIDE THE BOX
  npm ci | pnpm install --frozen-lockfile | yarn install
  npm run dev                    Vite needs: npm run dev -- --host 0.0.0.0
  go run .                       Go server must listen on ":8080"
  claude                         Claude Code
  exit                           leave (box is deleted, your files stay)

BLOCKED SITE?  (Mac Terminal, while the box is running)
  applebox blocked [-c CLIENT]   see what was blocked
  applebox allow SITE... [-c CLIENT]   allow, then exit and restart the box

LOOK AFTER IT
  applebox update                newer Node, npm, Go, Claude (monthly)
  applebox rebuild               after editing allowlists or CLAUDE.md
  applebox list                  show homes
  applebox wipe NAME             delete a home (Claude login + caches)
  applebox cleanup               free disk space (asks first)

RULES
  Never run npm, pnpm, yarn, go or pip on the Mac. Git stays on the Mac.
  Check git diff before committing. Never ignore an exit WARNING.
  Add tools like Python, troubleshooting: ~/.config/applebox/applebox-guide.md
HELP_EOF
      return ;;
    update)
      container build --pull --no-cache --tag applebox --file "$cfg/Containerfile" "$cfg" || return 1
      container image prune >/dev/null 2>&1
      container run --rm applebox /bin/bash -c "node -v && go version && claude --version"
      return ;;
    rebuild)
      container build --tag applebox --file "$cfg/Containerfile" "$cfg" || return 1
      container image prune >/dev/null 2>&1
      return ;;
    list)
      container volume list | grep 'applebox-'
      return ;;
    allow)
      shift
      local cl="home" sites=() a
      while (( $# )); do
        if [[ "$1" == "-c" && -n "$2" ]]; then cl="$2"; shift 2; else sites+=("$1"); shift; fi
      done
      (( ${#sites} )) && [[ "$cl" =~ '^[a-z0-9-]+$' ]] || { echo "usage: applebox allow SITE [SITE...] [-c CLIENT]    example: applebox allow api.stripe.com -c acme"; return 1; }
      for a in "${sites[@]}"; do
        [[ "$a" =~ '^[a-z0-9-]+(\.[a-z0-9-]+)+$' ]] || { echo "applebox: not a valid site: $a (nothing was changed)"; return 1; }
      done
      { echo; print -l -- "${sites[@]}"; } >> "$cfg/allow/$cl.txt"
      container build --tag applebox --file "$cfg/Containerfile" "$cfg" >/dev/null || { echo "applebox: rebuild failed. Run: applebox rebuild"; return 1; }
      container image prune >/dev/null 2>&1
      echo "applebox: allowed for $cl: ${sites[*]}"
      echo "applebox: exit and restart that box to use it."
      return ;;
    cleanup)
      local store="$HOME/Library/Application Support/com.apple.container"
      echo "applebox: disk used now: $(du -sh "$store" 2>/dev/null | cut -f1)"
      echo "This removes old box copies and resets the build cache."
      echo "Your box, client homes, logins and allowlists are kept. The next build will be slower."
      read -q "?Clean up now? [y/N] " || { echo; return 1; }
      echo
      container image prune
      container builder stop >/dev/null 2>&1
      container builder delete >/dev/null 2>&1
      echo "applebox: disk used now: $(du -sh "$store" 2>/dev/null | cut -f1)"
      echo "applebox: client homes are not touched. See them with: applebox list"
      return ;;
    wipe)
      [[ "$2" =~ '^[a-z0-9-]+$' ]] || { echo "usage: applebox wipe NAME"; return 1; }
      read -q "?Delete applebox-$2 (Claude login and caches)? [y/N] " || { echo; return 1; }
      echo
      container volume delete "applebox-$2"
      return ;;
    join)
      [[ "$name" =~ '^[a-z0-9-]+$' ]] || { echo "usage: applebox join [-c NAME]"; return 1; }
      container exec "applebox-$name" /bin/true 2>/dev/null || { echo "applebox: applebox-$name is not running. Start it first."; return 1; }
      container exec -it -w /app "${penv[@]}" "applebox-$name" /usr/bin/setpriv --reuid="$(id -u)" --regid="$(id -g)" --init-groups --no-new-privs --bounding-set=-all /usr/bin/env HOME=/home/applebox /bin/bash
      return ;;
    blocked)
      [[ "$name" =~ '^[a-z0-9-]+$' ]] || { echo "usage: applebox blocked [-c NAME]"; return 1; }
      container exec "applebox-$name" /bin/sh -c 'PATH=/usr/bin:/bin; grep "filtered domain" /tmp/tinyproxy.log | sed "s/.*domain //" | sort | uniq -c | sort -rn | LC_ALL=C tr -cd "[:alnum:] .:_\n-"' 2>/dev/null || echo "applebox: applebox-$name is not running."
      return ;;
  esac

  local dir="${PWD:A}" dev="$HOME/Developer"
  [[ "$dir" == "${dev:A}/"* ]] || { echo "applebox: run this inside a project folder under ~/Developer"; return 1; }
  local nested
  nested=$(find "$dir" \( -name node_modules -o -path "$dir/.git" \) -prune -o -name .git -type d -print 2>/dev/null | head -1)
  [[ -z "$nested" ]] || { echo "applebox: this folder contains another git repo (${nested%/.git}). cd into one repo and start there."; return 1; }

  local client="home"
  local net="locked"
  local ports=()
  while (( $# )); do
    case "$1" in
      -c)
        [[ -n "$2" ]] || { echo "usage: applebox [ports] [-c NAME] [--open]"; return 1; }
        client="$2"; shift 2 ;;
      --open)
        net="open"; shift ;;
      *)
        [[ "$1" == <-> ]] || { echo "unknown option: $1"; return 1; }
        ports+=("$1"); shift ;;
    esac
  done
  [[ "$client" =~ '^[a-z0-9-]+$' ]] || { echo "name must use only a-z, 0-9 and -"; return 1; }
  (( ${#ports} )) || ports=(5173 8080)
  local pflags=()
  for p in "${ports[@]}"; do pflags+=(-p "127.0.0.1:$p:$p"); done
  local before after
  before=$(_applebox_scan "$dir")
  container volume create "applebox-$client" >/dev/null 2>&1
  echo "applebox: home=applebox-$client ports=${ports[*]} network=$net"
  container run --rm -it --name "applebox-$client" --cap-add NET_ADMIN --tmpfs /app/.git --tmpfs /app/.vscode -v "$dir":/app -w /app -v "applebox-$client":/home/applebox --memory 3G "${pflags[@]}" "${penv[@]}" -e "APPLEBOX_UID=$(id -u)" -e "APPLEBOX_GID=$(id -g)" -e "APPLEBOX_CLIENT=$client" -e "APPLEBOX_NET=$net" applebox /usr/local/bin/applebox-start
  after=$(_applebox_scan "$dir")
  if [[ "$before" != "$after" ]]; then
    echo
    echo "applebox: WARNING - git/editor/agent config files changed during this session:"
    diff <(print -r -- "$before") <(print -r -- "$after") | grep -E '^[<>] .' | LC_ALL=C tr -cd '[:print:]\n'
    echo "applebox: check these before running git, or opening this folder in VS Code or Claude on your Mac."
  fi
}
FN_EOF
[ "$0" -ef "$CFG/applebox-network-setup.sh" ] || cp "$0" "$CFG/applebox-network-setup.sh"
GUIDE="$(dirname "$0")/applebox-guide.md"
if [ -f "$GUIDE" ] && ! [ "$GUIDE" -ef "$CFG/applebox-guide.md" ]; then cp "$GUIDE" "$CFG/applebox-guide.md"; fi
if ! grep -q 'zsh_applebox' "$HOME/.zshrc" 2>/dev/null; then
  printf '\n[ -f ~/.zsh_applebox ] && source ~/.zsh_applebox\n' >> "$HOME/.zshrc"
fi
echo "Done."

say "7/7 Rebuilding the box (this takes a few minutes)"
if ! container build --pull --no-cache --tag applebox --file "$CFG/Containerfile" "$CFG"; then
  echo
  echo "BUILD FAILED. Read the error above. To go back to your previous setup, run:"
  [ -f "$BK/Containerfile" ] && echo "  cp \"$BK/Containerfile\" \"$CFG/Containerfile\""
  [ -f "$BK/zsh_applebox" ] && echo "  cp \"$BK/zsh_applebox\" \"$HOME/.zsh_applebox\""
  echo "  container build --tag applebox --file \"$CFG/Containerfile\" \"$CFG\""
  echo "  source ~/.zshrc"
  exit 1
fi
container run --rm applebox /bin/bash -c "node -v && go version && claude --version && tinyproxy -v | head -1"

cat <<DONE_EOF

All done. Next steps:

  1. Reload your shell:
       source ~/.zshrc

  2. Test it in any project:
       cd ~/Developer/YOUR-PROJECT
       applebox

     You should see: applebox: network LOCKED - ... firewall tested OK

  3. Forgot a command? Type:  applebox -h
     This script and the guide are kept in:  $CFG

  4. If anything goes wrong, your old files are in:
       $BK

DONE_EOF
