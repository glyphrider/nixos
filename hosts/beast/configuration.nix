# Host-specific system config for `beast`, layered on top of the shared
# ../../configuration.nix. Anything here is true for this physical desktop
# only — not for other hosts built from this flake.

{ ... }:

{
  # Bluetooth itself is enabled in the shared configuration.nix. Unlike
  # stealth, beast's Edifier speakers are wired via TOSLink (optical S/PDIF)
  # rather than Bluetooth, so there's no pairing/autoconnect step needed —
  # pipewire picks up the optical output like any other ALSA sink. See
  # hosts/stealth/home.nix's edifier-bluetooth-autoconnect for the Bluetooth
  # version this replaces.

  # beast's BD-RE drive (../../../ripping flake, MakeMKV) needs SCSI
  # passthrough, not just the /dev/sr0 block device: MakeMKV talks to optical
  # drives over /dev/sg*, which only exists once the `sg` module is loaded.
  boot.kernelModules = [ "sg" ];

  # /dev/sg* covers every SCSI device on the bus, not just optical drives —
  # on beast that's also the two SATA SSDs (sg0/sg1) and any USB mass storage
  # plugged in, and sg allows raw SCSI command passthrough (e.g. a format
  # unit command), so opening it to the `cdrom` group at large would be a
  # real risk to those disks. Scope the rule to SCSI type 5 (CD-ROM) so only
  # the optical drive's sg node (sg2, but the number can shift as devices are
  # plugged in) gets group access.
  services.udev.extraRules = ''
    SUBSYSTEM=="scsi_generic", ATTRS{type}=="5", GROUP="cdrom", MODE="0660"
  '';

  # Nix's defaults (max-jobs = auto, cores = 0) let 32 builds each run
  # make -j32 on beast's 32 threads: up to ~1,024 compile jobs at once.
  # In a full from-source build that pushed load past 100 and made
  # timing-sensitive tests fail (openapv's decode_unconst, pytest-timeout).
  # 8 x 8 = 64 oversubscribes 2x on purpose, since many build phases
  # (configure, linking, serial tests) don't use all their cores.
  # Tied to this CPU's thread count, so it lives here rather than in the
  # shared config.
  #
  # substitute = false: beast builds everything from source, starting from
  # nixpkgs' hex0 seed, instead of downloading Hydra's binaries. Sources
  # then come from upstream too, so a flaky or overloaded upstream server
  # can fail a build. For a one-off, pass --option substitute true, or copy
  # just the sources (fixed-output paths, which are hash-checked) from
  # cache.nixos.org with nix copy.
  #
  # keep-outputs = true: GC keeps the build-time dependencies of everything
  # live (sources, compilers, the bootstrap chain), not just runtime closures.
  # Without it, GC deletes stage0-posix-source, which Nix can't fetch or
  # build (its builder fails on purpose; see nixpkgs'
  # minimal-bootstrap/stage0-posix/bootstrap-sources.nix), so with substitute
  # = false the next stdenv change couldn't be bootstrapped. It also means a
  # stdenv change rebuilds from the last still-valid stage instead of from
  # hex0, and sources aren't downloaded again. Costs tens of GB of disk.
  #
  # max-silent-time = 3600: fail any build that prints nothing for an hour.
  # nixpkgs runs haddock with -j$NIX_BUILD_CORES, and GHC's runtime
  # occasionally deadlocks with many capabilities
  # (https://gitlab.haskell.org/ghc/ghc/-/issues/21539). In the from-source
  # build, transformers-compat, th-abstraction and filepattern each hung in
  # haddockPhase for 11+ hours with no CPU use; a retry passed every time.
  # This turns a hang into a failure that --keep-going moves past and a re-run
  # retries. Changing haddock's -j instead would change every Haskell
  # derivation's hash, losing the match with Hydra's outputs.
  nix.settings = {
    max-jobs = 8;
    cores = 8;
    substitute = false;
    keep-outputs = true;
    max-silent-time = 3600;
  };
}
