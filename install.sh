#!/bin/sh
# Entry point for dotfiles installers that run a script from the repo root,
# such as `coder dotfiles` and GitHub Codespaces. It installs no packages.
# It downloads the chezmoi binary if it is missing, then applies this clone.
#
# These installers run with no terminal, so the answers to the chezmoi init
# prompts come from the environment:
#   DOTFILES_WORK   isWork answer (default: true)
#   DOTFILES_EMAIL  git email (default: $GIT_AUTHOR_EMAIL, which Coder sets,
#                   then the existing global git user.email)
# Keep the prompt text in sync with .chezmoi.toml.tmpl.
set -eu

src=$(cd -- "$(dirname -- "$0")" && pwd -P)

if command -v chezmoi >/dev/null 2>&1; then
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
exec "$chezmoi" init --apply --force --no-tty --promptDefaults --source "$src" "$@"
