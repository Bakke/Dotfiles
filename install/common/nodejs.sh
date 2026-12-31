#!/bin/bash

. "$HOME/.dotfiles/install/common/nvm-init.sh"

# .zshrc only finds a numeric default alias, not nvm's own lts/*
if ! grep -qsE '^v?[0-9]' "$NVM_DIR/alias/default"; then
    nvm install 26
    nvm alias default 26
fi
command -v yarn > /dev/null || npm install --global yarn

yarn config set prefix ~/.yarn
# Without this the folder depends on whether XDG_DATA_HOME is set
yarn config set global-folder ~/.local/share/yarn/global

yarnPackages=(
    tree-sitter-cli
    vscode-langservers-extracted
    vscode-json-languageserver
    bash-language-server
    dockerfile-language-server-nodejs
    intelephense
    pyright
    svelte-language-server
    # sql-language-server
    yaml-language-server
    twiggy-language-server
    vim-language-server
    @vtsls/language-server
    @vue/language-server
    # @postgres-language-server/cli
    @agentclientprotocol/claude-agent-acp
)

globalPackageJson="$(yarn global dir)/package.json"
missing=()
for package in "${yarnPackages[@]}"; do
    jq -e --arg p "$package" '.dependencies[$p]' "$globalPackageJson" > /dev/null 2>&1 || missing+=("$package")
done

if [ ${#missing[@]} -gt 0 ]; then
    yarn global add "${missing[@]}"
fi
