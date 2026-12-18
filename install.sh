#!/bin/sh
# Entry point for dotfiles installers that run a script from the repo root,
# such as `coder dotfiles` and GitHub Codespaces. It downloads the chezmoi
# binary if it is missing, then applies this clone. On Coder workspaces it
# also installs mise and the prebuilt tools in dot_config/mise/conf.d/coder.toml
# (no compiling), plus unzip through apt if sudo needs no password.
#
# These installers run with no terminal, so the answers to the chezmoi init
# prompts come from the environment:
#   DOTFILES_WORK   isWork answer (default: true)
#   DOTFILES_EMAIL  git email (default: $GIT_AUTHOR_EMAIL, which Coder sets,
#                   then the existing global git user.email)
# Keep the prompt text in sync with .chezmoi.toml.tmpl.
set -eu

src=$(cd -- "$(dirname -- "$0")" && pwd -P)

# Run it, not just find it: some images ship a snap chezmoi that the user
# cannot run ("cannot track application process").
if chezmoi --version >/dev/null 2>&1; then
  chezmoi=chezmoi
else
  bin_dir="$HOME/.local/bin"
  if command -v curl >/dev/null 2>&1; then
    sh -c "$(curl -fsSL https://get.chezmoi.io)" -- -b "$bin_dir"
  elif command -v wget >/dev/null 2>&1; then
    sh -c "$(wget -qO- https://get.chezmoi.io)" -- -b "$bin_dir"
  else
    echo "install.sh: curl or wget is needed to download chezmoi" >&2
    exit 1
  fi
  chezmoi="$bin_dir/chezmoi"
fi

set -- --promptBool "Is this a work machine (MDM-managed)=${DOTFILES_WORK:-true}"
email=${DOTFILES_EMAIL:-${GIT_AUTHOR_EMAIL:-$(git config --global user.email 2>/dev/null || true)}}
if [ -n "$email" ]; then
  set -- "$@" --promptString "Git email address=$email"
else
  echo "install.sh: no git email found; set DOTFILES_EMAIL" >&2
fi

# --promptDefaults answers any prompt not set above. --force replaces files
# the image already has, such as ~/.zshrc, without asking.
"$chezmoi" init --apply --force --no-tty --promptDefaults --source "$src" "$@"

# Coder workspaces only: install the prebuilt tools that chezmoi just listed
# in ~/.config/mise/conf.d/coder.toml. Later runs skip installed tools.
[ "${CODER:-}" = true ] || exit 0

mise=$(command -v mise || echo "$HOME/.local/bin/mise")
if [ ! -x "$mise" ]; then
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL https://mise.run | MISE_QUIET=1 sh
  else
    wget -qO- https://mise.run | MISE_QUIET=1 sh
  fi
fi

# Mason needs unzip, and mise has no build of it.
if ! command -v unzip >/dev/null 2>&1; then
  if sudo -n true 2>/dev/null; then
    sudo apt-get install -y -qq unzip >/dev/null || echo "install.sh: apt could not install unzip" >&2
  else
    echo "install.sh: unzip is missing and sudo needs a password; Mason can't install zipped servers" >&2
  fi
fi

# A failed tool must not stop the workspace from starting: warn and go on.
# zig and rust go first: mise installs tools in parallel, and cargo links its
# build scripts with zig-cc within seconds, before zig would be downloaded.
cd "$HOME"
{ "$mise" install --yes zig rust && "$mise" install --yes; } ||
  echo "install.sh: mise install failed for some tools; run 'mise install' to retry" >&2
# vale was missing when chezmoi ran its sync script, so sync the styles now.
"$mise" exec -- vale sync >/dev/null || echo "install.sh: vale sync failed" >&2
