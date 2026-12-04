{ inputs, config, pkgs, lib, monitors, ... }:

let
  # All wallpapers live in one store path so the ones hyprpaper isn't using
  # stay installed (and safe from GC) alongside the one it is.
  wallpapers = pkgs.runCommand "wallpapers" { } ''
    mkdir -p $out
    cp ${./wallpapers/West-Bath-Digital-Dark-4K.png} $out/West-Bath-Digital-Dark-4K.png
    cp ${./wallpapers/West-Bath-Digital-Light-4K.png} $out/West-Bath-Digital-Light-4K.png
    cp ${./wallpapers/nix-wallpaper-nineish-catppuccin-macchiato.png} $out/nix-wallpaper-nineish-catppuccin-macchiato.png
  '';
  wallpaper = "${wallpapers}/West-Bath-Digital-Dark-4K.png";

  # Terminal font and palette, shared by foot, ghostty, and kitty so they
  # stay identical. Colors are pulled from the West-Bath-Digital-Dark
  # wallpaper: the cream stripe is the foreground, the maroon stripe the
  # selection, and the gold pinstripe the cursor. The background is mostly
  # opaque black, leaving only a hint of the navy wallpaper showing through,
  # so the ANSI colors are deliberately saturated (rather than catppuccin's
  # pastels) to read crisply against that near-black navy.
  term = {
    font = "NotoSansM Nerd Font Mono";
    fontSize = 12;
    background = "000000";
    opacity = "0.85";
    foreground = "f4ede3";
    cursor = "c9a063";
    selectionBackground = "691a2c";
    selectionForeground = "f4ede3";
    # ANSI 0-15: black, red, green, yellow, blue, magenta, cyan, white,
    # then the bright variants in the same order.
    palette = [
      "08152f" "e0344f" "5fd38d" "e8b55a" "4c9aff" "d16bc9" "3fd0e0" "d8d2c8"
      "5b6e9a" "ff5c73" "7ef0a8" "ffd27a" "7ab8ff" "ee8ee6" "6fe8f5" "fbf7f0"
    ];
  };
  # Turns term.palette into one attribute per color, named by `name i`.
  termPaletteAttrs =
    name: lib.listToAttrs (lib.imap0 (i: c: lib.nameValuePair (name i) c) term.palette);

  mkGEProton =
    { version, sha256 }:
    pkgs.stdenv.mkDerivation {
      pname = "GE-Proton";
      inherit version;
      src = pkgs.fetchurl {
        url = "https://github.com/GloriousEggroll/proton-ge-custom/releases/download/GE-Proton${version}/GE-Proton${version}-x86_64.tar.gz";
        inherit sha256;
      };
      dontConfigure = true;
      dontBuild = true;
      installPhase = ''
        mkdir -p $out
        tar -xzf $src -C $out --strip-components=1
      '';
    };

  # Each version gets its own compatibilitytools.d entry, so Steam can pick
  # between them per game.
  geProtons = map mkGEProton [
    {
      version = "11-16";
      sha256 = "0vfz3kq65kk5n7cbyklwj2b65fhdrh9ylfz0p9lnw8b1zqrpwhfw";
    }
  ];

  # Not in nixpkgs; built from source since it's not published for `nix run`
  # the way pyfa is. See podsight.nix for why the ctypes X11 loading needs
  # patching on NixOS.
  podsight = pkgs.callPackage ./podsight.nix { src = inputs.podsight; };
in
{
  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "Brian H. Ward";
        email = "glyphrider@gmail.com";
        signingkey = "C080C200A93516B45B690469A1268F7E5E7EBFDF";
      };
      init.defaultBranch = "main";
      commit = {
        gpgsign = true;
      };
    };
  };
  programs.gh = {
    enable = true;
    gitCredentialHelper = {
      enable = true;
      hosts = [
        "https://github.com"
        "https://gist.github.com"
      ];
    };
  };

  # awscli itself is intentionally not installed here (package = null) — it's
  # pulled in per-project via each project's flake.nix devShell instead. This
  # only manages the profile list in ~/.aws/config; ~/.aws/credentials (the
  # long-lived "brian" keys) is decrypted by sops-nix and linked in below, since
  # the `credentials` option here would put them in the world-readable Nix store.
  programs.awscli = {
    enable = true;
    package = null;
    settings = {
      "profile brian".region = "us-east-2";
      "profile fieldnotes" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::475727583260:role/fieldnotes-deploy";
      };
      "profile oracle" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::475727583260:role/oracle-deploy";
      };
      "profile admin" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::475727583260:role/aws-admin";
      };
      "profile terraform" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::475727583260:role/terraform";
      };
      "profile mothdeck" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::475727583260:role/mothdeck-role";
      };
      "profile sobriety" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::475727583260:role/sobriety-deploy";
      };
      "profile wardtalks" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::475727583260:role/wardtalks-deploy";
      };
      "profile pi" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::475727583260:role/pi-deploy";
      };
      # Separate org member account (173535830743) for the astrology app.
      # brian can't assume OrganizationAccountAccessRole directly, so this
      # chains through admin (chained sessions are capped at 1 hour).
      "profile astrology" = {
        source_profile = "admin";
        role_arn = "arn:aws:iam::173535830743:role/OrganizationAccountAccessRole";
        region = "us-east-2";
      };
      # Day-to-day admin in the astrology account; created by
      # astrology/infra/bootstrap, assumed directly by brian (no chaining).
      "profile astrology-admin" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::173535830743:role/astrology-admin";
        region = "us-east-2";
      };
      # Releases only (astrology's `nix run .#deploy`); created by
      # astrology/infra/main.
      "profile astrology-deploy" = {
        source_profile = "brian";
        role_arn = "arn:aws:iam::173535830743:role/astrology-deploy";
        region = "us-east-2";
      };
    };
  };

  home.packages = with pkgs; [
    cmus
    brightnessctl
    fuzzel
    tofi
    podsight
    tree
    # Editing secrets/ssh.yaml; the plugin has to be on PATH for sops to find it.
    sops
    age
    age-plugin-yubikey
    nautilus
    claude-code
    fastfetch
    grim
    slurp
    jq
    inputs.hyprpaper.packages.${pkgs.stdenv.hostPlatform.system}.hyprpaper
    google-chrome
    rpi-imager
    discord
    unzip
    orca-slicer
    pwvucontrol
    (writeShellApplication {
      name = "toggle-touchpad";
      runtimeInputs = [ jq ];
      text = ''
        DEVICE_RAW=$(hyprctl devices -j | jq -r '[.mice[] | select(.name | test("(?i)touchpad|trackpad"))][0].name // empty')

        if [ -z "$DEVICE_RAW" ]; then
          hyprctl notify -1 3000 0 "No touchpad device found"
          exit 1
        fi

        STATE_FILE="/tmp/touchpad-disabled"
        if [ -f "$STATE_FILE" ]; then
          hyprctl keyword "device[$DEVICE_RAW]:enabled" true
          rm "$STATE_FILE"
          hyprctl notify 1 2000 0 "Touchpad enabled"
        else
          hyprctl keyword "device[$DEVICE_RAW]:enabled" false
          touch "$STATE_FILE"
          hyprctl notify 1 2000 0 "Touchpad disabled"
        fi
      '';
    })
  ];

  # TUI file manager; the shell wrapper (`y`) makes the shell cd to wherever
  # you were when you quit yazi.
  programs.yazi = {
    enable = true;
    enableZshIntegration = true;
    shellWrapperName = "y";
  };

  programs.firefox = {
    enable = true;
    configPath = ".mozilla/firefox";
    profiles.brian = {
      isDefault = true;
      settings = {
        "extensions.activeThemeID" = "firefox-compact-dark@mozilla.org";
        "ui.systemUsesDarkTheme" = 1;
      };
      extensions.packages = with pkgs.nur.repos.rycee.firefox-addons; [
        bitwarden
        ublock-origin
      ];
    };
  };

  home.sessionVariables = {
    EDITOR = "vim";
  };

  home.shell = {
    enableZshIntegration = true;
  };

  gtk = {
    enable = true;
    # libadwaita apps (Nautilus, etc.) ignore the theme name below and only
    # follow the org.gnome.desktop.interface color-scheme preference, which
    # this sets.
    colorScheme = "dark";
    theme = {
      name = "Adwaita-dark";
      package = pkgs.gnome-themes-extra;
    };
    gtk4.theme = config.gtk.theme;
  };

  home.pointerCursor = {
    enable = true;
    gtk.enable = true;
    package = pkgs.capitaine-cursors;
    #name = "Capitaine Cursors - White";
    name = "capitaine-cursors-white";
    size = 24;
  };

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autocd = true;
    autosuggestion = {
      enable = true;
      strategy = [
        "history"
        "completion"
      ];
    };
    history = {
      append = true;
      findNoDups = true;
      ignoreAllDups = true;
      save = 10000;
      size = 10000;
      saveNoDups = true;
      share = true;
    };
    shellAliases = {
      "hyprland" = "uwsm start hyprland-uwsm.desktop";
      "htop" = "nix run nixpkgs#htop";
      "fetch" = "nix run nixpkgs#fetch";
      "afetch" = "nix run nixpkgs#afetch";
      "nvtop" = "nix run nixpkgs#nvtopPackages.amd";
      "pyfa" = "nix run nixpkgs#pyfa";
      # Imager 2.x writes to /dev/sdX directly, so it must run as root; its own
      # "Install Authorization" fix assumes /usr/bin/pkexec and an
      # /etc/polkit-1 policy dir, neither of which works on NixOS.
      "rpi-imager" = "sudo --preserve-env=WAYLAND_DISPLAY,XDG_RUNTIME_DIR rpi-imager";
    };
    syntaxHighlighting = {
      enable = true;
    };
    initContent = ''
      prompt off
      export PS1="%F{magenta}%n@%m%f 󱄅 %F{blue}%~%f %(?.%F{green}.%F{red})>>>%f "
      if [ -z "$XDG_RUNTIME_DIR" ]; then
        export XDG_RUNTIME_DIR=/run/user/$(id -u)
      fi
      [[ "$TERM" =~ "tmux" || "$TERM" =~ "screen" ]] || fastfetch
    '';
  };

  programs.vim = {
    enable = true;
    extraConfig = ''
      filetype plugin indent on
      set tabstop=2
      set shiftwidth=2
      set expandtab
      set autoindent
      set number
      set relativenumber
      set backspace=indent,eol,start
      set incsearch
      set hlsearch
      set ignorecase
      set smartcase
      set wildmenu
      set scrolloff=5
      set clipboard=unnamedplus
      syntax on
      nnoremap <Esc> :noh<CR>
    '';
  };

  programs.emacs = {
    enable = true;
    # Native Wayland; plain `emacs` is the X11 build and runs under XWayland.
    package = pkgs.emacs-pgtk;
    # ELPA's org shadows the copy bundled with Emacs (the wrapper puts package
    # dirs ahead of Emacs' own lisp/ on the load-path). It's pinned by the
    # flake, so bump it with `nix flake update`, not M-x package-install.
    # adwaita-dark matches the GTK theme (gtk.theme); Emacs' built-in
    # adwaita is light-only.
    extraPackages = epkgs: [
      epkgs.org
      epkgs.adwaita-dark-theme
      epkgs.vertico
      epkgs.orderless
      epkgs.marginalia
      epkgs.magit
      epkgs.nix-ts-mode
      (epkgs.treesit-grammars.with-grammars (g: [
        g.tree-sitter-nix
        g.tree-sitter-rust
      ]))
    ];
    extraConfig = ''
      (load-theme 'adwaita-dark t)
      ;; Same font as the terminals (`term`). Via default-frame-alist rather than
      ;; set-face-attribute so it also reaches emacsclient frames, which the
      ;; daemon creates after init has run.
      (add-to-list 'default-frame-alist '(font . "NotoSansM Nerd Font Mono-12"))

      ;; Keep foo~ and #foo# out of the working tree.
      (let ((dir (expand-file-name "emacs/" (or (getenv "XDG_CACHE_HOME") "~/.cache"))))
        (make-directory (concat dir "auto-save/") t)
        (setq backup-directory-alist `(("." . ,(concat dir "backup/")))
              auto-save-file-name-transforms `((".*" ,(concat dir "auto-save/") t))
              lock-file-name-transforms `((".*" ,(concat dir "auto-save/") t))))

      (which-key-mode)
      (savehist-mode)
      (recentf-mode)
      (save-place-mode)
      (global-auto-revert-mode)
      (add-hook 'prog-mode-hook #'display-line-numbers-mode)
      (setq display-line-numbers-type 'relative)
      (setq-default indent-tabs-mode nil)

      (vertico-mode)
      (marginalia-mode)
      (setq completion-styles '(orderless basic)
            completion-category-overrides '((file (styles basic partial-completion))))

      (add-to-list 'auto-mode-alist '("\\.nix\\'" . nix-ts-mode))
      ;; rust-ts-mode is built in; it just needs the grammar above.
      (add-to-list 'auto-mode-alist '("\\.rs\\'" . rust-ts-mode))
    '';
  };

  # emacsclient opens frames instantly; uwsm exports WAYLAND_DISPLAY to the
  # systemd user session, which the pgtk daemon needs.
  services.emacs = {
    enable = true;
    client.enable = true;
    startWithUserSession = "graphical";
  };

  programs.tmux = {
    enable = true;
    shortcut = "Space";
    baseIndex = 1;
    mouse = true;
    keyMode = "vi";
    plugins = with pkgs.tmuxPlugins; [
      sensible
      vim-tmux-navigator
      yank

      {
        plugin = catppuccin;
        # The plugin is kept for its layout (rounded tabs, status modules),
        # but its palette is replaced with foot's West-Bath-Digital one. Its
        # flavor files set every @thm_* with `set -ogq` (only if unset), so
        # setting them here, before run-shell, takes precedence.
        extraConfig = ''
          set -g @thm_bg "#08152f"
          set -g @thm_fg "#f4ede3"
          set -g @thm_rosewater "#f4ede3"
          set -g @thm_flamingo "#ff5c73"
          set -g @thm_pink "#ee8ee6"
          set -g @thm_mauve "#d16bc9"
          set -g @thm_red "#e0344f"
          set -g @thm_maroon "#ff5c73"
          set -g @thm_peach "#c9a063"
          set -g @thm_yellow "#e8b55a"
          set -g @thm_green "#5fd38d"
          set -g @thm_teal "#3fd0e0"
          set -g @thm_sky "#6fe8f5"
          set -g @thm_sapphire "#4c9aff"
          set -g @thm_blue "#4c9aff"
          set -g @thm_lavender "#7ab8ff"
          set -g @thm_subtext_1 "#b5afa6"
          set -g @thm_subtext_0 "#c8c2b8"
          set -g @thm_overlay_2 "#8090b5"
          set -g @thm_overlay_1 "#6d7fa8"
          set -g @thm_overlay_0 "#5b6e9a"
          set -g @thm_surface_2 "#2e4580"
          set -g @thm_surface_1 "#21366b"
          set -g @thm_surface_0 "#16295a"
          set -g @thm_mantle "#0a1a3e"
          set -g @thm_crust "#08152f"
          # Current window's number in the gold of foot's cursor, not mauve.
          set -g @catppuccin_window_current_number_color "#{@thm_peach}"
          # Solid bar in the same navy as the status modules' text segments,
          # so the whole bar reads as one strip.
          set -g @catppuccin_status_background "#{@thm_surface_0}"
          set -g @catppuccin_window_status_style 'rounded'
          set -g @catppuccin_window_flags 'icon'
          run-shell "${pkgs.tmuxPlugins.catppuccin}/share/tmux-plugins/catppuccin/catppuccin.tmux"
          set -g status-right-length 200
          set -g status-left-length 100
          set -g status-left ""
          set -g status-right "#{E:@catppuccin_status_application}"
          set -agF status-right "#{E:@catppuccin_status_cpu}"
          set -ag status-right "#{E:@catppuccin_status_session}"
          set -ag status-right "#{E:@catppuccin_status_uptime}"
          # set -agF status-right "#{E:@catppuccin_status_battery}"
        '';
      }
      cpu
      battery
    ];
    extraConfig = ''
      # The border-status is very handy when building large projects (i.e. Gentoo),
      # because tmux will show you where you are along the way
      #set -g pane-border-status top

      # Use Alt-arrow keys without prefix key to switch panes
      bind -n M-Left select-pane -L
      bind -n M-Right select-pane -R
      bind -n M-Up select-pane -U
      bind -n M-Down select-pane -D
      
      # Shift arrow to switch windows
      bind -n S-Left  previous-window
      bind -n S-Right next-window
      
      # Shift Alt vim keys to switch windows
      bind -n M-H previous-window
      bind -n M-L next-window

      bind-key -T copy-mode-vi v send-keys -X begin-selection
      bind-key -T copy-mode-vi C-v send-keys -X rectangle-toggle
      bind-key -T copy-mode-vi y send-keys -X copy-selection-and-cancel
      
      bind '"' split-window -v -c "#{pane_current_path}"
      bind % split-window -h -c "#{pane_current_path}"
    '';
  };

  # Font and colors come from `term` (top of file), shared with foot/ghostty.
  programs.kitty = {
    enable = true;
    font = {
      name = term.font;
      size = term.fontSize;
    };
    settings = {
      background = "#${term.background}";
      background_opacity = term.opacity;
      foreground = "#${term.foreground}";
      cursor = "#${term.cursor}";
      cursor_text_color = "#${term.background}";
      selection_background = "#${term.selectionBackground}";
      selection_foreground = "#${term.selectionForeground}";
    } // lib.mapAttrs (_: c: "#${c}") (termPaletteAttrs (i: "color${toString i}"));
  };

  # Font and colors come from `term` (top of file), shared with ghostty/kitty.
  programs.foot = {
    enable = true;
    settings = {
      main.font = "${term.font}:size=${toString term.fontSize}";
      colors-dark = {
        inherit (term) background foreground;
        alpha = term.opacity;
        cursor = "${term.background} ${term.cursor}";
        selection-background = term.selectionBackground;
        selection-foreground = term.selectionForeground;
      } // termPaletteAttrs (
        i: if i < 8 then "regular${toString i}" else "bright${toString (i - 8)}"
      );
    };
  };

  # Default terminal (SUPER+Return). Font and colors come from `term` (top
  # of file), shared with foot/kitty.
  programs.ghostty = {
    enable = true;
    enableZshIntegration = true;
    settings = {
      font-family = term.font;
      font-size = term.fontSize;
      background = term.background;
      background-opacity = term.opacity;
      foreground = term.foreground;
      cursor-color = term.cursor;
      cursor-text = term.background;
      selection-background = term.selectionBackground;
      selection-foreground = term.selectionForeground;
      palette = lib.imap0 (i: c: "${toString i}=#${c}") term.palette;
    };
  };

  # Makes ghostty the terminal that apps launch (file managers' "open
  # terminal here", Terminal=true desktop entries) via xdg-terminal-exec.
  # fuzzel and $TERMINAL (uwsm/env below) are pointed at it separately.
  xdg.terminal-exec = {
    enable = true;
    settings.default = [ "com.mitchellh.ghostty.desktop" ];
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.eza = {
    enable = true;
    enableZshIntegration = true;
    icons = "auto";
    git = true;
  };

  # `--cmd cd` makes zoxide define `cd` (and `cdi` for the interactive picker)
  # itself rather than `z`/`zi`. A plain `alias cd=z` would lose zoxide's own
  # cd completion.
  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
    options = [
      "--cmd"
      "cd"
    ];
  };

  wayland.windowManager.hyprland = {
    enable = true;
    package = null;
    portalPackage = null;
    configType = "lua";
    systemd.enable = false;
    settings = {
      on = {
        _args = [
          "hyprland.start" (lib.generators.mkLuaInline ''
            function()
              -- uwsm waits ~15s for WAYLAND_DISPLAY and
              -- HYPRLAND_INSTANCE_SIGNATURE to show up in the systemd
              -- activation environment, then kills the session (back to
              -- SDDM). Hyprland 0.57 no longer exports them itself, and
              -- systemd.enable = false above means home-manager doesn't
              -- either, so finalize explicitly.
              hl.exec_cmd("uwsm finalize")
              hl.exec_cmd("hyprpaper")
              hl.exec_cmd("mako")
            end
          '')
        ];
      };
      #general = {
        #gaps_in = 3;
        #gaps_out = 8;
      #};
      bind = [
        {
          _args = [
            "SUPER + Return"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('ghostty')")
          ];
        }
        {
          _args = [
            "SUPER + R"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('fuzzel')")
          ];
        }
        {
          _args = [
            "SUPER + D"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('tofi-drun --drun-launch=true')")
          ];
        }
        {
          _args = [
            "SUPER + SHIFT + X"
            (lib.generators.mkLuaInline "hl.dsp.exit()")
          ];
        }
        {
          _args = [
            "SUPER + V"
            (lib.generators.mkLuaInline "hl.dsp.window.float({ action = 'toggle' })")
          ];
        }
        {
          _args = [
            "SUPER + Q"
            (lib.generators.mkLuaInline "hl.dsp.window.close()")
          ];
        }
        {
          _args = [
            "SUPER + mouse:272"
            (lib.generators.mkLuaInline "hl.dsp.window.drag()")
            { mouse = true; }
          ];
        }
        {
          _args = [
            "SUPER + mouse:273"
            (lib.generators.mkLuaInline "hl.dsp.window.resize()")
            { mouse = true; }
          ];
        }
        {
          _args = [
            "Print"
            (lib.generators.mkLuaInline
              "hl.dsp.exec_cmd('mkdir -p ~/Pictures/screenshots && grim ~/Pictures/screenshots/$(date +%Y%m%d-%H%M%S).png')")
          ];
        }
        {
          _args = [
            "SUPER + SHIFT + S"
            (lib.generators.mkLuaInline
              ''hl.dsp.exec_cmd('mkdir -p ~/Pictures/screenshots && grim -g "$(slurp)" ~/Pictures/screenshots/$(date +%Y%m%d-%H%M%S).png')'')
          ];
        }
        # Goes through loginctl rather than running hyprlock directly so
        # hypridle's lock_cmd ("pidof hyprlock || hyprlock") applies and a
        # second press can't stack another locker on top.
        {
          _args = [
            "SUPER + X"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd('loginctl lock-session')")
          ];
        }
        # locked: still works with hyprlock up. repeating: holding the key
        # keeps stepping. -l 1 caps raise at 100% (wpctl otherwise overdrives).
        {
          _args = [
            "XF86AudioRaiseVolume"
            (lib.generators.mkLuaInline
              "hl.dsp.exec_cmd('wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+')")
            { locked = true; repeating = true; }
          ];
        }
        {
          _args = [
            "XF86AudioLowerVolume"
            (lib.generators.mkLuaInline
              "hl.dsp.exec_cmd('wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-')")
            { locked = true; repeating = true; }
          ];
        }
        {
          _args = [
            "XF86AudioMute"
            (lib.generators.mkLuaInline
              "hl.dsp.exec_cmd('wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle')")
            { locked = true; }
          ];
        }

#        "mod + Return, exec, kitty"
#        "mod + R, exec, fuzzel"
#        "mod + D, exec, tofi-drun --drun-launch=true"
#        "mod + F, exec, firefox"
#        "mod + SHIFT + X, exit"
#        "mod CONTROL, XF86TouchpadToggle, exec, toggle-touchpad"
      ];
    };
    extraConfig = ''
      hl.monitor({
        output = "",
        mode = "preferred",
        position = "auto",
        scale = 1
      })
      hl.config({
        general = {
          gaps_in = 3,
          gaps_out = 8
        }
      })
      hl.config({
        input = {
          touchpad = {
            tap_to_click = false
          }
        }
      })
      hl.config({
        decoration = {
          rounding = 8
        }
      })
      hl.window_rule({
        match = { class = "kitty" },
        opacity = "0.75 0.75"
      })
      hl.window_rule({
        match = { class = "foot" },
        opacity = "0.75 0.75"
      })
      hl.window_rule({
        match = { class = "com.mitchellh.ghostty" },
        opacity = "0.75 0.75"
      })
      hl.window_rule({
        match = { class = "^[Ss]team$" },
        float = true
      })
      hl.window_rule({
        match = { class = "^steam_app_[0-9]+$" },
        float = true
      })
      -- Bitwarden's "unlock vault" prompt opens as a separate Chrome
      -- extension window (class chrome-<extension-id>-Default) rather
      -- than a popup layer, so Hyprland tiles it like a normal window
      -- unless told otherwise.
      hl.window_rule({
        match = { class = "^chrome-nngceckbapebfimnlniiiahkandclblb-Default$" },
        float = true
      })
      -- pwvucontrol is opened from waybar's volume module as a quick
      -- mixer popup, not a window to tile into the workspace.
      hl.window_rule({
        match = { class = "^com.saivert.pwvucontrol$" },
        float = true,
        size = "900 600",
        move = "(monitor_w/2)-450 (monitor_h/2)-300"
      })
      -- Same for nm-connection-editor, opened from waybar's network module.
      hl.window_rule({
        match = { class = "^nm-connection-editor$" },
        float = true,
        size = "900 600",
        move = "(monitor_w/2)-450 (monitor_h/2)-300"
      })
      -- Proton/Steam games often just resize themselves to the monitor
      -- resolution instead of requesting real compositor fullscreen, so
      -- waybar (a top-layer surface) still draws over the top of them.
      -- Forcing real fullscreen makes Hyprland hide top-layer surfaces
      -- like waybar behind the game as expected.
      -- steam_app_8500 covers EVE Launcher, a titleless Steam helper
      -- window, and the actual EVE game client, so match the game's
      -- exact title rather than fighting the other two with excludes.
      hl.window_rule({
        match = { class = "^steam_app_8500$", title = "^EVE$" },
        fullscreen = true
      })
      -- EVE Launcher itself requests a window the size of the whole
      -- monitor on open, so give it a sane floating size instead.
      -- (window_w/window_h in `move` reflect the pre-rule size, not
      -- the `size` set just above, so use literal offsets here.)
      hl.window_rule({
        match = { class = "^steam_app_8500$", title = "^EVE Launcher$" },
        size = "1600 1000",
        move = "(monitor_w/2)-800 (monitor_h/2)-500"
      })
      -- The negative-title rule above only stops *us* from forcing
      -- fullscreen at window open. EVE Launcher separately asks the
      -- compositor to go fullscreen itself a moment after opening
      -- (that's the delayed "blow up" behavior) -- suppress_event
      -- blocks that self-requested fullscreen event specifically.
      hl.window_rule({
        match = { class = "^steam_app_8500$" },
        suppress_event = "fullscreen"
      })
      -- Same waybar-behind-the-game issue as EVE above: World of Warcraft
      -- (added as a non-Steam shortcut) just resizes itself to the monitor
      -- resolution instead of requesting real compositor fullscreen.
      -- Unlike EVE's steam_app_8500 (a real, fixed Steam AppID), a non-Steam
      -- shortcut's numeric id is a hash generated locally when the shortcut
      -- is created, so it isn't guaranteed to match across stealth/nixie/
      -- beast (see pictures/steam_world_of_warcraft/README.md) -- match any
      -- generated shortcut class instead of hardcoding one host's number.
      -- That class also covers the Battle.net launcher window, so match
      -- the game's exact title rather than fighting the launcher with
      -- excludes.
      hl.window_rule({
        match = { class = "^steam_app_[0-9]+$", title = "^World of Warcraft$" },
        fullscreen = true
      })
      -- The Guild Wars 2 launcher (1284210 is GW2's real Steam AppID) is
      -- an irregularly shaped window, but Hyprland draws its border,
      -- rounding, shadow and blur around the full rectangle, leaving a
      -- dark frosted box around the launcher art.
      hl.window_rule({
        match = { class = "^steam_app_1284210$" },
        border_size = 0,
        no_shadow = true,
        rounding = 0,
        no_blur = true
      })
      for i = 1, 10 do
        local key = i % 10
        hl.bind("SUPER + ".. key, hl.dsp.focus({workspace = i}))
        hl.bind("SUPER + SHIFT + ".. key, hl.dsp.window.move({workspace = i}))
      end
    '';
  };

  programs.waybar = {
    enable = true;
    # Started by graphical-session.target (via uwsm) instead of Hyprland's
    # exec, so it can be ordered after wireplumber — see the unit override
    # below.
    systemd.enable = true;
    style = ''
      * {
        font-family: "Noto Sans Nerd Font";
        font-size: 14px;
      }
      /* 0.6 matches the terminals' effective shade: their 0.85 background
         alpha times Hyprland's 0.75 window opacity rule. */
      window#waybar {
        background: rgba(0, 0, 0, 0.6);
        color: #ffffff;
      }
      #workspaces button {
        color: #888888;
        padding: 0 6px;
      }
      #workspaces button.active {
        color: #ffffff;
        border-bottom: 2px solid #ffffff;
      }
      #network, #battery, #wireplumber {
        padding: 0 10px;
        color: #ffffff;
      }
      #wireplumber.muted {
        color: #6c7086;
      }
      #network.wifi {
        color: #a6e3a1;
      }
      #network.ethernet {
        color: #f9e2af;
      }
      #network.disconnected {
        color: #f38ba8;
      }
      #battery.charging {
        color: #a6e3a1;
      }
      #battery.critical:not(.charging) {
        color: #f38ba8;
      }
    '';
    # Named rather than a one-element list so hosts/<name>/home.nix can add
    # modules to this same bar (a list there would add a second bar).
    settings.mainBar = {
      layer = "top";
      position = "top";
      modules-left = [ "hyprland/workspaces" ];
      modules-center = [ "custom/clock" ];
      # battery sits before wireplumber so a module a host appends (nixie's
      # backlight) lands next to volume; battery hides itself on the desktops.
      modules-right = [ "tray" "network" "battery" "wireplumber" ];
      "hyprland/workspaces" = {
        format = "{id}";
      };
      "custom/clock" = {
        exec = "date '+%A, %B %d  %-I:%M %p'";
        interval = 10;
        format = "{}";
      };
      network = {
        format-wifi = "{essid} 󰤨";
        format-ethernet = "{ifname} 󰈀";
        format-disconnected = "󰤭";
        tooltip-format-wifi = "{signalStrength}% {frequency}MHz";
        # Referenced by store path rather than added to home.packages: the
        # package ships an XDG autostart entry for nm-applet, which uwsm
        # would then start on login, and the tray applet isn't wanted.
        on-click = "${pkgs.networkmanagerapplet}/bin/nm-connection-editor";
      };
      wireplumber = {
        format = "{volume}% {icon}";
        format-muted = "󰝟";
        on-click = "${pkgs.pwvucontrol}/bin/pwvucontrol";
        format-icons = [ "󰕿" "󰖀" "󰕾" ];
      };
      battery = {
        format = "{capacity}% {icon}";
        format-charging = "{capacity}% 󰂄";
        format-icons = [ "󰂎" "󰁺" "󰁽" "󰁿" "󰁹" ];
        states = { critical = 15; };
      };
    };
  };

  # waybar's wireplumber module reads the default sink once at startup and
  # doesn't pick it up if it appears later — started ahead of wireplumber
  # (as happened on beast), it sat at 0% until restarted. wireplumber is
  # Type=simple, so After= alone only orders against its fork, not against it
  # choosing a default sink; ExecStartPre polls for that (bounded, and `-` so
  # a host with no sink still gets a bar).
  systemd.user.services.waybar = {
    Unit = {
      After = [ "wireplumber.service" ];
      Wants = [ "wireplumber.service" ];
    };
    Service.ExecStartPre = "-${pkgs.writeShellScript "waybar-wait-for-sink" ''
      ${pkgs.coreutils}/bin/timeout 15 ${pkgs.bash}/bin/sh -c \
        'until ${pkgs.wireplumber}/bin/wpctl inspect @DEFAULT_AUDIO_SINK@ >/dev/null 2>&1; do sleep 0.5; done'
    ''}";
  };

  programs.hyprlock = {
    enable = true;
    settings = {
      general = {
        disable_loading_bar = true;
        hide_cursor = true;
      };
      background = [{
        monitor = "";
        path = "screenshot";
        blur_passes = 3;
        blur_size = 8;
      }];
      label = [
        {
          monitor = "";
          text = ''cmd[update:1000] date "+%-I:%M %p"'';
          font_size = 96;
          font_family = "NotoSansM Nerd Font Mono";
          position = "0, 100";
          halign = "center";
          valign = "center";
        }
        {
          monitor = "";
          text = ''cmd[update:60000] date "+%A, %B %d"'';
          font_size = 24;
          font_family = "NotoSansM Nerd Font Mono";
          position = "0, 10";
          halign = "center";
          valign = "center";
        }
      ];
      input-field = [{
        monitor = "";
        size = "300, 50";
        position = "0, -80";
        halign = "center";
        valign = "center";
        dots_center = true;
        fade_on_empty = false;
        placeholder_text = "";
        shadow_passes = 2;
      }];
    };
  };

  services.mako = {
    enable = true;
    settings = {
      background-color = "#000000bb";
      text-color = "#ffffffff";
      border-color = "#ffffffaa";
      border-radius = 8;
      border-size = 2;
      default-timeout = 5000;
    };
  };

  # Hyprland, unlike GNOME/KDE, doesn't ship a polkit authentication agent, so
  # without one any polkit prompt (e.g. udisks2 asking before rpi-imager writes
  # to an SD card) has nowhere to appear and the action just fails.
  services.hyprpolkitagent.enable = true;

  services.hypridle = {
    enable = true;
    settings = {
      general = {
        lock_cmd = "pidof hyprlock || hyprlock";
        before_sleep_cmd = "loginctl lock-session";
        after_sleep_cmd = "hyprctl dispatch dpms on";
      };
      listener = [
        {
          timeout = 300;
          on-timeout = "brightnessctl -s set 10%";
          on-resume = "brightnessctl -r";
        }
        {
          timeout = 600;
          on-timeout = "loginctl lock-session";
        }
        {
          timeout = 660;
          on-timeout = "hyprctl dispatch dpms off";
          on-resume = "hyprctl dispatch dpms on";
        }
      ];
    };
  };

  xdg.configFile."tofi/config".text = ''
    font = Noto Sans Nerd Font
    font-size = 11
    width = 100%
    height = 32
    anchor = top
    margin-top = 0
    padding-left = 8
    padding-right = 8
    padding-top = 4
    padding-bottom = 4
    outline-width = 0
    border-width = 0
    corner-radius = 0
    background-color = #000000bb
    text-color = #ffffffff
    prompt-color = #a6e3a1ff
    selection-color = #ffffffff
    selection-background = #ffffff1a
    result-spacing = 16
    num-results = 8
  '';

  xdg.configFile."fuzzel/fuzzel.ini".text = ''
    [main]
    font=Noto Sans Nerd Font:size=11
    width=40
    lines=8
    border-radius=8
    border-width=3
    terminal=ghostty -e

    [colors]
    background=000000bb
    text=ffffffff
    match=a6e3a1ff
    selection=ffffff1a
    selection-text=ffffffff
    border=ffffffaa
  '';

  # gpg-agent's SSH support (configuration.nix: programs.gnupg.agent.enableSSHSupport)
  # only exports SSH_AUTH_SOCK into interactive shells, not into the graphical
  # session. uwsm sources this file before starting Hyprland and forwards the
  # variable into the systemd/D-Bus activation environment, so every app
  # launched in the session (terminals, launchers, etc.) inherits it.
  # TERMINAL rides along the same way, for scripts and tools that read it.
  xdg.configFile."uwsm/env".text = ''
    export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/gnupg/S.gpg-agent.ssh"
    export TERMINAL=ghostty
  '';

  # `monitors` (the output names hyprpaper should paint) is a per-host
  # value supplied via home-manager's extraSpecialArgs in flake.nix, since
  # it's tied to each machine's physical display outputs.
  xdg.configFile."hypr/hyprpaper.conf".text = ''
    splash = false
  '' + lib.concatMapStrings (monitor: ''

    wallpaper {
      monitor = ${monitor}
      path = ${wallpaper}
    }
  '') monitors;

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "text/html" = "google-chrome.desktop";
      "x-scheme-handler/http" = "google-chrome.desktop";
      "x-scheme-handler/https" = "google-chrome.desktop";
      "x-scheme-handler/about" = "google-chrome.desktop";
      "x-scheme-handler/unknown" = "google-chrome.desktop";
      "inode/directory" = "org.gnome.Nautilus.desktop";
    };
  };

  xdg.configFile."nvim" = {
    source = "${inputs.nvim-config}";
    recursive = true;
  };

  # GUI equivalent of the `pyfa` shell alias above: launches on demand via `nix
  # run` instead of being a permanently installed package.
  xdg.desktopEntries.pyfa = {
    name = "pyfa";
    exec = ''nix run "nixpkgs#pyfa"'';
    icon = "pyfa";
    categories = [ "Game" ];
  };

  # PodSight (the podsight package above) is installed permanently rather
  # than run on demand, so this just points at its wrapped binary.
  xdg.desktopEntries.podsight = {
    name = "PodSight";
    genericName = "EVE Client Previewer";
    comment = "Live thumbnail previews for multiboxing EVE Online";
    exec = "podsight";
    icon = "podsight";
    categories = [
      "Game"
      "Utility"
    ];
  };

  # Private keys are decrypted to /run/secrets by sops-nix (sops.nix).
  # Linking them from here rather than via sops-nix's own `path` option means
  # ~/.ssh is created by home-manager as brian on a fresh install, not by root.
  home.file = lib.mergeAttrsList (
    map
      (name: {
        ".ssh/${name}".source = config.lib.file.mkOutOfStoreSymlink "/run/secrets/ssh/${name}";
        ".ssh/${name}.pub".source = ./ssh + "/${name}.pub";
      })
      [
        "id_ed25519"
        "id_ed25519_sk"
        "id_rsa"
        "id_rsa2048"
      ]
      ) // {
        ".aws/credentials".source = config.lib.file.mkOutOfStoreSymlink "/run/secrets/aws_credentials";
      };

  # home.file with recursive=true symlinks every file individually (rather than
  # one symlink for the whole tree), including files/share/default_pfx - the
  # template wine-prefix Proton copies per-game. GE-Proton's copy_pfx() preserves
  # symlinks verbatim, so the copied prefix ends up with .update-timestamp/*.reg
  # pointing back into the read-only Nix store, and Proton crashes with EROFS
  # trying to write a fresh timestamp through it. Copy the tree instead so it's
  # real, writable files.
  #
  # The copied wine builtin DLLs are then made read-only, though: prefixes
  # symlink their system32/syswow64 DLLs back into the tool's files/lib/wine,
  # and Proton's prefix update writes with open(dst, 'wb'), which follows
  # those symlinks. With two GE-Protons installed, Steam's startup tool check
  # runs both concurrently on the shared compatdata/0 prefix, and 11-5 wrote
  # its DLLs through 11-9's symlinks into 11-9's own tool dir, breaking every
  # game on 11-9. Proton only ever reads from files/lib/wine itself. This runs
  # on every activation (not just on a fresh copy) so existing installs pick
  # it up too; only files are read-only, so the rm -rf above still works.
  home.activation.installGEProton = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    lib.concatMapStrings (geProton: ''
      geProtonDest="$HOME/.local/share/Steam/compatibilitytools.d/GE-Proton${geProton.version}-x86_64"
      if [ ! -e "$geProtonDest/.nix-source" ] || [ "$(cat "$geProtonDest/.nix-source" 2>/dev/null)" != "${geProton}" ]; then
        $DRY_RUN_CMD rm -rf "$geProtonDest"
        $DRY_RUN_CMD mkdir -p "$geProtonDest"
        $DRY_RUN_CMD cp -r --preserve=mode --no-preserve=ownership "${geProton}/." "$geProtonDest/"
        $DRY_RUN_CMD chmod -R u+w "$geProtonDest"
        $DRY_RUN_CMD echo -n "${geProton}" > "$geProtonDest/.nix-source"
      fi
      $DRY_RUN_CMD find "$geProtonDest/files/lib/wine" -type f -perm /222 -exec chmod a-w {} +
    '') geProtons
  );

  home.stateVersion = "25.11";
}

