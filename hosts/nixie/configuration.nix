# Host-specific system config for `nixie`, layered on top of the shared
# ../../configuration.nix.

{ config, ... }:

{
  # nixie is a System76 Pangolin (pang13) running System76's closed AMI-based
  # BIOS, which has no public release list or LVFS/fwupd support. The only way
  # to check for and install BIOS updates is System76's firmware daemon:
  # `sudo system76-firmware-cli schedule`, then reboot on AC power.
  hardware.system76.firmware-daemon.enable = true;

  # Printing on the home network (10.47.2.0/24), where the printers (Epson
  # ET-2900 and ET-8550) are IPP Everywhere devices that advertise over mDNS.
  # CUPS 2.4 discovers those through avahi (enabled in the shared config) and
  # creates temporary driverless queues on demand, so no drivers or
  # declared hardware.printers are needed. Declared queues would also be a
  # bad fit on a laptop: `lpadmin -m everywhere` queries the printer at
  # activation time and fails when nixie is off that network.
  #
  # cups-browsed defaults to on whenever avahi is enabled, but it's redundant
  # with CUPS's own driverless support and has a history of remotely
  # exploitable bugs (CVE-2024-47176 and friends), so it stays off.
  services.printing = {
    enable = true;
    browsed.enable = false;
  };

  # Client for the gateway's wg1 (home-marisol) instance, for when nixie is
  # away from home. The gateway has this host's public key
  # (FJX+xVDoMV/ylEIA72RE4wZgsKrY067bYIZhXSm8cng=) as a peer at 10.47.12.3. The
  # private key is unique to nixie, so it lives in its own sops file rather
  # than being shared through ssh.yaml.
  sops.secrets.wireguard_private_key.sopsFile = ../../secrets/wireguard.yaml;

  networking.wg-quick.interfaces.home-marisol = {
    # On demand, since on the home network it would only tunnel back to where
    # nixie already is: systemctl start/stop wg-quick-home-marisol.
    autostart = false;
    address = [ "10.47.12.3/32" ];
    dns = [ "10.47.2.5" "10.47.2.254" ];
    privateKeyFile = config.sops.secrets.wireguard_private_key.path;
    peers = [
      {
        publicKey = "qXuw1zEaYjmONqaumv1bkpSyhjqdLYmcbZ9FEapkj2Y=";
        endpoint = "vpn.westbathdigital.com:51821";
        # Full tunnel. ::/0 is included even though the tunnel has no IPv6
        # address so that IPv6 traffic is dropped rather than leaking around
        # the VPN.
        allowedIPs = [ "0.0.0.0/0" "::/0" ];
        # Keeps the NAT mapping alive on whatever network nixie is behind.
        persistentKeepalive = 25;
      }
    ];
  };
}
