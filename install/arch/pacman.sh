#!/bin/bash

apps=(
    base-devel
    cmake
    cpio
    meson
    man-db
    man-pages
    git
    python
    python-pip
    ripgrep
    vim
    neovim
    python-pynvim
    imagemagick
    wget
    curl
    tmux
    ncdu
    btop
    yazi
    resvg # SVG preview in Yazi
    rofi
    rofi-calc
    rofi-emoji
    zoxide # Directory jump
    jq
    fd
    fzf
    bat
    zsh
    zsh-completions
    nmap
    whois
    traceroute
    openbsd-netcat
    lsof
    inetutils # Network utilities (ftp, telnet, etc)
    bind
    vlc
    vlc-plugins-all
    ksnip # Annotate Screenshots
    7zip
    unzip
    go
    rust
    ghostty
    alacritty # Fallback terminal
    xdg-terminal-exec # Starts Terminal=true apps in Ghostty, see config/xdg-terminals.list
    zenity # Dialog boxes
    nautilus # File manager
    sushi # Preview files in Nautilus
    loupe # Image viewer, see config/mimeapps.list
    papers # PDF viewer, see config/mimeapps.list
    nwg-look # GTK theme and icons manager
    rclone
    restic # Home backup
    rsync
    fuse3 # For Filen mounting
    docker
    docker-compose
    postgresql-libs
    pgcli
    dotnet-sdk
    noto-fonts-emoji
    ttf-jetbrains-mono-nerd
    otf-font-awesome
    papirus-icon-theme
    nvm
    libatomic # Needed by the Node binaries nvm downloads, from Node 26
    yarn
    bc # vmrss dependency

    # PHP
    php
    composer

    # Sound and media
    pipewire
    pipewire-pulse
    pipewire-alsa
    pipewire-jack
    sof-firmware # Sound on recent Intel laptops
    wireplumber
    pavucontrol # PulseAudio volume control
    playerctl
    brightnessctl
    hidapi

    # Language servers (LSP)
    lua-language-server
    gopls
    rust-analyzer

    pacman-contrib # paccache, pacdiff
    network-manager-applet # nm-applet
    ufw # Firewall
    power-profiles-daemon # powerprofilesctl, conflicts with tlp
    fwupd # Firmware update daemon
    hyprpolkitagent # Polkit agent for Hyprland
    exfatprogs # exFAT support
    usbutils # Usb utilities
    bolt # Thunderbolt 3 device manager
    bluez # Bluetooth protocol stack
    bluez-utils # bluetoothctl utility
    blueman # Bluetooth GUI manager
    gcr-4 # SSH agent, see env.arch
)

waylandApps=(
    wev # Wayland event viewer (find keycodes etc)
    waybar
    grim
    slurp
    swaync
    wtype
    wl-clipboard
    qt5-wayland
    qt6-wayland
)

hyprApps=(
    hyprland
    xdg-desktop-portal-hyprland # Screen sharing
    hyprlock
    hypridle
    hyprpaper
    hyprpicker
)

swayApps=(
    swaybg
    swayidle
    swaylock
)

i3Apps=(
    feh
    xclip
    i3lock
    i3status
    i3blocks
    arandr
    xss-lock
    lxappearance
    sysstat
)

fullApps=(
    freerdp
    kubectl
    signal-desktop
    solaar # Logitech devices manager
    keyd # Keyboard remapping daemon

    # Gnome Keyring
    libsecret
    gnome-keyring
    seahorse

    # Document and image tooling for Claude, see config/claude/CLAUDE.md
    uv
    pandoc-cli
    typst
    poppler
    qpdf
    tesseract
    tesseract-data-eng
    tesseract-data-nor
    libreoffice-still
    librsvg
    graphviz
    mermaid-cli
)

if [ "$FULL_INSTALL" = "y" ]; then
    apps+=("${fullApps[@]}")
fi

if [ "$HYPR" = "y" ]; then
    apps+=("${waylandApps[@]}" "${hyprApps[@]}")
fi

if [ "$SWAY" = "y" ]; then
    apps+=("${waylandApps[@]}" "${swayApps[@]}")
fi

if [ "$I3" = "y" ]; then
    apps+=("${i3Apps[@]}")
fi

if [ "$(findmnt -no FSTYPE /)" = btrfs ]; then
    apps+=(snapper snap-pac)
fi

# Upgrade only when something is missing: installing against a stale database is a partial upgrade
mapfile -t missing < <(pacman -T "${apps[@]}" || true)
if [ ${#missing[@]} -gt 0 ]; then
    sudo pacman -Syu --needed --noconfirm "${missing[@]}"
fi

systemctl --user enable --now gcr-ssh-agent.socket
