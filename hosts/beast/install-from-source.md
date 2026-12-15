# Installing beast from its from-source store

This reinstalls `beast` on ext4, seeded from the from-source build on the
Samsung SATA SSD (label `store`), so the new system starts with every package
built locally from nixpkgs' hex0 seed. Nothing is downloaded from
cache.nixos.org and nothing big is rebuilt: the install copies the finished
store, then builds only the few derivations that change with the new disk
UUIDs (fstab, the initrd, `etc` and the system toplevel).

The copy includes the build-time closure (sources, the bootstrap chain,
`stage0-posix-1.9.1-source`), not just the runtime closure. With
`substitute = false`, beast can't rebuild stdenv without `stage0-posix-source`:
its builder fails on purpose, so it can't be fetched or built, only copied.
`keep-outputs = true` in `hosts/beast/configuration.nix` keeps it from then on.

## Disks

| Disk | Model | Role |
| --- | --- | --- |
| `nvme0n1` | Sabrent Rocket 4.0 1TB | **Wiped.** p1 = ESP (vfat, `/efi`), p2 = ext4 (`/`) |
| `sda` | Samsung SSD 850 EVO 500GB | The `store` SSD: from-source store and home backup. Read only |
| `sdb` | Kingston SA400 960GB | Old Gentoo disk, with its own ESP. **Don't touch** |

Device names can change between boots, so check them against the model names
with `lsblk -o NAME,SIZE,MODEL,LABEL,FSTYPE` before every destructive step. The
NVMe's stable name is
`/dev/disk/by-id/nvme-Sabrent_Rocket_4.0_1TB_7FE0079B137100679145`.

### Why one partition

`/`, `/nix` and `/home` share one ext4 filesystem. Both big consumers grow
unpredictably: the store with `keep-outputs` (a few hundred GB over time) and
Steam in `/home` (470 GB before this reinstall). A fixed split would eventually
fill one side while the other has room. A separate `/home` would only save the
backup and restore at the next reinstall, which is about 10 GB without Steam.
Swap stays zram only, as before.

## 1. Before: on the running system

1. **Build the final system** at the commit you'll install, with no failures:

   ```
   cd ~/Projects/nixos     # on beast-from-source
   findmnt /mnt/store || sudo mount -L store /mnt/store
   sudo nix build --store /mnt/store/root --option substitute false \
     --option build-dir /mnt/store/builds --option max-silent-time 3600 \
     --keep-going --max-jobs 8 --cores 8 \
     .#nixosConfigurations.beast.config.system.build.toplevel
   ```

   Don't run `nix flake update` between this and the install. A new nixpkgs
   (any glibc or stdenv change) means another near-full rebuild.

2. **Write the list of paths to copy.** That's the toplevel's derivation, its
   whole build-time closure, and every output in it that was built:

   ```
   drv=$(nix eval --raw .#nixosConfigurations.beast.config.system.build.toplevel.drvPath)
   sudo nix-store --store /mnt/store/root -qR --include-outputs "$drv" \
     | sudo tee /mnt/store/seed-paths.txt >/dev/null
   wc -l /mnt/store/seed-paths.txt
   grep stage0-posix-1.9.1-source /mnt/store/seed-paths.txt
   ```

   The `grep` must print the source path (not just its `.drv`). Then check
   that every listed path is valid in the SSD store, so a gap shows up now,
   not halfway through the copy after the NVMe is wiped:

   ```
   sudo nix path-info --store /mnt/store/root --stdin < /mnt/store/seed-paths.txt >/dev/null && echo all valid
   sudo nix path-info --store /mnt/store/root -S --stdin < /mnt/store/seed-paths.txt \
     | awk '{s+=$2} END {printf "%.0f GB to copy\n", s/1e9}'
   ```

3. **Optional: save the machine key,** to skip the YubiKey pass (step 3.4):

   ```
   sudo mkdir -p /mnt/store/system-backup
   sudo cp -a /var/lib/sops-nix/key.txt /mnt/store/system-backup/
   ```

   Without it, the first switch gets the same key from sops with the YubiKey.
   The key is secret: it's fine on this local disk, but never put it in git.
   SSH host keys aren't saved: beast gets fresh ones, so other machines will
   warn once that its key changed (remove the old line from their
   `known_hosts`).

4. **Final home backup,** with Chrome closed:

   ```
   cd ~ && sudo rsync -aHAX -r --numeric-ids -R --delete \
     --files-from=/mnt/store/home-backup.list ~/ /mnt/store/home-backup/
   ```

   This copies everything in the list (Downloads, Pictures, Documents,
   `~/.claude`, `~/.gnupg`, known_hosts, podman volumes, browser profiles, app
   configs). Steam is left out on purpose; reinstall games afterwards.

5. **Unplug** any USB sticks other than the installer. Have the YubiKey handy.

## 2. Partition and seed the store (from the installer)

Boot the NixOS minimal installer **in UEFI mode** (check with
`ls /sys/firmware/efi`), then `sudo -i`.

1. **Check the disks,** then format the NVMe. This destroys the old system
   and `/home`:

   ```
   lsblk -o NAME,SIZE,MODEL,LABEL,FSTYPE
   nvme=/dev/disk/by-id/nvme-Sabrent_Rocket_4.0_1TB_7FE0079B137100679145
   mkfs.vfat -F32 -n EFI "$nvme-part1"
   mkfs.ext4 -L nixos "$nvme-part2"
   ```

   The partition table stays as it is (1 GB ESP, rest for root). No need to
   repartition.

2. **Mount the target and the SSD.** Mount the SSD outside `/mnt`, so
   `nixos-generate-config` doesn't put it in the new system's fstab:

   ```
   mount /dev/disk/by-label/nixos /mnt
   mkdir -p /mnt/efi && mount /dev/disk/by-label/EFI /mnt/efi
   mkdir -p /ssd && mount -o ro /dev/disk/by-label/store /ssd
   ```

3. **Copy the store.** About 200 GB, SSD to NVMe:

   ```
   nix --extra-experimental-features nix-command copy --no-check-sigs \
     --from 'local?root=/ssd/root' --to 'local?root=/mnt' \
     --stdin < /ssd/seed-paths.txt
   ```

   `--no-check-sigs` because local builds aren't signed. `--stdin` because
   the list is too long for a command line.

4. **Check it arrived:**

   ```
   ls -d /mnt/nix/store/*-stage0-posix-1.9.1-source
   ls -d /mnt/nix/store/*-tinycc-* /mnt/nix/store/*-gcc-10.* | head
   ```

## 3. Install (from the installer)

1. **Generate the hardware config:**

   ```
   nixos-generate-config --root /mnt
   ```

   It should list `/` as ext4 and `/efi` as vfat, by UUID, and nothing else.

2. **Clone the repo into the installer's ramdisk** (not under `/mnt`), and
   copy the new hardware config in:

   ```
   nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#git
   git clone -b beast-from-source https://github.com/glyphrider/nixos ~/nixos
   cd ~/nixos
   cp /mnt/etc/nixos/hardware-configuration.nix hosts/beast/
   git add hosts/beast/hardware-configuration.nix
   git diff --cached --stat
   ```

   The `git add` matters: a flake only sees files git tracks, so without it
   the install would silently use the old btrfs config. (Fetching git into
   the installer from cache.nixos.org is fine; it only lives in the ramdisk.)

3. **Install,** with substitutes off so the handful of new derivations are
   built locally, not fetched:

   ```
   nixos-install --flake .#beast --option substitute false
   ```

   It should build only a few derivations. If it starts building hundreds,
   something didn't copy or the flake differs from the one built in step 1.1:
   stop and check. Expect a sops error near the end: the machine key isn't
   there yet. Set the root password when asked.

4. **Optional, skips the YubiKey pass:** restore the machine key, if you
   saved it in step 1.3.

   ```
   install -d -m 700 /mnt/var/lib/sops-nix
   install -m 600 /ssd/system-backup/key.txt /mnt/var/lib/sops-nix/key.txt
   ```

5. `umount -R /mnt /ssd` and reboot into the new system.

## 4. First boot

1. Log in as brian (password login works without the sops secrets), and
   re-clone the repo:

   ```
   mkdir -p ~/Projects && cd ~/Projects
   git clone -b beast-from-source https://github.com/glyphrider/nixos
   cd nixos
   ```

   Copy the new `hosts/beast/hardware-configuration.nix` over from
   `/etc/nixos/`, then commit and push it.

2. **Switch,** with the YubiKey plugged in, and touch it when it blinks:

   ```
   nixos-rebuild --sudo --flake .#beast switch
   nixos-rebuild --sudo --flake .#beast switch    # second run, for pcscd
   ```

   Skip the YubiKey if you restored `key.txt` in step 3.4. Neither run should
   build more than a handful of derivations.

3. **Restore `/home`:**

   ```
   sudo mount -L store /mnt/store
   sudo rsync -aHAX --numeric-ids /mnt/store/home-backup/ ~/
   ```

   Then reload the SSH keys into `gpg-agent` (see CLAUDE.md: `GPG_TTY`,
   `gpg-connect-agent updatestartuptty /bye`, `ssh-add` each key except
   `id_ed25519_sk`).

4. **Check the bootstrap is protected,** without deleting anything:

   ```
   nix-store --gc --print-dead 2>/dev/null | grep -c stage0-posix   # expect 0
   nixos-rebuild --flake .#beast dry-build                          # expect nothing to build
   nix config show | grep -E '^(substitute|keep-outputs|max-silent-time) '
   ```

   If `stage0-posix` shows up as dead, `keep-outputs` isn't in effect: don't
   run garbage collection until it is.

5. Reinstall Steam games as needed.

## Day to day afterwards

Builds now go through the Nix daemon with beast's `nix.settings`
(`substitute = false`, 8 jobs × 8 cores, `keep-outputs`, `max-silent-time`).
No more `sudo nix build --store`: use `nixos-rebuild --sudo --flake .#beast`
as usual. `--sudo` is only for activation; the build runs as brian.
