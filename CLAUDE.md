# Dotfiles — CLAUDE.md

> **This file is context for the AI assistant, not human documentation.**
> Keep entries here terse and implementation-focused (file paths, conventions, gotchas).
> Anything a human would want to read — keymaps, usage guides, feature descriptions — belongs in `README.md`.

Cross-platform dotfiles managed with [chezmoi](https://www.chezmoi.io/). Supports macOS, Ubuntu/Debian, and Arch/Manjaro. No secrets are templated in — machine secrets live in the unmanaged `~/.env.local` (see README). Per-machine answers (`isWork`, git `email`) are prompted for on `chezmoi init` by `.chezmoi.toml.tmpl`.

## Repository Structure

```
dotfiles/
├── bin/
│   ├── executable_bootstrap.sh    # Cross-platform machine setup script
│   ├── executable_sharpen         # Files a @claude GitHub issue from any prompt
│   ├── executable_test.sh         # Local test runner (mirrors CI)
│   └── executable_test_bootstrap_ubuntu.sh  # E2E bootstrap in ubuntu:26.04 docker (local only, slow)
├── dot_config/
│   ├── mise/config.toml           # mise global config — personal runtime defaults (lowest priority)
│   └── nvim/                      # Neovim config (Lua, lazy.nvim)
│       ├── init.lua               # Entry point — bootstraps lazy.nvim
│       └── lua/
│           ├── editor/            # Core settings (options, keymaps, autocmds)
│           └── features/          # Plugin specs (claude, colorscheme, completion, fuzzy_find, git_worktree, lsp, syntax, terminal)
├── private_dot_claude/            # Personal Claude preferences (private)
│   ├── CLAUDE.md                  # Personal coding preferences (synced to ~/.claude/CLAUDE.md)
│   └── skills/                    # Claude Code skills (synced to ~/.claude/skills/<name>/SKILL.md)
├── .github/workflows/ci.yml      # GitHub Actions CI pipeline
├── .chezmoiignore                 # OS-conditional file exclusions
├── dot_zshrc.tmpl                 # Zsh config — templated per OS
├── dot_gitconfig.tmpl             # Git config — templated
├── dot_macos                      # macOS system preferences (skipped on Linux)
├── Brewfile                       # Homebrew packages and casks (macOS)
└── README.md                      # User-facing setup documentation
```

## Chezmoi Conventions

- `dot_` prefix → dotfile (e.g. `dot_zshrc.tmpl` → `~/.zshrc`)
- `private_dot_` prefix → private dotfile with restricted permissions
- `.tmpl` suffix → chezmoi template with variable substitution and OS conditionals
- `executable_` prefix → file gets executable permission when applied
- `.chezmoiignore` excludes files conditionally (e.g. `.macos` excluded on non-Darwin)
- `.chezmoi.toml.tmpl` prompts once (`promptBoolOnce`/`promptStringOnce`) for `isWork` and `email`, stored under `[data]` in `~/.config/chezmoi/chezmoi.toml`. Never commit a work email — it is only entered at init time
- `dot_gitconfig.tmpl` writes `merge.conflictStyle = zdiff3` only on git 2.35+ (from `git --version` at apply time) and `diff3` otherwise. Git 2.34 on the Coder image fails every checkout on `zdiff3`
- `isWork` gates MDM-unsafe behaviour: `.chezmoiignore` drops `.macos`; bootstrap skips running `~/.macos` and the final reboot; bootstrap exports `HOMEBREW_DOTFILES_WORK=1|0` so the `Brewfile` skips personal-only casks (e.g. firefox). The `HOMEBREW_` prefix is mandatory — `brew bundle` strips all other env vars before evaluating the Brewfile. Bootstrap pre-answers the prompt via `--promptBool "<prompt text>=…"` — `install.sh` (repo root, for `coder dotfiles` and Codespaces) does the same with `--promptBool`/`--promptString`. Keep the prompt text in sync between `.chezmoi.toml.tmpl`, bootstrap and `install.sh`
- Coder workspaces: `.chezmoiignore` applies `dot_config/mise/conf.d/coder.toml` only when `$CODER` is set (`env "CODER"`). `install.sh` installs mise and runs `mise install` only when `CODER=true`. The file lists prebuilt tools, sets `CC` to `~/.local/bin/zig-cc` for nvim-treesitter (main branch builds parsers with the `tree-sitter` CLI). The wrapper (`dot_local/bin/executable_zig-cc`, also Coder-only) rewrites `x86_64-unknown-linux-gnu` to `x86_64-linux-gnu`, because `zig cc` rejects Rust target names, and uses `disable_tools` for runtimes that compile. tree-sitter-cli is built with cargo (`cargo.binstall = false`), because official builds need glibc 2.39 and the Coder image (Ubuntu 22.04) has 2.35. `zig-ar` is `AR`, and `zig-cc` is also the Cargo linker. The wrapper maps `-Wl,--dynamic-list=` to `-rdynamic`. Add a tool there only if mise has a prebuilt build of it that runs on glibc 2.35
- No template uses `onepassword*` functions and bootstrap does not require 1Password/`op`. If you add one, CI/test skip logic for 1Password errors is still in place

## Testing

Run all checks locally:

```bash
./bin/executable_test.sh
```

Run a single check:

```bash
./bin/executable_test.sh <check_name>
```

Available checks: `shellcheck`, `shell-syntax`, `lua-lint`, `nvim-startup`, `nvim-filetypes`, `git-config`, `chezmoi-template`, `secret-scan`.

Each check hard-fails if its required tool isn't on `PATH`. Run the full suite only on a machine with the full dep set installed (see README); otherwise invoke checks individually.

### What the tests verify

| Check | What it does |
|---|---|
| `shellcheck` | Lints shell scripts (excludes known-benign SC warnings) |
| `shell-syntax` | `bash -n` on scripts, `zsh -n` on rendered zshrc |
| `lua-lint` | `luacheck` on neovim config (globals: `vim`, no unused-args, no max-line-length) |
| `nvim-startup` | Headless neovim launch with plugin install — catches broken config |
| `nvim-filetypes` | Opens a temp file per filetype (lua, md, py, sh, ts, js, ex, rs, c, rb) — exercises lazy-loaded plugin configs |
| `git-config` | Renders and parses `dot_gitconfig.tmpl` |
| `chezmoi-template` | Renders all `.tmpl` files and `.chezmoiignore` once per `isWork` value, using fixture `[data]` (`isWork`, `email = "test@example.com"`) passed via `--config` so nothing prompts |
| `secret-scan` | Runs `gitleaks` over the working tree to catch committed API keys, tokens, passwords |

### CI

GitHub Actions runs the same checks on every PR and push to `main` — six parallel jobs (`lint`, `lua`, `neovim`, `chezmoi`, `secret-scan`, `ubuntu-packages`). `ubuntu-packages` runs in an `ubuntu:26.04` container: it extracts every package from the `apt-get install` calls inside `install_packages_debian()` (sed range `^install_packages_debian() {` → `^}`, backslash continuations joined) and `apt-get install --dry-run`s them, then `git ls-remote`s every `git clone https://github.com/...` URL in bootstrap. Keep Debian package lists in that form (`sudo apt-get install -y \` + continuation lines) so the extractor sees them. The `neovim` job runs startup and filetype smoke tests as sequential steps; the `chezmoi` job also validates `dot_gitconfig.tmpl` parses as valid git config; the `secret-scan` job runs gitleaks against the full git history (`fetch-depth: 0`) with `--redact` so any findings are never printed verbatim in logs. The neovim binary, lazy.nvim plugin dir, and gitleaks binary are cached between runs. See `.github/workflows/ci.yml`.

## Key Files to Know

- **`dot_zshrc.tmpl`** — Shell config. Uses chezmoi `if eq .chezmoi.os "darwin"` blocks for OS-specific plugin paths. Integrates mise, direnv, zoxide, chezmoi completions, and 1Password completions.
- **`dot_gitconfig.tmpl`** — Git config. Notable aliases: `oops` (amend), `shove` (push --force-with-lease), `l` (log oneline). Uses diff3 conflict style.
- **`dot_config/mise/config.toml`** — Personal default runtime versions, as mise's *global* config (`~/.config/mise/config.toml`, lowest priority). Changed here, applied via `mise install`. Also holds the `[plugins]` entry for dexter. `mise use -g` writes to this managed file — edit via `chezmoi edit` instead.
- **`Brewfile`** — macOS packages. Run `brew bundle` after changes.
- **`bin/executable_bootstrap.sh`** — Full machine setup. Detects OS/distro, installs packages, applies chezmoi, installs runtimes, sets default shell. Non-interactive knobs: `HOMEBREW_DOTFILES_WORK`, `DOTFILES_EMAIL` (→ `--promptString "Git email address=…"`), `DOTFILES_REPO` (default `gar`). Ubuntu package names: `tree-sitter-cli` (not `tree-sitter`, which is Arch-only). There are no precompiled Erlang builds for Ubuntu 26.04, so mise compiles Erlang (kerl), Ruby (ruby-build) and Postgres; their build deps are in the second `apt-get install` in `install_packages_debian()`. E2E: `bin/executable_test_bootstrap_ubuntu.sh` (not in CI, too slow).
- **`dot_config/nvim/`** — Neovim config. Each file in `lua/features/` is a lazy.nvim plugin spec. LSP servers configured: lua_ls, pyright, ts_ls, clangd. Floating terminal via toggleterm.nvim (`<C-\>` to toggle). Claude Code integration via claudecode.nvim (`<leader>ac` to toggle).
- **`private_dot_claude/skills/`** — Claude Code skills. Each subdirectory is a skill with a `SKILL.md` (YAML frontmatter: `name`, `description`) plus optional resource files. Mostly vendored verbatim from [`mattpocock/skills`](https://github.com/mattpocock/skills); the `notes/` skill is locally adapted from upstream's `obsidian-vault` to use `~/notes`. Provenance and re-vend instructions in `private_dot_claude/skills/README.md`. Adding a new skill: `mkdir private_dot_claude/skills/<name> && $EDITOR private_dot_claude/skills/<name>/SKILL.md`.

## Development Workflow

1. Edit files in this repo (they are chezmoi source files, not the live dotfiles)
2. Run `./bin/executable_test.sh` to validate changes
3. **Update `README.md`** if the change affects user-facing behaviour: keymaps, aliases, shell commands, plugins, or workflow
4. Commit and push — CI runs automatically
5. Apply to the local machine with `chezmoi apply` (or `chezmoi update` to pull + apply)

> **Documentation rule:** Any change that adds, removes, or modifies a keymap, shell alias, plugin, CLI tool, or notable workflow **must** include corresponding updates to both `README.md` (reference) and `TUTORIAL.md` (practical usage). CLAUDE.md is for implementation notes only — user-facing docs live in README and TUTORIAL.

### When adding CLI tools or shell setup steps

- **Never require manual post-install steps.** If a tool needs initialisation (e.g. `broot --install`, `foo setup`), add it to `bin/executable_bootstrap.sh` — guarded with an existence check so it's idempotent.
- Add the tool to all three install paths: `Brewfile` (macOS), `install_packages_debian()` (apt), `install_packages_arch()` (pacman). If a tool isn't in a distro's repos, add a fallback or a clear `echo` explaining manual steps.
- Add shell aliases or environment setup to `dot_zshrc.tmpl`, guarded with `command -v` so the config degrades gracefully on machines where the tool isn't installed yet.
- Update `TUTORIAL.md` section 14 (Useful CLI Tools) with a table row and, if the tool warrants it, a dedicated subsection with practical usage examples.

### When editing shell config

- `dot_zshrc.tmpl` is a chezmoi template — keep OS conditionals balanced
- Test with `./bin/executable_test.sh shell-syntax`
- Plugin source paths differ between macOS (Homebrew) and Linux distros

### When editing neovim config

- Each feature is a separate file in `dot_config/nvim/lua/features/`
- Plugin specs use lazy.nvim format (table with plugin URL, dependencies, config function)
- Test with `./bin/executable_test.sh lua-lint` and `./bin/executable_test.sh nvim-startup`
- `vim` is a recognized global in luacheck — no need to declare it
- `syntax.lua` sets `vim.g._ts_force_sync_parsing = true`: 0.12's async treesitter parsing races with render-markdown's sync parse (stale tree → `get_node_text` "Index out of bounds"). Don't remove without re-testing big notes

#### which-key registration

which-key (`lua/features/whichkey.lua`) auto-discovers global keymaps that have a `desc`. **Buffer-local keymaps are not auto-discovered** — any keymap set with `buffer = bufnr` or inside an `on_attach` callback must be explicitly registered:

```lua
local ok, wk = pcall(require, "which-key")
if ok then
  wk.add({
    { "gx", buffer = bufnr, desc = "My keymap" },
  })
end
```

Group labels for leader prefixes live in `wk.add()` inside `whichkey.lua`. Add a new group entry there when introducing a new `<leader>X` prefix.

### Machine-local config

Two escape hatches for machine-specific settings that must not be committed:

- **Neovim:** `~/.config/nvim/lua/local.lua` — loaded at the end of `init.lua` via `dofile()` if present. Not in the chezmoi source, so chezmoi never creates or overwrites it. Use for local LSP servers (`vim.lsp.config` / `vim.lsp.enable`), private plugins, etc.
- **mise:** personal defaults live in the managed `~/.config/mise/config.toml` (global config, lowest priority). Per-machine overrides go in the unmanaged `~/.mise.toml` (or `~/.mise.local.toml`), which beats the global config for any cwd under `$HOME`; per-repo `mise.toml` files beat both. chezmoi never touches `~/.mise.toml` — don't re-add it to the source. Use `[plugins]` there to register tools from private git URLs. Machines that applied the old `dot_mise.toml` still have a stale full `~/.mise.toml` that shadows the global config; chezmoi won't remove it (no `.chezmoiremove`, since work machines use that path for overrides).

### Claude Code inside Neovim

`lua/features/claude.lua` configures [claudecode.nvim](https://github.com/coder/claudecode.nvim). All Claude keymaps use the `<leader>a` prefix — avoid assigning new keymaps there. Diff keymaps use `<leader>d`. See `README.md` for the full keymap reference.

### Git worktrees

`lua/features/git_worktree.lua` configures [git-worktree.nvim](https://github.com/ThePrimeagen/git-worktree.nvim) with Telescope integration. Keymaps use the `<leader>gw` prefix. Shell aliases (`gwl`, `gwa`, `gwd`, `gwp`) are defined in `dot_zshrc.tmpl`. Claude Code's native `--worktree` flag works independently of this plugin — the plugin adds in-editor switching via Telescope.

### Vale (ai-tells)

- Global config `dot_config/vale/dot_vale.ini.tmpl`. Vale merges it under any project `.vale.ini`. Do not set `VALE_CONFIG_PATH`, because it turns off the project config search. macOS reads `~/Library/Application Support/vale/.vale.ini`, a symlink from `private_Library/` (ignored on Linux). Styles go to `~/.local/share/vale/styles` via `run_onchange_after_vale-sync.sh.tmpl`.
- Commit messages: `core.hooksPath = ~/.config/git/hooks`. Every hook name there is a symlink to `dispatch`, which runs `vale-commit-msg` for `commit-msg`, then execs the repo's own `.git/hooks/<name>`. To add a hook type, add a `symlink_<name>` containing `dispatch`. `pre-commit install` refuses while `core.hooksPath` is set: run `GIT_CONFIG_GLOBAL=/dev/null pre-commit install`.
- Claude: `private_dot_claude/hooks/` (PostToolUse on `*.md`, Stop on the final reply). `private_dot_claude/modify_private_settings.json` merges only those hooks into the unmanaged `~/.claude/settings.json` with jq.
- If `vale` is missing, each hook exits 0, so Linux machines (where bootstrap does not install vale) skip the checks.

### When editing templates

- Templates may reference `.isWork` / `.email`; they error without config data, so test with a fixture: `chezmoi --config-format toml --config <(printf '[data]\nisWork = false\nemail = "test@example.com"\n') execute-template --init < file.tmpl`
- `--promptBool`/`--promptString` on `chezmoi init`/`execute-template` match the **prompt text**, not the data key
- Test with `./bin/executable_test.sh chezmoi-template`

## Code Style

- Shell scripts: Bash with `set -euo pipefail`. Must pass `shellcheck` and `bash -n`.
- Lua (neovim): Must pass `luacheck`. Use `vim` global freely. Follow existing lazy.nvim spec patterns.
- Templates: Use chezmoi Go template syntax with `{{- }}` for whitespace trimming.
- Match existing conventions in each file — don't impose different formatting.

## Git Conventions

- Default branch: `main`
- Commit messages: imperative mood, concise (e.g. "Add zsh plugin", "Fix nvim LSP keybind")
- Prefer small, focused commits
- Use `--force-with-lease` instead of `--force`
- Run tests before committing
