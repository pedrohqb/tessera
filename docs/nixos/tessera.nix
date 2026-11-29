# What Tessera needs from NixOS: Flatpak, the card service (pcscd), p11-kit
# and the user's p11-kit server, which hands Tessera's tokens to the other
# apps. NixOS's p11-kit ships no systemd units, and nothing lives in /usr, so
# all of it goes in the system's configuration.
#
# Use: copy this file to /etc/nixos/, add it to `imports` in
# configuration.nix, then `sudo nixos-rebuild switch` and log out and back
# in. Then install Tessera and your token's driver (README, steps 2 and 3).
#
# The commands Tessera's window gives for this step, and for a driver's
# one-time setup, work on NixOS too, but they change the system outside its
# configuration: this file is the NixOS way to do the same.
{ pkgs, ... }:

{
  # GNOME and Plasma already turn on the portals Flatpak needs.
  services.flatpak.enable = true;

  services.pcscd.enable = true;

  # Only for a driver whose one-time setup asks the card service to leave its
  # token alone (today, the ePass2003 driver from Feitian, for tokens
  # formatted by Feitian's software). Uncomment in place of the window's
  # command; it takes the token away from OpenSC and every other program that
  # uses the card service.
  # systemd.services.pcscd.environment.PCSCLITE_FILTER_IGNORE_READER_NAMES = "Feitian ePass2003";

  # p11-kit: the program (for the server) and p11-kit-proxy.so, which Tessera
  # registers in the native apps from /run/current-system/sw/lib.
  environment.systemPackages = [
    pkgs.p11-kit
    pkgs.p11-kit.out
  ];

  # The user's p11-kit server, at the path the Flatpak apps look for it.
  systemd.user.services.p11-kit-server = {
    description = "p11-kit server";
    documentation = [ "man:p11-kit(8)" ];
    wantedBy = [ "default.target" ];
    serviceConfig = {
      ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p -m 700 %t/p11-kit";
      ExecStart = "${pkgs.p11-kit.bin}/bin/p11-kit server -f -n %t/p11-kit/pkcs11 pkcs11:";
      Restart = "on-failure";
    };
  };
}
