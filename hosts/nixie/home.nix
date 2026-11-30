# Host-specific home-manager config for `nixie`, layered on top of the
# shared ../../home.nix.

{ lib, ... }:

{
  # Laptop backlight keys. Only nixie has an internal panel (amdgpu_bl1); the
  # desktops' external monitors have no backlight device, so these live here
  # rather than in the shared binds. brightnessctl works unprivileged via
  # logind's SetBrightness for the active session, so no udev rule or video
  # group is needed.
  #
  # --min-value is a raw value because brightnessctl 0.5 silently parses a
  # percentage there as a raw number. 1311 is 2% of amdgpu_bl1's max (65535),
  # which keeps "down" from turning the panel fully black.
  wayland.windowManager.hyprland.settings.bind = [
    {
      _args = [
        "XF86MonBrightnessUp"
        (lib.generators.mkLuaInline "hl.dsp.exec_cmd('brightnessctl set 5%+')")
        { locked = true; repeating = true; }
      ];
    }
    {
      _args = [
        "XF86MonBrightnessDown"
        (lib.generators.mkLuaInline
          "hl.dsp.exec_cmd('brightnessctl --min-value=1311 set 5%-')")
        { locked = true; repeating = true; }
      ];
    }
  ];

  # Brightness readout next to volume on the shared bar. mkAfter so it's
  # appended after the shared modules-right (wireplumber is last there).
  programs.waybar.settings.mainBar = {
    modules-right = lib.mkAfter [ "backlight" ];
    backlight = {
      format = "{percent}% {icon}";
      format-icons = [ "󰃞" "󰃟" "󰃠" ];
    };
  };
  programs.waybar.style = ''
    #backlight {
      padding: 0 10px;
      color: #ffffff;
    }
  '';
}
