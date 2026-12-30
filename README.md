# applebox guide

applebox is your safe coding box. It is a small Linux machine that runs on your Mac and only sees the project folder you start it in. Node, Go, Python and Claude Code run inside it, never on your Mac.

It has four layers of protection:

1. It can only see the one project folder you start it in. Not your SSH keys, passwords or other projects. The project's `.git` and `.vscode` folders are hidden from it.
2. Inside the box you are a normal user, not root, so code cannot switch off the protections.
3. Its internet is locked to a list of allowed sites. Commodity malware cannot send your data to its own server.
4. When you exit, applebox checks whether any git, editor or AI-agent config files changed in the project, and warns you.

---

## 0. Start here

### Where do I type commands?

| Command starts with | Type it in |
|---|---|
| `applebox`, `container`, `git`, `brew`, `open`, `cp`, `mv`, `echo`, `cat`, `find` | your Mac Terminal |
| `npm`, `pnpm`, `yarn`, `npx`, `go`, `python3`, `pip`, `claude` | inside the box |

How to tell where you are:

- Mac Terminal: the line ends with `%`, for example `you@your-mac ~ %`
- Inside the box: the line ends with `$` and shows `/app`. Type `exit` to go back to your Mac.

### Words used in this guide

- The box: the safe Linux machine that `applebox` starts. It only sees your project folder.
- Home: where a box keeps your Claude login and caches. Each client has its own (`-c CLIENT`).
- Allowlist: the list of internet sites a box is allowed to reach.

### First-time setup (do this once, all in your Mac Terminal)

New Mac? Install Apple's container tool first (needs macOS 26 and Homebrew):

```
brew install container
brew services start container
container system kernel set --recommended
```

1. Download `applebox-network-setup.sh` and `applebox-guide.md` to your Downloads folder.

2. Run it. It backs up any old setup, installs everything and builds the box. It takes a few minutes and ends with "All done".

```
bash ~/Downloads/applebox-network-setup.sh
```

3. Reload your shell:

```
source ~/.zshrc
```

The script keeps a copy of itself and this guide in `~/.config/applebox/`. To repair a broken setup later, run it again from there:

```
bash ~/.config/applebox/applebox-network-setup.sh
```

Forgot a command later? Type `applebox -h` for a cheat sheet.

4. Move old `node_modules` folders to the Trash (they get reinstalled inside the box later):

```
find ~/Developer -name node_modules -type d -prune | while IFS= read -r d; do mv "$d" ~/.Trash/"node_modules-$(basename "$(dirname "$d")")-$RANDOM"; done
```

5. Protect git on your Mac:

```
git config --global diff.ignoreSubmodules all
```

6. Protect VS Code on your Mac. Press `Cmd + ,` and set:

- `git.repositoryScanMaxDepth` to `0`
- `git.openRepositoryInParentFolders` to `never`
- `git.detectSubmodules` unticked

(Code in the box could plant a booby-trapped git repo or submodule. These settings stop VS Code from opening it automatically.)

7. Test it:

```
cd ~/Developer/ANY-PROJECT
applebox
```

You should see `network LOCKED - ... firewall tested OK`. Then, inside the box:

```
whoami
curl -sS -m 10 https://example.com
npm view react version
iptables -L
exit
```

| Command | Expected |
|---|---|
| `whoami` | `dev` (not `root`) |
| `curl ... example.com` | an error - blocked |
| `npm view react version` | a version number - allowed |
| `iptables -L` | permission denied - you cannot change the firewall |

If anything else happens, stop and see Troubleshooting (section 8).

---

## 1. The golden rules

1. Never run `npm`, `npx`, `pnpm`, `yarn`, `go` or `pip` on your Mac. Only inside applebox.
2. Always start applebox from inside a project folder in `~/Developer`.
3. Use git on your Mac, not inside the box. Always check `git diff` before you commit.
4. Only put test or dev values in `.env`. Never production keys.
5. Use a separate client home (`-c`) for each client.
6. Keep the network locked. Use `--open` only for a short time, on projects you trust. Allow sites one at a time, and only ones you recognise.
7. One repo per box. Start applebox inside a single repo, not a folder that holds several.
8. For a second terminal, use `applebox join`. Never use `container exec` yourself.
9. Never ignore the WARNING applebox prints when you exit.
10. In VS Code on your Mac, keep ESLint, Prettier and test-runner extensions off. Run those tools in the box.
11. Unknown repo: choose "Don't Trust" in VS Code, use `applebox -c test`, then `applebox wipe test`.

---

## 2. Everyday use

### Start the box

```
cd ~/Developer/YOUR-PROJECT
applebox
```

You should see something like:

```
applebox: home=applebox-home ports=5173 8080 network=locked
applebox: network LOCKED - 18 allowed sites, firewall tested OK
```

You are now inside the box. Everything you type runs inside the box until you type `exit`.

### Pick the right command

| Project | Command |
|---|---|
| Personal project, Vite or Go | `applebox` |
| Personal project, Next.js / Express / port 3000 | `applebox 3000` |
| Client project (use the client's name) | `applebox -c CLIENT` |
| Client project on port 3000 | `applebox 3000 -c CLIENT` |
| Several ports | `applebox 5173 8080 5432` |
| Unknown or untrusted repo | `applebox -c test` (wipe it after) |
| Trusted project that needs a blocked site right now | add `--open`, for example `applebox 3000 -c CLIENT --open` |

Not sure which port? Start the dev server and look at the address it prints, for example `Local: http://localhost:3000`. If that port is not one you opened, type `exit` and start again with that number.

### Inside the box: Node projects

Install, using the line that matches the project's lockfile:

```
npm ci
pnpm install --frozen-lockfile
yarn install
```

Then start it with `npm run dev` (or `pnpm dev`, `yarn dev`).

Vite only listens inside the box by default, so your Mac browser cannot reach it. Add `--host`:

```
npm run dev -- --host 0.0.0.0
```

Next.js does not need this.

Note: `npm install -g` does not work inside the box (you are not root). Use `npx` instead, or add the tool to the recipe (section 7).

### Inside the box: Go projects

```
go run .
```

Your Go server must listen on `":8080"`, not `"localhost:8080"`, or your Mac cannot reach it.

### Inside the box: Node and Go together (Vite + Go)

```
go run . &
npm run dev -- --host 0.0.0.0
```

### Inside the box: Claude Code

```
claude
```

The first time in each home (your personal one and each client), it asks you to log in. It shows a link: open it in your Mac browser, approve, then paste the code back. After that it remembers you.

### Open the app

Ports are only opened on your Mac itself (not to other devices on your Wi-Fi). On your Mac, open the address in your browser, for example:

- http://localhost:5173 (Vite)
- http://localhost:3000 (Next.js)
- http://localhost:8080 (Go API)

### Open a second terminal into the same box

In a new terminal tab or split pane on your Mac:

```
applebox join
```

For a client box:

```
applebox join -c CLIENT
```

`join` opens another shell in the box that is already running, as the same normal user, with the same network lock. It uses no extra memory by itself. Do not add ports to `join`.

Never use `container exec` yourself. It opens a root shell that could switch the firewall off. Always use `applebox join`.

### Best terminal setup: split panes

macOS Terminal cannot do real side-by-side panes. Use Ghostty (ghostty.org) or iTerm2 (iterm2.com), both free.

- `Cmd + D` splits side by side
- `Cmd + Shift + D` splits top and bottom

Typical layout:

- Left pane: `applebox -c CLIENT` then `yarn dev`
- Right pane: `applebox join -c CLIENT` then `claude`

### Stop

1. Press `Ctrl + C` to stop the app.
2. Type `exit` to leave the box.

The box is deleted when you exit. Your code, `node_modules` and `.env` stay in your project folder. Your Claude login and caches stay in the home.

### If you see a WARNING when you exit

```
applebox: WARNING - git/editor/agent config files changed during this session:
> ./sub/.git (folder)
```

applebox compares these files before and after each session: nested `.git` folders or files (including submodules), `.mcp.json`, `.claude/settings.json` and `.claude/settings.local.json` (in any folder), and `*.code-workspace` files. Malware can plant these so that git, VS Code or Claude on your Mac runs its code later.

What to do:

1. Do not run git in that folder and do not open it in VS Code or Claude on your Mac yet.
2. Look at each listed file in Finder or with `cat` (reading is safe).
3. If you or Claude made the change on purpose (for example adding a submodule or an MCP server), it is fine.
4. If you do not recognise it, treat the repo as infected (section 9).

### Commit your work (on your Mac)

```
git status
git diff
git add .
git commit -m "your message"
git push
```

Read the `git diff` output. If you see changes you did not make, stop and check before committing.

---

## 3. The network lock

### How it works

- Inside the box, all internet traffic goes through a small filter (a proxy) that only lets allowed sites through.
- A firewall blocks every other way out. Only the proxy can reach the internet.
- You are a normal user inside the box, so code cannot change the firewall or the proxy.
- Every time the box starts, it tests the firewall. If direct internet access is still open, it refuses to start.
- Your dev server still works normally from your Mac browser. `localhost` inside the box is never blocked.

First-time setup and the lock test are in section 0.

### When something is blocked

Signs: an install or request fails with `403`, `Forbidden`, `proxy`, `ECONNREFUSED` or `ECONNRESET`, often while `npm install` or the app is talking to some outside service.

Step 1. See what was blocked (from a Mac tab, while the box is running):

```
applebox blocked -c CLIENT
```

Use plain `applebox blocked` for your personal box. It shows each blocked site and how many times it was tried.

Step 2. Decide. Only allow sites you recognise and that the project really needs (its API, a package host, a font CDN). If you do not recognise a site, do not allow it.

Step 3. Allow it, with one command in your Mac Terminal:

```
applebox allow api.stripe.com -c CLIENT
```

Leave off `-c CLIENT` for your personal box. Then `exit` the box and start it again.

You can allow several sites at once: `applebox allow SITE1 SITE2 -c CLIENT`. The last line it prints tells you which client's list they went to. Check it says the client you meant.

The `blocked` list keeps old entries until the box restarts, so restart before checking again.

Rules:

- Exact sites only. `api.stripe.com` does not allow `files.stripe.com`. Allow each one you need (copy them from `applebox blocked`).
- Each client has its own list, in `~/.config/applebox/allow/CLIENT.txt`. Your personal box uses `home.txt`. Every box also gets `base.txt`.
- To remove a site, open the file in VS Code, delete the line, and run `applebox rebuild`:

```
open -a "Visual Studio Code" ~/.config/applebox/allow/CLIENT.txt
```

- Do not edit `base.txt`. Re-running the setup script replaces it.

### Using --open

`--open` turns the network lock off for that session only. You are still a normal user and still only see the project folder.

```
applebox 3000 -c CLIENT --open
```

Use it for a trusted project when you need something quickly, then add the sites properly and go back to locked.

### What the lock does not stop (be realistic)

The lock stops commodity malware that sends data to its own server. It does not stop a targeted attacker who plans around it:

- Some allowed sites accept uploads. Malware can bring its own account and upload your data to, for example, the npm registry (publishing a package) or the Anthropic API (which Claude Code needs). The Go module proxy (`proxy.golang.org`) can also be tricked into contacting other servers.
- `github.com` and `api.github.com` are left out of `base.txt` for this reason. Only add `github.com` to a client's list if a project installs packages straight from GitHub.
- Anything in the project folder and the client's home (including the Claude login) can still be read by code in the box.

So the rules still matter: keep real secrets out of `.env`, keep each client in its own home, and wipe a home if you suspect a problem.

---

## 4. Command cheat sheet

Type this in your Mac Terminal for the full list:

```
applebox -h
```

Two extra commands from Apple's tool that are handy:

| Command | What it does |
|---|---|
| `container list` | Show running boxes |
| `container stop applebox-home` | Force-stop a running box (use `applebox-CLIENT` for a client box) |

What `wipe` deletes: the Claude login, npm/pnpm/Go caches and settings for that home. It does NOT delete your project files. The next time you use that name, a fresh empty home is made automatically.

---

## 5. New project setup (do this once per new repo)

After cloning a repo on your Mac, turn off its git hooks so code from the box can never run on your Mac:

```
cd ~/Developer
git clone git@github.com:OWNER/REPO.git
cd REPO
git config core.hooksPath /dev/null
```

Then start applebox as normal.

---

## 6. Updating

### Update the box (Node, npm, Go, Claude Code)

Exit any running box first, then:

```
applebox update
```

It rebuilds and prints the versions at the end. Your logins, caches and allowlists are kept.

npm has a 3-day waiting period: the update installs the newest npm that is at least 3 days old. Most bad releases are caught and pulled within that time.

Do this about once a month.

### Update the container tool itself

```
brew upgrade container
brew services restart container
```

### Monthly checklist

```
applebox update
applebox cleanup
brew upgrade
osv-scanner scan source -r ~/Developer
```

`applebox cleanup` frees disk space. Old copies of the box are removed automatically after every `update`, `rebuild` and `allow`, but the build cache keeps growing, and `cleanup` resets it. It shows the space used, asks before deleting, and never touches your client homes. Run it monthly, or whenever your disk gets low.

Never run `container volume prune`: when no box is running it treats every client home as unused and deletes them all.

Then empty the Trash if everything works.

---

## 7. Changing the box

Everything about applebox lives in these files:

| File | What it controls |
|---|---|
| `~/.config/applebox/Containerfile` | What is installed inside the box |
| `~/.config/applebox/CLAUDE.md` | Global instructions for Claude Code in every project |
| `~/.config/applebox/allow/*.txt` | Allowed internet sites (base + one file per client) |
| `~/.config/applebox/applebox-start` | Startup script: normal user, proxy, firewall (do not edit unless you know why) |
| `~/.config/applebox/tinyproxy.conf` | Proxy settings (do not edit unless you know why) |
| `~/.zsh_applebox` | The `applebox` command itself (ports, memory, homes) |

After changing allowlists, CLAUDE.md, applebox-start or tinyproxy.conf: run `applebox rebuild`.
After changing the Containerfile: run `applebox update`.
After changing `~/.zsh_applebox`: run `source ~/.zshrc`.

### The safe way to edit

1. Make a backup first.
2. Edit the file in VS Code (not TextEdit, which can break quotes).
3. Rebuild or reload.
4. Check it works.
5. If it breaks, restore the backup.

### Example: add Python 3 to the box

Step 1. Check if Python is already there:

```
cd ~/Developer/ANY-PROJECT
applebox
python3 --version
exit
```

Step 2. Back up the recipe:

```
cp ~/.config/applebox/Containerfile ~/.config/applebox/Containerfile.bak
```

Step 3. Add the Python line to the end of the recipe:

```
cat >> ~/.config/applebox/Containerfile <<'EOF'
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-pip python3-venv && rm -rf /var/lib/apt/lists/*
EOF
```

Step 4. Rebuild and test:

```
applebox update
cd ~/Developer/ANY-PROJECT
applebox
python3 --version
pip3 --version
exit
```

### Using Python inside the box

Always use a virtual environment inside your project:

```
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python3 main.py
```

Add `.venv` to the project's `.gitignore`. PyPI is already on the allowlist.

### Example: add any other Linux tool

Same steps as Python, just change the package names. For example `jq` and `ripgrep`:

```
cp ~/.config/applebox/Containerfile ~/.config/applebox/Containerfile.bak
cat >> ~/.config/applebox/Containerfile <<'EOF'
RUN apt-get update && apt-get install -y --no-install-recommends jq ripgrep && rm -rf /var/lib/apt/lists/*
EOF
applebox update
```

### Example: global CLAUDE.md

Your global CLAUDE.md is built into the box at `/etc/claude-code/CLAUDE.md`. Claude Code loads it in every project and every client home, and nothing inside a project can change it.

```
open -a "Visual Studio Code" ~/.config/applebox/CLAUDE.md
```

Save, then:

```
applebox rebuild
```

To check Claude sees it: start applebox, run `claude`, type `/memory`. It should list `/etc/claude-code/CLAUDE.md`.

Per-client extras go in `~/.claude/CLAUDE.md` inside that client's box. Per-project rules go in a `CLAUDE.md` in the repo root.

### Example: change the Node version

```
cp ~/.config/applebox/Containerfile ~/.config/applebox/Containerfile.bak
open -a "Visual Studio Code" ~/.config/applebox/Containerfile
```

Change the first line, for example from `FROM node:24` to `FROM node:26`. Save, then:

```
applebox update
```

### Example: give the box more memory

If installs or builds stop with `Killed`, the box ran out of memory.

```
cp ~/.zsh_applebox ~/.zsh_applebox.bak
open -a "Visual Studio Code" ~/.zsh_applebox
```

Find `--memory 3G` and change it to `--memory 4G`. Save, then:

```
source ~/.zshrc
```

On an 8 GB Mac, do not go above 4G.

### Something broke after editing? Restore a backup

Your own backups:

```
cp ~/.config/applebox/Containerfile.bak ~/.config/applebox/Containerfile
applebox update
```

```
cp ~/.zsh_applebox.bak ~/.zsh_applebox
source ~/.zshrc
```

Or repair everything by running the setup script again. It keeps your client allowlists and the tools you added:

```
bash ~/.config/applebox/applebox-network-setup.sh
source ~/.zshrc
```

Each run saves your previous setup in a folder like `~/.config/applebox-backups/YYYYMMDD-HHMMSS`. To see them:

```
ls -d ~/.config/applebox-backups/*
```

Moving to a new Mac? Copy `~/.config/applebox/` across first, so you keep your client allowlists and `CLAUDE.md`. Then follow section 0.

---

## 8. Troubleshooting

| Problem | Fix |
|---|---|
| `applebox: run this inside a project folder under ~/Developer` | You are in the wrong folder. `cd ~/Developer/YOUR-PROJECT` first. |
| `applebox not found` | Run `source ~/.zshrc`. If it still fails, run `zsh -n ~/.zshrc` to find a broken line. |
| `parse error` when opening Terminal | Something in `~/.zshrc` is broken. Run `zsh -n ~/.zshrc` to see the line number, then fix that line. |
| `container: command not found` or errors after reboot | Run `brew services start container`. |
| `firewall setup failed` | The box could not set up the firewall, so it refused to start. Run `applebox update` and try again. If it still fails, tell Claude (chat). |
| `firewall test failed: ...` | The lock is not working, so the box refused to start. Tell Claude (chat). Until it is fixed, `--open` works, for trusted projects only. |
| `this folder contains another git repo` | You are in a folder that holds several repos. `cd` into one repo and start there. |
| `no valid user id was passed in` | You started the box some other way. Always start it with the `applebox` command. If you did, re-run the setup script. |
| `network LOCKED - ... npm registry could not be reached` | Check your Mac's internet. If the internet is fine, check `base.txt` still has `registry.npmjs.org`. |
| Install or request fails with 403 / proxy error | A site is blocked. See "When something is blocked" (section 3). |
| `npm install` fails on a `github:` or `git+https://github.com/...` dependency | Run `applebox allow github.com -c CLIENT`, then restart the box. |
| An empty `.vscode` or `.git` folder appeared in a project | Normal. applebox hides these from the box and needs a placeholder. An empty `.git` folder does not make a folder a git repo, and git ignores empty folders. |
| Box will not start in a git worktree (where `.git` is a file) | Not supported. Use the main clone of the repo. |
| `WARNING - git/editor/agent config files changed` when you exit | See "If you see a WARNING when you exit" (section 2). |
| `EACCES` / `permission denied` in `node_modules` or the home | Old files made as root. On your Mac, move `node_modules` to the Trash and reinstall in the box. For the home: `applebox wipe NAME`. |
| `npm install -g` fails | Expected. Use `npx`, or add the tool to the recipe. |
| Box already running / name already in use | Use `applebox join` (or `applebox join -c CLIENT`), or `container stop applebox-home`. |
| `applebox join` says the box is not running | Start the box first with `applebox` (same `-c` name) in another tab. |
| Port already in use | Another box or app is using that port. Exit it or pick another port. |
| Browser cannot open localhost | Check the port matches the one you opened. For Vite, add `-- --host 0.0.0.0`. Other servers must listen on `0.0.0.0`, not `localhost`. |
| Page does not update when you save | Add `server: { watch: { usePolling: true } }` to `vite.config`. |
| `Killed` during install or build | Out of memory. See "give the box more memory". |
| Things slow down with Claude and dev server both running | They share one memory limit. Raise `--memory 3G` to `4G`. |
| Claude asks to log in every time | Check `applebox list` shows the home. If it does, tell Claude (chat). |
| Mac disk filling up | Run `applebox cleanup`. To see which client homes are big: `du -sh ~/Library/Application\ Support/com.apple.container/volumes/*`, then `applebox wipe NAME` for ones you no longer need. |
| `applebox update` fails | Read the error. Restore a backup (section 7) and try again. |

---

## 9. If you think a repo is infected

1. Type `exit` to leave the box.
2. Check what it tried to reach (before exiting, from another tab): `applebox blocked -c CLIENT`
3. Wipe that home:

```
applebox wipe CLIENT
```

4. On your Mac, clean the project:

```
cd ~/Developer/THE-REPO
mv node_modules ~/.Trash/node_modules-suspect
git status
git diff
```

Undo any changes you did not make, or delete the folder and clone it again.

5. Log in to Claude Code again next time (fresh login).
6. If anything secret was in that project's `.env`, change those keys.
