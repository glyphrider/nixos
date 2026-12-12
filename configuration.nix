# Edit this configuration file to define what should be installed on your system. Help is available in the 
# configuration.nix(5) man page, on https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{ config, lib, pkgs, inputs, ... }:

let
  # NFS shares exported by the NAS, automounted on first access and
  # unmounted after being idle so boot/login never blocks on the NAS
  # being reachable. The NAS only exports NFSv3 (confirmed via
  # `rpcinfo -p`; NFSv4 mounts fail with "Protocol not supported").
  nasMount = remotePath: {
    device = "192.168.1.4:${remotePath}";
    fsType = "nfs";
    options = [
      "x-systemd.automount"
      "noauto"
      "x-systemd.idle-timeout=600"
      "x-systemd.mount-timeout=10s"
      "soft"
      "timeo=100"
      "retry=2"
      "nfsvers=3"
      "proto=tcp"
      "_netdev"
    ];
  };

in
{
  imports = [ inputs.silent-sddm.nixosModules.default ];

  nixpkgs.config.allowUnfree = true;

  # ftpmirror.gnu.org redirects to a "nearby" mirror, and in Dec 2026 that
  # was mirror.keystealth.org, whose TLS cert doesn't match its hostname.
  # The stdenv bootstrap fetches with <nix/fetchurl.nix>, which takes only
  # the first mirror of mirror://gnu, so it never falls back and the build
  # fails. This only matters when sources aren't substituted from
  # cache.nixos.org. Pin the canonical GNU server instead. Every fetch is
  # still checked against its pinned hash, so the server doesn't change the
  # output, and rewriting a fixed-output fetch leaves its store path (and
  # everything downstream) unchanged.
  nixpkgs.config.rewriteURL =
    url:
    builtins.replaceStrings
      [ "mirror://gnu/" "https://ftpmirror.gnu.org/" ]
      [ "https://ftp.gnu.org/gnu/" "https://ftp.gnu.org/gnu/" ]
      url;

  boot.loader.systemd-boot.enable = false;
  boot.loader.grub = {
    enable = true;
    device = "nodev";
    efiSupport = true;
    gfxmodeEfi = "1920x1080";
    # Boot-menu entry for checking RAM, added while chasing beast's
    # instability (see claude-beast-freezes.md). Harmless to keep.
    # Not using `memtest86.enable`: it installs memtest.bin to the ESP
    # (/efi) but points its menu entry at GRUB's boot dir on btrfs
    # (/@/boot), so GRUB can't find the file. Search for it instead.
    extraFiles."memtest.bin" = pkgs.memtest86plus.efi;
    extraEntries = ''
      menuentry "Memtest86+" {
        search --set=root --file /memtest.bin
        linux /memtest.bin
      }
    '';
  };
  boot.loader.efi = {
    canTouchEfiVariables = true;
    efiSysMountPoint = "/efi";
  };

  boot.initrd.kernelModules = [ "amdgpu" ];
  boot.plymouth = {
    enable = true;
  };
  boot.kernelPackages = pkgs.linuxPackages_latest; # linux-7.x
  boot.kernelParams = [ "quiet" "splash" ];

  # networking.hostName is set per-host in flake.nix's mkHost.

  networking.networkmanager.enable = true;

  # mDNS so ".local" names resolve. nssmdns4 is what hooks it into nsswitch;
  # without it avahi runs but glibc lookups still go straight to DNS. Resolve
  # only -- publish is left off so the hosts don't advertise themselves on
  # whatever network nixie happens to be on.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  time.timeZone = "US/Eastern";

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  services.xserver.videoDrivers = [ "amdgpu" ];

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };
  services.blueman.enable = true;

  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 25;
  };
  # zram is the only swap on every host, and swapping to it is far cheaper
  # than evicting page cache and re-reading from disk. So bias the kernel
  # toward swapping (values above 100 are valid since 5.8 for this case), and
  # disable swap read-ahead, which only adds latency when there's no seek cost.
  boot.kernel.sysctl = {
    "vm.swappiness" = 180;
    "vm.page-cluster" = 0;
  };

  services.ollama = {
    enable = true;
    package = pkgs.ollama-vulkan;
  };

  programs.steam.enable = true;

  programs.hyprland = {
    enable = true;
    package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
    portalPackage = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
    xwayland.enable = true;
    withUWSM = true;
  };

  # Was regreet-under-cage, but cage (a single-app kiosk compositor) has no
  # real monitor-mirroring mode - only "last" (one output) or "extend"
  # (stitches every output into one virtual desktop), which made the
  # greeter stretch across both of stealth's monitors instead of showing on
  # just one. silentSDDM's bundled "nord" config gives us a similar look
  # without pulling in KDE Plasma Frameworks the way most other Nord-styled
  # SDDM themes do - it's plain Qt6/QML, so its dependency footprint is
  # comparable to plain SDDM itself.
  #
  # Caveat: SDDM's Wayland greeter backend only draws on the primary output
  # on multi-monitor setups (a known, still-open upstream limitation - e.g.
  # sddm/sddm#1696), so on stealth the greeter only appears on one monitor.
  # The well-tested fix is to fall back to SDDM's X11 backend for the
  # greeter, but that means running Xorg just to show a login prompt on a
  # system that's otherwise Wayland-only - not worth it for single- vs
  # both-monitors greeter cosmetics. Living with primary-monitor-only for
  # now; revisit if/when SDDM's Wayland greeter gets proper multi-output
  # support.
  programs.silentSDDM = {
    enable = true;
    theme = "nord";
    profileIcons.brian = ./pictures/brian.jpg;
    # 12-hour clock instead of nord's default "hh:mm"; "AP" renders as
    # "AM"/"PM" under the theme's en_US date locale.
    settings."LockScreen.Clock".format = "h:mm AP";
  };
  services.displayManager.defaultSession = "hyprland-uwsm";

  # services.qemuGuest.enable = true;
  # services.spice-vdagentd.enable = true;

  services.pipewire = {
    enable = true;
    pulse.enable = true;
  };

  services.kmscon = {
    enable = true;
    config = {
      hwaccel = true;
      font-engine = "pango";
      font-size = 14;
      font-name = "JetBrainsMono Nerd Font Mono";
    };
  };

  fonts.packages = with pkgs; [
    nerd-fonts.fira-code
    nerd-fonts.jetbrains-mono
    nerd-fonts.iosevka
    nerd-fonts.caskaydia-cove
    nerd-fonts.noto
  ];

  security.sudo.wheelNeedsPassword = false;

  users.users.brian = {
    isNormalUser = true;
    extraGroups = [ "wheel" "video" "input" "audio" "dialout" "networkmanager" "cdrom" ];
    shell = pkgs.zsh;
    linger = true;
    # Applied only if the account has no password yet, so `passwd` changes
    # made after first boot survive future rebuilds instead of being reset.
    initialHashedPassword = "$6$X47Tox8O5qyaLLqF$oSedhd3d4BXr4XnnMdYYtaLrNNC0KlK4Jk5YWWv6cvis5.GDaJ1tZa8hJPQdyAQwuBl9EFGoAzt1Kkoxx/1lS.";
    # The RSA keys are deliberately absent: they're still installed (see
    # sops.nix) to reach old systems that may trust them, but
    # nothing should be able to log in to these hosts with them.
    openssh.authorizedKeys.keyFiles = [
      ./ssh/id_ed25519.pub
      ./ssh/id_ed25519_sk.pub
    ];
  };

  environment.systemPackages = with pkgs; [
    vim
    wget
    pango
  ];

  programs.zsh.enable = true;

  # Nautilus (home.nix) needs gvfs for trash/removable-drive/network-location
  # support and dconf to persist its GTK settings.
  services.gvfs.enable = true;
  programs.dconf.enable = true;

  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
  };

  services.openssh.enable = true;

  # age-plugin-yubikey reaches the YubiKey's PIV applet through PC/SC, unlike
  # the sk SSH key, whose FIDO2 access works without it.
  services.pcscd.enable = true;

  # Enables virtualisation.containers, which generates /etc/containers/
  # {policy.json,registries.conf,storage.conf}, and sets up the setuid
  # newuidmap/newgidmap wrappers rootless podman needs. The podman binary
  # itself still comes from each project's dev shell.
  virtualisation.podman.enable = true;

  fileSystems."/media/movies" = nasMount "/mnt/tank/media/movies";
  fileSystems."/media/shows" = nasMount "/mnt/tank/media/shows";
  fileSystems."/media/music" = nasMount "/mnt/tank/media/music";
  fileSystems."/archive" = nasMount "/mnt/tank/archive";

  system.stateVersion = "25.11"; # Did you read the comment?

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
}

