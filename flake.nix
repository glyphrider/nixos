{
  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Follows our nixpkgs so Hyprland and the system mesa link against the
    # same glibc (a frozen Hyprland nixpkgs made it abort loading a newer
    # mesa from /run/opengl-driver).
    hyprland = {
      url = "github:hyprwm/Hyprland";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The other hypr* tools come from their own flakes too, so they track
    # upstream like Hyprland does instead of lagging in nixpkgs (nixpkgs'
    # hyprlock 0.9.7 doesn't compile against Hyprland's newer hyprgraphics;
    # upstream fixed it in 0.9.8). Their library inputs follow Hyprland's,
    # so the lock holds one copy of each library, the same one the overlays
    # build against.
    hyprpaper = {
      url = "github:hyprwm/hyprpaper";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.systems.follows = "hyprland/systems";
      inputs.aquamarine.follows = "hyprland/aquamarine";
      inputs.hyprgraphics.follows = "hyprland/hyprgraphics";
      inputs.hyprlang.follows = "hyprland/hyprlang";
      inputs.hyprtoolkit.follows = "hyprland/hyprtoolkit";
      inputs.hyprutils.follows = "hyprland/hyprutils";
      inputs.hyprwayland-scanner.follows = "hyprland/hyprwayland-scanner";
      inputs.hyprwire.follows = "hyprland/hyprwire";
    };
    hyprlock = {
      url = "github:hyprwm/hyprlock";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.systems.follows = "hyprland/systems";
      inputs.hyprgraphics.follows = "hyprland/hyprgraphics";
      inputs.hyprlang.follows = "hyprland/hyprlang";
      inputs.hyprutils.follows = "hyprland/hyprutils";
      inputs.hyprwayland-scanner.follows = "hyprland/hyprwayland-scanner";
    };
    hypridle = {
      url = "github:hyprwm/hypridle";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.systems.follows = "hyprland/systems";
      inputs.hyprland-protocols.follows = "hyprland/hyprland-protocols";
      inputs.hyprlang.follows = "hyprland/hyprlang";
      inputs.hyprutils.follows = "hyprland/hyprutils";
      inputs.hyprwayland-scanner.follows = "hyprland/hyprwayland-scanner";
    };
    hyprpolkitagent = {
      url = "github:hyprwm/hyprpolkitagent";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.systems.follows = "hyprland/systems";
      inputs.aquamarine.follows = "hyprland/aquamarine";
      inputs.hyprgraphics.follows = "hyprland/hyprgraphics";
      inputs.hyprlang.follows = "hyprland/hyprlang";
      inputs.hyprtoolkit.follows = "hyprland/hyprtoolkit";
      inputs.hyprutils.follows = "hyprland/hyprutils";
    };
    nvim-config = {
      url = "github:glyphrider/kickstart.nvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nur.url = "github:nix-community/NUR";
    # Not a flake itself — just the source tree; podsight.nix builds it into
    # a package since it isn't in nixpkgs.
    podsight = {
      url = "github:arsin305/podsight";
      flake = false;
    };
    silent-sddm = {
      url = "github:uiriansan/SilentSDDM";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      nvim-config,
      hyprland,
      hyprpaper,
      nur,
      silent-sddm,
      ...
    }@inputs:
    let
      # Both hosts share configuration.nix/home.nix almost entirely (same AMD
      # GPU, same Hyprland desktop); `monitors` is the one piece that varies
      # enough per physical machine to warrant a parameter rather than a
      # hosts/<name>/home.nix override. Everything else host-specific lives
      # under ./hosts/<name>/.
      mkHost =
        {
          hostname,
          monitors,
        }:
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs; };
          modules = [
            ./configuration.nix
            ./hosts/${hostname}/hardware-configuration.nix
            ./hosts/${hostname}/configuration.nix
            { networking.hostName = hostname; }
            # Hyprland and the hypr* tools come in through their overlays, not
            # their `packages` outputs. Those are built from the flake's own
            # nixpkgs instance with default config, so they miss our
            # nixpkgs.config (rewriteURL in particular) and pull in a second,
            # unconfigured stdenv bootstrap.
            {
              nixpkgs.overlays = [
                nur.overlays.default
                # hyprland-packages, not default: default expects Hyprland's
                # own libraries (hyprtoolkit-lua, …) to already be in nixpkgs.
                hyprland.overlays.hyprland-packages
                hyprland.overlays.hyprland-extras
                # Each of these adds only its own package (their -with-deps
                # variants would replace Hyprland's libraries).
                inputs.hyprpaper.overlays.default
                inputs.hyprlock.overlays.default
                inputs.hypridle.overlays.default
                inputs.hyprpolkitagent.overlays.default
              ];
            }
            inputs.sops-nix.nixosModules.sops
            ./sops.nix
            home-manager.nixosModules.default
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                users.brian = {
                  imports = [
                    ./home.nix
                    ./hosts/${hostname}/home.nix
                  ];
                };
                backupFileExtension = "backup";
                extraSpecialArgs = { inherit inputs monitors; };
              };
            }
          ];
        };
    in
    {
      nixosConfigurations = {
        stealth = mkHost {
          hostname = "stealth";
          monitors = [
            "DP-1"
            "HDMI-A-1"
          ];
        };
        nixie = mkHost {
          hostname = "nixie";
          monitors = [ "eDP-1" ];
        };
        # Two DP monitors are planned, but the real connector names (likely
        # DP-1 + DP-2) aren't known until the machine is live. "*" is
        # hyprpaper's documented wildcard (see WallpaperMatcher::isWildcard)
        # and paints the wallpaper on every connected monitor regardless of
        # name, so this doesn't need to be revisited once the real names are
        # known -- only switch to explicit names if per-monitor wallpapers
        # are ever wanted.
        beast = mkHost {
          hostname = "beast";
          monitors = [ "*" ];
        };
      };
    };
}
