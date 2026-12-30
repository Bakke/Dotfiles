# Bakke’s dotfiles
Mainly for Arch Linux desktop, but also works for Ubuntu servers.

## Install
```
# Clone repo
git clone https://github.com/Bakke/dotfiles.git ~/.dotfiles

# Run install script
~/.dotfiles/install.sh

# Rerun after changes (safe to repeat, only adds)
git -C ~/.dotfiles pull && ~/.dotfiles/install.sh

# Answers to the optional-groups questions are saved in
# ~/.config/dotfiles-install.conf; pass --ask to answer them again
~/.dotfiles/install.sh --ask

# Upgrade system and AUR packages, Node, yarn/dotnet/composer globals,
# Neovim plugins and submodules (commit lazy-lock.json and submodules after)
~/.dotfiles/update.sh
```

## Filen sync (Claude Code sessions, zsh history)
`filen-sync` keeps per-machine state in step between machines through the
Filen mount, in `~/Filen/sync/`. If `~/Filen` is not mounted nothing is synced.

- `claude`: sessions, per-project memory, `/rewind` history, plans, tasks,
  personal rules and the identity-leak block list, as listed in
  `config/filen-sync/claude.filter`. Synced both ways with `rclone bisync`, and
  only when something changed. Deletions spread, Claude Code's own 30-day
  cleanup included. What a sync replaces or deletes is kept 14 days in
  `~/.local/state/filen-sync/claude/replaced/<day>/` (the last version of each
  day). To remove a session for good, delete it there too, on every machine.
  Prompt history (`history.jsonl`) is not synced.

  First sync on a machine: copy those folders of `~/.claude` somewhere else,
  run `filen-sync --resync` and wait until Filen has uploaded everything. The
  result is the union of the machine and Filen; the newer file wins.

  `~/.local/state/filen-sync/claude/problem` exists when a sync needs you:

  | It says | Do |
  |---|---|
  | run `filen-sync --resync` | that; files deleted since the last sync may return |
  | `filen-sync --force` | more than half of the files would go: only if that is right, on each machine that asks |
  | delete `.conflict` file(s) | a file changed on two machines: the newer kept its name, the other is beside it; syncing goes on. Session copies that differ only in cost counters or the last-prompt marker are removed by themselves |

  `claude` (a function in `system/function`) first fetches what the other machines
  synced, so `/resume`, `claude --resume` and `claude -c` see it. It starts at once
  when there is nothing new, waits at most 60 s, once, when there is (Ctrl-C skips),
  and prints the problem above, that the last sync failed or that Filen is not running.

  Leave a session with `/exit` before you continue it on another machine. A
  window left open keeps its old conversation, and typing in it splits the session.
- `zsh`: `~/.zsh_history`, which needs `EXTENDED_HISTORY` (set in `system/env`).
  One entry per command: the newest use on any host wins, capped to the newest
  `SAVEHIST` entries (read from `system/env`, override with
  `FILEN_SYNC_ZSH_KEEP`). A missing entry is never taken as deleted, so a
  damaged or emptied file is refilled from Filen, and a line removed from the
  file by hand comes back. Delete with `histdel` instead:

```
histdel                                     # pick in fzf: Tab marks, Enter deletes
histdel --edit                              # remove lines from a copy in $EDITOR
```

  Deletions apply on every machine at its next sync. Only a hash of the command
  is kept (`~/.local/state/filen-sync/zsh/deleted`). Other running shells keep a
  deleted entry in memory until they exit, but do not write it back. To retire a
  machine, delete its `zsh/hosts/<host-id>/` and `claude/lists/<host-id>` in `~/Filen/sync/`.

Files: `scripts/filen-sync`, `scripts/zsh-history`, `config/filen-sync/claude.filter`,
`config/systemd/user/filen-sync.{service,timer}`,
`install/common/filen-sync.sh` (installer, also offered by `install/arch.sh`).
Tests: each file in `tests/` runs on its own.

```
# Set up on a machine (idempotent; host ids must differ between machines,
# default is hostname + part of /etc/machine-id)
~/.dotfiles/install/common/filen-sync.sh [host-id] [--no-hooks]

filen-sync [module...]                      # manual run, e.g. `filen-sync zsh`
journalctl --user -u filen-sync -n 50       # logs
```

The installer symlinks the script and units, enables a 1 min timer, and adds
`Stop`/`SessionEnd` hooks to `~/.claude/settings.json` that kick the service
(backup in `settings.json.pre-filen-sync.bak`). Config overrides go in
`~/.config/filen-sync.conf` (`FILEN_SYNC_HOST_ID`, `FILEN_SYNC_MODULES`,
`FILEN_SYNC_MOUNT`, ...). Requires the same username and project paths on both
machines, a systemd user instance, rsync, rclone, jq, gawk and python.

DBeaver preferences (including keybindings) are copied by hand, never by the
timer: `push:dbeaver` sends this machine's preference files to
`~/Filen/sync/dbeaver/shared/`, `pull:dbeaver` copies them in. DBeaver must be
closed. A pull keeps preference files only this machine has and first copies
the local ones to `~/.local/state/filen-sync/dbeaver/prev/<timestamp>/`. Push
refuses while another machine's push has not been pulled here. Saved passwords
are never synced. Both machines need the same dotfiles revision.

```
filen-sync push:dbeaver [--force]           # --force overwrites an unpulled push
filen-sync pull:dbeaver
```

## Home backup (restic)
`home-backup` makes a daily encrypted backup of the paths in
`config/home-backup/include`, minus `config/home-backup/exclude`. Anything not
listed is not backed up. A timer checks every hour whether one is due, so sleep
or no network only delays it. A failed run, or 3 days offline, shows a
notification, at most once a day. It never removes old backups.

Credentials are left out and must be restored by hand: SSH and GPG keys,
database logins, `.env` files, Terraform state, and app and browser logins.
Docker volumes are not included either.

```
# Set up on a machine: create the repository with `restic init`, set restic's
# RESTIC_* variables in ~/.config/home-backup.conf (chmod 600), then
home-backup now
systemctl --user enable --now home-backup.timer

home-backup                                 # help
home-backup status                          # last backup, failures and all backups
journalctl --user -u home-backup -n 50      # logs of the automatic runs
tests/home-backup.sh                        # self-check
```

Restore, on any machine with restic, the storage login and the backup password.
Use rclone 1.76.1 or newer with Filen: older versions can store damaged files.

```
export RESTIC_REPOSITORY=<address>
restic snapshots
restic ls latest | less
restic restore latest --target ~/restored                             # everything
restic restore latest --target ~/restored --include /projects/<name>  # one folder
```

Paths in a backup start at the home folder, so `~/projects` is `/projects`.
Restore to a separate folder, compare, then move the files into place.

About once a month, check the backup and remove old ones by hand. Look at the list first.
`home-backup restic` runs any restic command with this machine's repository and password:

```
home-backup restic check --read-data
home-backup restic forget --group-by host --keep-tag pre-format --keep-daily 7 --keep-weekly 5 --keep-monthly 12 --dry-run
```

Backups tagged `pre-format` are always kept (`home-backup restic tag --add pre-format <id>`).
The same command with `--prune` instead of `--dry-run` deletes them. On Filen,
deleted files stay in the trash and use space until it is emptied. Do not use
`rclone cleanup`: it empties the trash of the whole account.

## Atlassian MCP (Bitbucket PRs for Claude Code)
Claude Code opens Bitbucket PRs and reads pipeline logs through the Atlassian
Rovo MCP server (`https://mcp.atlassian.com/v2/mcp`). Merge is denied and other
writes go through an allowlist hook that permits only PR creation, comments and
tasks. The hook also requires new PRs to close the source branch after merge.
Approve, request changes, commits, branches and pipeline runs stay manual.

Files: `scripts/atlassian-mcp-headers` (auth header from the keyring),
`config/claude/hooks/atlassian-write-allowlist`, `install/common/atlassian-mcp.sh`
(installer, run by `install/arch.sh` on full installs).

**Once per organization (org admin):** in admin.atlassian.com, check that the
Bitbucket workspace is linked to the organization, then enable API token
authentication under Rovo → Rovo MCP Server. This applies to all users. If the
org has an IP allowlist, it also applies to MCP calls made with API tokens.

**Per user and machine:**
1. Create a token at
   `https://id.atlassian.com/manage-profile/security/api-tokens?autofillToken&expiryDays=max&appId=mcp-v2&selectedScopes=all`.
   That link preselects every product. Untick all scopes except
   `read:bitbucket:agent-interface` and `write:bitbucket:agent-interface`.
   Note the expiry date. The token is shown only once.
2. Store it as `email:token` in the keyring:
   ```
   secret-tool store --label 'Atlassian MCP' service atlassian-mcp
   ```
3. Run the installer, then check the connection:
   ```
   ~/.dotfiles/install/common/atlassian-mcp.sh
   claude mcp get atlassian                    # Status: Connected
   ```

The installer registers the server at user scope in `~/.claude.json`. It also
adds the hook and deny rules (`executeDestructive`, and `secret-tool` and
`atlassian-mcp-headers` in Bash) to `~/.claude/settings.json`
(backup in `settings.json.pre-atlassian-mcp.bak`). Changes apply to new sessions.

To rotate the token, create a new one, rerun step 2 (it overwrites the entry),
then revoke the old token.

If the server connects but `discover` finds no Bitbucket operations, the token
has classic Bitbucket scopes instead of the agent-interface ones above, and
needs to be recreated.

## Identity-leak hook (Claude Code)
A `PreToolUse` hook on `Bash`, `WebFetch` and `WebSearch` blocks any call whose
command, URL, prompt or query contains a personal identifier: the claude.ai
account email, the global and repo-local git `user.email`, and every line of
`~/.claude/private/block-strings`. Matching ignores case, percent-encoding and
`+`/space. It also blocks every call when it cannot check one (no `jq`,
unreadable input or `~/.claude.json`). Values built at run time, such as
`$(git config user.email)`, still get through.

Files: `config/claude/hooks/block-identity-leak.sh`,
`install/common/identity-leak-hook.sh` (installer, run by `install/arch.sh`).

The block list lives outside the repo and the Filen `claude` module syncs it
between machines. Create it once, one string per line, and don't paste the
values into a Claude session:
```
nvim ~/.claude/private/block-strings
```

The installer creates `~/.claude/private` (mode 700) and adds the hook and a
`Read` deny rule for that folder to
`~/.claude/settings.json` (backup in `settings.json.pre-identity-leak-hook.bak`).
Changes apply to new sessions.

## Encrypted Arch laptop (LUKS, Btrfs, Secure Boot)
For an archinstall setup with LUKS2, Btrfs, systemd-boot and unified kernel images (UKI).
`install.sh` sets up the firewall, private Docker ports, power profiles, zram tuning, cache
cleanup, a MAC address per Wi-Fi network and, on Btrfs, Snapper. The steps below are done by
hand, because a mistake can lock you out. Keep the Arch install USB at hand.

### 1. Back up the LUKS header
A damaged header makes the disk unreadable, even with the passphrase. Keep a copy in 1Password, and
make sure you can open 1Password without this laptop. `lsblk -f` shows the `crypto_LUKS` partition.
The file is only kept in memory (`$XDG_RUNTIME_DIR`), never on the disk:
```
sudo cryptsetup luksHeaderBackup /dev/<luks-partition> --header-backup-file $XDG_RUNTIME_DIR/luks-header.img
sudo chown $USER $XDG_RUNTIME_DIR/luks-header.img
op document create $XDG_RUNTIME_DIR/luks-header.img --title "LUKS header <laptop> <date>"
```
Download it again and check that the passphrase opens the downloaded copy:
```
op document get "LUKS header <laptop> <date>" --out-file $XDG_RUNTIME_DIR/luks-check.img
cmp $XDG_RUNTIME_DIR/luks-header.img $XDG_RUNTIME_DIR/luks-check.img
sudo cryptsetup open --test-passphrase --header $XDG_RUNTIME_DIR/luks-check.img /dev/<luks-partition>
```
No output from `cmp` and no error after the passphrase means the copy is good. Only then:
```
rm -f $XDG_RUNTIME_DIR/luks-header.img $XDG_RUNTIME_DIR/luks-check.img
```
The copy keeps accepting the passphrase it was made with. After changing the passphrase, save a new
copy and delete the old one, also from Recently Deleted.

Only if the header is damaged: download the file on another device and copy it to a second USB stick.
Start the install USB (Secure Boot off), run `loadkeys no`, mount the stick and test the copy:
```
cryptsetup open --test-passphrase --header <usb>/luks-header.img /dev/<luks-partition>
```
Only if that works, restore it. This replaces all current passphrases:
```
cryptsetup luksHeaderRestore /dev/<luks-partition> --header-backup-file <usb>/luks-header.img
```

### 2. Secure Boot
Only when the laptop starts normally and step 1 is done. Menu names are HP's and can differ.
Update the BIOS first, on AC power: `fwupdmgr refresh`, then `fwupdmgr update`. Without the refresh, a
new installation finds no updates. On a ThinkPad, skip the Sure Start setting and use "Reset to Setup
Mode". Never leave out `-m` in step 3: ThinkPads have been bricked without
Microsoft's keys. If sbctl says the system is not booted with UEFI, stop and choose "Restore Factory
Keys".

1. Install sbctl with `sudo pacman -Syu --needed sbctl`, restart and check that everything works.
2. In the BIOS (F10 on HP):
   - Save a new administrator password in the password manager, then set it. Without one, anyone can
     turn Secure Boot off; a lost one is hard or impossible to reset.
   - Turn off "Sure Start Secure Boot Keys Protection" and Secure Boot, save, and enter the BIOS again.
   - Clear the Secure Boot keys and save. Type the code if one is shown at restart. Start Arch.
3. Run `sudo sbctl status` and stop unless it says Setup Mode: Enabled. Then create and enroll keys.
   `-m` keeps Microsoft's keys and `-f` the manufacturer's, which firmware and BIOS updates may need:
   ```
   sudo sbctl create-keys
   sudo sbctl enroll-keys -m -f
   ```
   On a ThinkPad, use `-a -m` instead. "Reset to Setup Mode" keeps Lenovo's keys and `-a` preserves
   them; `-f` finds no keys there and would drop them without a warning.

   If it says "File is immutable", run `sudo chattr -i` on the files it names and repeat.
4. Sign the boot loader, the UKI and the firmware updater. `-s` makes later updates sign them again:
   ```
   sudo sbctl sign -s /boot/EFI/BOOT/BOOTX64.EFI
   sudo sbctl sign -s /boot/EFI/systemd/systemd-bootx64.efi
   sudo sbctl sign -s /boot/EFI/Linux/arch-linux.efi
   sudo sbctl sign -s -o /usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed /usr/lib/systemd/boot/efi/systemd-bootx64.efi
   sudo sbctl sign -s -o /usr/lib/fwupd/efi/fwupdx64.efi.signed /usr/lib/fwupd/efi/fwupdx64.efi
   sudo systemctl enable systemd-boot-update.service
   ```
   **Never sign `/boot/vmlinuz-linux`**, although `sbctl verify` lists it as unsigned. A signed bare
   kernel starts with a changed initramfs or command line, which is what the UKI prevents.

   In `/etc/fwupd/fwupd.conf`, set `DisableShimForSecureBoot=true` under `[uefi_capsule]`.
5. Check before turning Secure Boot on:
   ```
   sudo sbctl list-files
   sudo sbctl verify
   sudo sbctl status
   ```
   `list-files` must show all five files above, `verify` may report only `vmlinuz-linux` as unsigned,
   and `status` must say Setup Mode: Disabled. Leave files under `EFI/HP` alone.
6. In the BIOS, turn on Secure Boot and the keys protection again. Then `sudo sbctl status` in Arch
   says that Secure Boot is enabled.
7. Clearing the keys also emptied `dbx`, the list of blocked boot loaders. A ThinkPad keeps it, but it
   can be years old. Find the device ID of
   "UEFI dbx" in `fwupdmgr get-devices` and update only that one. Without the ID, BIOS updates are
   offered too:
   ```
   fwupdmgr refresh
   fwupdmgr update <dbx-id>
   ```
   Restart. `fwupdmgr get-devices <dbx-id>` must show a current version above 0. If the update is
   refused, do not use `--force`.

If it does not start, turn Secure Boot off in the BIOS, start Arch and repeat the checks. The Arch
install USB also starts only with Secure Boot off.

### 3. Undo a package update
One bad package: install the older version from the cache (three versions are kept). Repo packages
only. Downgrade packages that belong together in one command:
```
ls /var/cache/pacman/pkg/<package>-*
sudo pacman -U <file from the list>
```

A whole update: Snapper keeps about the last 10 pacman transactions, each as a pair of snapshots.
`status` shows what would be put back:
```
sudo snapper -c root list
sudo snapper -c root status <pre>..<post>
sudo snapper -c root undochange <pre>..<post>
```
Then, always before restarting, rebuild the kernel image on the boot partition, which is not in the
snapshots, to match the undone system:
```
sudo pacman -U "/var/cache/pacman/pkg/linux-$(pacman -Q linux | cut -d' ' -f2)-x86_64.pkg.tar.zst"
```
- If that file is missing, do not restart: give `pacman -U` the same file name from
  `https://archive.archlinux.org/packages/l/linux/`. Do not use `pacman -S linux`, it installs the
  newest kernel. Install nothing else until the next full `pacman -Syu`.
- Undo the newest pair first, then the next older one, until the bad update is undone. Skip pairs made
  by the `pacman -U` line, and run that line once, at the end. Later edits to the same files are lost.
- An interrupted update has only a pre snapshot. Only if it is the last one in the list, use
  `<pre>..0`. This also undoes every other change to the system since then. Then, with no pacman
  running, `sudo rm -f /var/lib/pacman/db.lck`.
- Never use a range that includes the Secure Boot setup or the Docker move below.
- `/home`, logs and Docker's data are not in the snapshots. Snapshots are not backups.

If the laptop no longer starts, start the install USB (Secure Boot off). `loadkeys` sets the keyboard
layout for the passphrase:
```
loadkeys no
cryptsetup open /dev/<luks-partition> root
mount -o subvol=@ /dev/mapper/root /mnt
mount -o subvol=@pkg /dev/mapper/root /mnt/var/cache/pacman/pkg
mount /dev/<boot-partition> /mnt/boot
arch-chroot /mnt
snapper --no-dbus -c root list
snapper --no-dbus -c root undochange <pre>..<post>
```
Then run the `pacman -U` line without `sudo`. If the laptop was hibernated, also run
`mkswap /swap/swapfile`, or it resumes the old session on a changed disk and can corrupt it.
Finish with `exit`, `umount -R /mnt` and a restart.

If Docker was installed before Snapper, `install.sh` says that `/var/lib/docker` or
`/var/lib/containerd` is not a subvolume. Move them while Docker is stopped. Stop if a `.old`
directory already exists, or at the first error:
```
sudo systemctl stop docker.socket docker containerd
for d in docker containerd; do
  sudo mv -T /var/lib/$d /var/lib/$d.old &&
  sudo btrfs subvolume create /var/lib/$d &&
  sudo chmod --reference=/var/lib/$d.old /var/lib/$d &&
  sudo cp -a --reflink=always /var/lib/$d.old/. /var/lib/$d/ || break
done
```
Only if there was no error, run `sudo systemctl start containerd docker.socket docker`.
Delete the `.old` copies when the containers and their data work.

### 4. Hibernation (optional)
Sleep keeps the disk key in memory; hibernation does not. It needs a swap file as large as the RAM:
```
sudo btrfs subvolume create /swap
sudo btrfs filesystem mkswapfile --size <RAM>g /swap/swapfile
echo '/swap/swapfile none swap defaults,pri=0 0 0' | sudo tee -a /etc/fstab
sudo swapon -a
```
Add `resume` after `encrypt` in `HOOKS` in `/etc/mkinitcpio.conf`, run `sudo mkinitcpio -P`, restart
and try `systemctl hibernate`. After a kernel update, restart before hibernating.
Before changing anything on a hibernated laptop from the install USB, read the `mkswap` step in section 3.

### 5. Failed TPM services
With the default `udev` and `encrypt` hooks, systemd 263 lists `systemd-tpm2-setup-early`,
`systemd-pcrproduct` and `systemd-pcrlogin@` as failed at every startup: they need systemd in the
initramfs ([systemd issue 45599](https://github.com/systemd/systemd/issues/45599)). If the TPM does
not unlock the disk, mask them and restart:
```
sudo systemctl mask systemd-tpm2-setup-early.service systemd-pcrproduct.service 'systemd-pcrlogin@.service'
```
Run the same line with `unmask` before switching to the `systemd` hook, or when the issue is fixed.
