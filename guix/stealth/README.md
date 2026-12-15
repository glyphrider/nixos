# Guix System on stealth

An experiment: wipe stealth and run a minimal, console-only Guix System
built entirely from source (no substitutes, full-source bootstrap from the
hex0 seeds), linux-libre, no nonguix. Stealth's NixOS config stays in the
flake so NixOS can be reinstalled later.

**Status (2026-12-15): paused at `guix pull`.** Nothing has been built yet.
The blocker is fetching Guix's git history (see "Fetching the Guix repo"
below).

## Hardware notes (stealth: 8 cores / 16 threads, 32 GB RAM)

- Wired: 2× Intel I226-V (`igc`): works under linux-libre, no firmware.
- Wi-Fi/Bluetooth: MediaTek MT7922 (`mt7921e`): needs non-free firmware,
  so it won't work.
- Disk: TenaFe TC2200 NVMe (`/dev/nvme0n1`; check with `lsblk`).
- GPU: no amdgpu firmware, so one monitor on the UEFI framebuffer.

## Installer

Guix 1.5.0 (January 2026): `guix-system-install-1.5.0.x86_64-linux.iso`
from <https://ftp.gnu.org/gnu/guix/>, signed by release key
`A28B F40C 3E55 1372 662D 14F7 41AA E7DC CA3D 8351` (listed in
`guix-install.sh`). Avoid `ftpmirror.gnu.org`: it redirected to a mirror
with a bad TLS certificate. The 28.9 GB USB stick was written with it.

## Install steps

1. Secure Boot off; boot the stick's **UEFI** entry; choose "Install using
   the shell based process".
2. At the console: `ls /sys/firmware/efi` (proves UEFI), bring up the igc
   interface (`ip link set <iface> up`, `dhclient -v <iface>` or `dhcpcd`),
   check `date`, `passwd`, `herd start ssh-daemon`, then `ssh root@<ip>`
   from beast.
3. Partition (destroys the disk):
   ```
   parted /dev/nvme0n1 -- mklabel gpt \
     mkpart ESP fat32 1MiB 1GiB set 1 esp on \
     mkpart guix-root ext4 1GiB 100%
   mkfs.fat -F32 -n ESP /dev/nvme0n1p1
   mkfs.ext4 -L guix-root /dev/nvme0n1p2
   mount LABEL=guix-root /mnt
   mkdir -p /mnt/boot/efi /mnt/etc /mnt/root
   mount LABEL=ESP /mnt/boot/efi
   herd start cow-store /mnt
   ```
   The labels must match `config.scm`. Check `findmnt -T /tmp`: if builds
   would land in RAM rather than on the NVMe, use `--max-jobs=2`.
4. Get `config.scm` onto `/mnt/etc/config.scm` (`scp` from beast, or `wget`
   it from this branch on GitHub).
5. Pull, from source (see below for where from):
   ```
   nohup guix pull --no-substitutes --max-jobs=4 --cores=4 \
     --url=<repo> > /mnt/root/pull.log 2>&1 &
   export PATH=/root/.config/guix/current/bin:$PATH; hash guix
   guix describe -f channels > /mnt/etc/channels.scm
   ```
6. Check the config:
   - `nss-certs` should be in `%base-packages` (put it back in `packages`
     if this prints `#f`):
     `echo '(use-modules (gnu system) (guix packages)) (display (member "nss-certs" (map package-name %base-packages)))' | guix repl -q`
   - `guix system build -n --no-substitutes /mnt/etc/config.scm`
     (if `dhcpcd-service-type` is unknown, use `dhcp-client-service-type`).
7. Build and install:
   ```
   nohup guix system init --no-substitutes --max-jobs=4 --cores=4 --keep-going \
     /mnt/etc/config.scm /mnt > /mnt/root/init.log 2>&1 &
   ```
   Failed derivation logs: `guix build --log-file /gnu/store/…drv`. Fix
   failing tests (e.g. lower parallelism); don't disable them.
8. Reboot. At stealth's console log in as root (empty password), `passwd`
   and `passwd brian`; accounts don't exist until first boot, so this can't
   be done from the installer. Then `ssh brian@stealth`.

Treat steps 5–7 as one installer session: the daemon's database
(`/var/guix`) is probably in RAM, so an installer reboot likely loses the
record of what was built.

## Fetching the Guix repo

`guix pull` failed with `Git error: SSL error: syscall failure: Resource
temporarily unavailable`. On 2026-12-15:

- **Codeberg** (`https://codeberg.org/guix/guix.git`, where Guix moved in
  2025; `git.guix.gnu.org` redirects there): the website was up but git sent
  nothing at all, not even `git ls-remote` within 60 s.
- **Savannah** (`https://git.savannah.gnu.org/git/guix.git`, redirects to
  `https://https.git.savannah.gnu.org/git/guix.git`): still current (master
  had that day's commits) and answers small requests, but a full-history
  clone returns HTTP 500 after exactly 2 minutes.
- **Workaround:** `fetch-guix-history.sh <dir> [step]` builds a bare repo of
  `master` + `keyring` from Savannah, 2000 commits per fetch (each fetch
  finished well inside the limit). It retries and can be rerun to resume.
  Then `scp -r` the repo to `/mnt/root/guix.git` and pull with
  `--url=file:///mnt/root/guix.git`. Commits are still checked against the
  channel introduction, using the `keyring` branch.

Try Codeberg first next time: it may have just been having a bad day. If the
pull ends up using another URL, point `~/.config/guix/channels.scm` on the
installed system back at Codeberg.
