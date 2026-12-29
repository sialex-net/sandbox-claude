#!/usr/bin/env bash
# stacks/dev.sh — Custom dev environment stack (fork customization)
# Runs INSIDE container after base.sh
set -eo pipefail

main() {
  set -eo pipefail
  echo "Installing dev stack..."

  # Extra apt packages. base.sh (upstream) clears /var/lib/apt/lists, so refresh.
  # libsqlite3-dev is here because nvim-min's Snacks.picker does its own
  # ffi.load("libsqlite3") and needs the plain .so symlink that `-dev` provides.
  sudo apt-get update
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    rsync poppler-utils sqlite3 libsqlite3-dev xdg-utils trash-cli

  printf "\nexport PATH=\"\$HOME/.local/bin:\$PATH\"\n" >> ~/.bashrc

  # atuin
  curl --proto "=https" --tlsv1.2 -LsSf https://setup.atuin.sh | sh -s -- --non-interactive
  printf "\n# atuin\n. \"$HOME/.atuin/bin/env\"\n" >> ~/.bashrc

  # ccstatusline — Claude Code status line (model / tokens / cost).
  # Merge into whatever atuin's installer wrote to ~/.claude/settings.json,
  # or create fresh if absent. bunx resolves at first run (bun installed below).
  mkdir -p ~/.claude
  if [ -f ~/.claude/settings.json ]; then
    jq '. + {statusLine: {type: "command", command: "bunx ccstatusline"}}' \
      ~/.claude/settings.json > ~/.claude/settings.json.tmp \
      && mv ~/.claude/settings.json.tmp ~/.claude/settings.json
  else
    printf '%s\n' '{"statusLine":{"type":"command","command":"bunx ccstatusline"}}' \
      > ~/.claude/settings.json
  fi

  # starship
  curl --proto "=https" --tlsv1.2 -sSf https://starship.rs/install.sh | sh -s -- -y -b ~/.local/bin
  printf '\n# starship\neval "$($HOME/.local/bin/starship init bash)"\n' >> ~/.bashrc
  # Terminal title = sandbox name (hostname without "agent-"). Uses starship's
  # pre-command hook so it coexists with starship's PROMPT_COMMAND.
  printf '\n# terminal title\nstarship_precmd_user_func() { printf "\\033]0;%%s\\007" "${HOSTNAME#agent-}"; }\n' >> ~/.bashrc
  mkdir -p ~/.config
  cat > ~/.config/starship.toml << 'STARSHIP_EOF'
# Every sandbox's workspace is /workspace/project, so folder names are
# useless for telling sandboxes apart. Show the sandbox name (= hostname
# without the "agent-" prefix) at the start of the prompt.
format = "${custom.sandbox}$all"

[custom.sandbox]
description = "Sandbox name"
command = 'echo "${HOSTNAME#agent-}"'
when = true
shell = ["bash", "--noprofile", "--norc"]
format = "[$output]($style) "
style = "bold green"
STARSHIP_EOF

  # mise
  curl --proto "=https" --tlsv1.2 -sSf https://mise.run | sh
  printf "\n# mise\neval \"\$(~/.local/bin/mise activate bash)\"\n" >> ~/.bashrc
  export PATH="$HOME/.local/bin:$PATH"
  eval "$(~/.local/bin/mise activate bash)"

  # Make mise shims and pnpm global bin available to non-interactive login
  # shells (e.g. `sandbox --cmd`), which source /etc/profile but not ~/.bashrc.
  sudo tee /etc/profile.d/99-dev-shims.sh > /dev/null << 'SHIMS_EOF'
export PATH="$HOME/.local/share/mise/shims:$HOME/.local/share/pnpm:$PATH"
SHIMS_EOF

  # bat
  mise use -g -y aqua:sharkdp/bat
  mkdir -p ~/.config/bat/themes
  curl --proto "=https" --tlsv1.2 -sSo ~/.config/bat/themes/tokyonight_night.tmTheme https://raw.githubusercontent.com/folke/tokyonight.nvim/main/extras/sublime/tokyonight_night.tmTheme
  echo "--theme=\"tokyonight_night\"" > ~/.config/bat/config
  echo "--map-syntax \"*.jsonc:JSON\"" >> ~/.config/bat/config
  mise exec -- bat cache --build

  # eza
  mise use -g -y aqua:eza-community/eza

  # zoxide
  mise use -g -y aqua:ajeetdsouza/zoxide
  printf '\n# zoxide\neval "$(zoxide init bash)"\n' >> ~/.bashrc

  # fd
  mise use -g -y aqua:sharkdp/fd

  # gh CLI
  mise use -g -y aqua:cli/cli

  # lazygit
  mise use -g -y aqua:jesseduffield/lazygit

  # stylua (lua formatter; used by nvim-min's conform.nvim for *.lua)
  mise use -g -y aqua:JohnnyMorganz/StyLua
  mkdir -p ~/.config/lazygit
  cat > ~/.config/lazygit/config.yml << 'LAZYGIT_EOF'
os:
  copyToClipboardCmd: "printf '%s' $'\e]52;c;'$(printf '{{text}}' | base64 | tr -d '\n')$'\a' > /dev/tty"
LAZYGIT_EOF

  # node
  mise use -g -y node@26

  # pnpm
  mise use -g -y pnpm@12
  export PNPM_HOME="$HOME/.local/share/pnpm"
  export PATH="$PNPM_HOME/bin:$PATH"
  cat >> ~/.bashrc << 'PNPM_EOF'

# pnpm
export PNPM_HOME="$HOME/.local/share/pnpm"
case ":$PATH:" in
  *":$PNPM_HOME/bin:"*) ;;
  *) export PATH="$PNPM_HOME/bin:$PATH" ;;
esac
PNPM_EOF

  # bun
  mise use -g -y bun@1

  # neovim
  git clone --depth=1 https://github.com/sialex-net/nvim-min ~/.config/nvim
  mise use -g -y neovim@0.12
  mise use -g -y tree-sitter@0.27
  mise use -g -y aqua:LuaLS/lua-language-server
  mise exec -- pnpm add -g --force \
    @vtsls/language-server \
    @tailwindcss/language-server \
    vscode-langservers-extracted \
    yaml-language-server \
    bash-language-server

  # aliases
  cat > ~/.bash_aliases << 'ALIASES_EOF'
# bash
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias .....='cd ../../../..'
alias cdw='cd /workspace/project'

# bun
alias bb='bun run build'
alias bd='bun dev'
alias bt='bun tsc -b'

# eza
alias eza='command eza -l -g --icons --git'
alias l='eza -a'
alias lm='l -s=mod' # sort by date modified (older > newer)
alias lt='l -T --git-ignore' # recurse into directories as tree

# git
alias ga='git add'
alias gaa='git add .'
alias gc='git commit'
alias gca='git commit --amend'
alias gcm='git commit -m'
alias gco='git checkout'
alias gd='git diff'
alias gl='git log'
alias glg='git log --oneline --decorate --graph --all'
alias glo='git log --oneline'
alias gp='git push'
alias gpf='git push --force-with-lease'
alias gs='git status'
alias gsw='git switch'
alias gswm='git switch main'

# lazygit
alias lg='lazygit'

# neovim
alias nv='nvim'

# pnpm
alias pa='pnpm add'
alias pb='pnpm build'
alias pd='pnpm dev'
alias pi='pnpm install'
alias po='pnpm outdated'
alias pp='pnpm preview'
alias pt='pnpm tsc -b'
ALIASES_EOF

  echo "Dev stack complete"
}

# install everything under /home/ubuntu/ instead of /root/
if [ "$(id -u)" = "0" ]; then
  exec su - ubuntu -c "$(declare -f main); main"
fi

main
