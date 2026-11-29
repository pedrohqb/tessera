# Tessera's web signers (Lacuna Web PKI, Softplan WebSigner and Certisign
# WebSigner) in NATIVE browsers on NixOS. Flatpak browsers need none of this:
# see docs/signers.md.
#
# Each signer has two parts: the browser extension, which talks to the site,
# and a program, which the extension starts through native messaging. The
# program comes from Tessera's web signer extensions on FlatPark
# (io.github.pedrohqb.Tessera.Signer.*): Flatpak downloads the vendor's
# package at install time, checks its sha256 and unpacks it into extra/. This
# module only adds the FHS environment that runs that program straight from
# the extension's folder (Lacuna's are single-file .NET programs, which
# patchelf cannot touch), and the native messaging manifests.
#
# The programs load libaetpkss.so.3 (the plugin's "Dispositivos SafeSign AET"
# option, or "SafeSign" in Certisign's). Here that name is p11-kit's proxy,
# which sees the tokens Tessera serves.
#
# Use: copy this file to /etc/nixos/, add it to `imports` in
# configuration.nix, adjust the two lists below, then
# `sudo nixos-rebuild switch` and log out and back in. It assumes the setup
# in the README ("Prepare the system"), and the signer extensions installed in
# the system installation:
#   flatpak install --system flatpark io.github.pedrohqb.Tessera.Signer.WebPKI
#   (and .SoftplanWebSigner, .CertisignWebSigner, as needed)
{
  lib,
  pkgs,
  ...
}:

let
  # Which signers, out of: "webpki" "softplan" "certisign".
  wanted = [
    "webpki"
    "softplan"
    "certisign"
  ];

  # Which Chromium-based browsers, out of: "chromium" "chrome" "brave" "edge".
  # Native Firefox is handled through programs.firefox.
  chromiums = [ "chromium" ];

  # Where the system installation of Flatpak keeps each extension ("active"
  # points at the current version). For a user installation, use
  # "/home/<you>/.local/share/flatpak/runtime/..." instead.
  extension =
    name:
    "/var/lib/flatpak/runtime/io.github.pedrohqb.Tessera.Signer.${name}/x86_64/stable/active/files/extra";

  # libaetpkss.so.3 -> p11-kit-proxy.so (Web PKI and Softplan).
  aetpkssProxy = pkgs.runCommand "tessera-libaetpkss" { } ''
    mkdir -p $out/lib
    ln -s ${pkgs.p11-kit}/lib/p11-kit-proxy.so $out/lib/libaetpkss.so.3
  '';

  # Certisign's program crashes (SIGSEGV) when it lists the "token" of
  # p11-kit's trust store. Tessera's hide-trust.c hides those slots; here it
  # wraps the proxy instead of the Flatpak runtime's client.
  aetpkssHideTrust = pkgs.stdenv.mkDerivation {
    pname = "tessera-hide-trust";
    version = "0.4.9";
    src = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/pedrohqb/tessera/0e15ca442dd4bcabc834f37fb4a799879686a05e/flatpak/extensions/CertisignWebSigner/hide-trust.c";
      hash = "sha256-QS5ubLIqEVuIV87flXhW+Va0RGR5FL5WIq8H866KnLk=";
    };
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.pkg-config ];
    buildInputs = [ pkgs.p11-kit ];
    buildPhase = ''
      cp $src hide-trust.c
      substituteInPlace hide-trust.c \
        --replace-fail /usr/lib/x86_64-linux-gnu/pkcs11/p11-kit-client.so ${pkgs.p11-kit}/lib/p11-kit-proxy.so
      $CC -shared -fPIC -O2 -Wall -o libaetpkss.so.3 hide-trust.c $(pkg-config --cflags p11-kit-1)
    '';
    installPhase = "install -Dm755 libaetpkss.so.3 -t $out/lib";
  };

  # Libraries the programs need: .NET and Avalonia (Lacuna), GTK 3
  # (Certisign).
  libraries =
    p: with p; [
      stdenv.cc.cc.lib
      zlib
      icu
      openssl
      curl
      libxml2
      fontconfig
      freetype
      expat
      glib
      gtk3
      libx11
      libice
      libsm
      libxrandr
      libxcursor
      libxi
      libxext
      libxrender
    ];

  fhs =
    {
      name,
      program,
      aetpkss,
      folder,
    }:
    pkgs.buildFHSEnv {
      name = "tessera-${name}";
      targetPkgs = p: libraries p ++ [ aetpkss ];
      runScript = pkgs.writeShellScript "tessera-${name}-start" ''
        if [ ! -e ${folder}/${program} ]; then
          echo "tessera-${name}: the Tessera extension is not installed (FlatPark)" >&2
          exit 1
        fi
        export LD_LIBRARY_PATH=/usr/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
        cd ${folder}
        exec ./${program} "$@"
      '';
    };

  # The native messaging host's name and the browser extensions allowed to
  # call it are the same as in each extension's signer.toml.
  signers = {
    webpki = {
      name = "webpki";
      host = "com.lacunasoftware.webpki";
      description = "Lacuna Web PKI";
      run = fhs {
        name = "webpki";
        folder = extension "WebPKI";
        program = "webpki";
        aetpkss = aetpkssProxy;
      };
      chrome = [
        "dcngeagmmhegagicpcmpinaoklddcgon"
        "nedeegdmhlnmboboahchfpkmdnnemapd"
      ];
      firefox = [
        "webpki@lacunasoftware.com"
        "webpki-beta@lacunasoftware.com"
      ];
    };
    softplan = {
      name = "softplan-websigner";
      host = "br.com.softplan.webpki";
      description = "Softplan WebSigner";
      run = fhs {
        name = "softplan-websigner";
        folder = extension "SoftplanWebSigner";
        program = "websigner";
        aetpkss = aetpkssProxy;
      };
      chrome = [ "bbafmabaelnnkondpfpjmdklbmfnbmol" ];
      firefox = [
        "websigner@softplan.com.br"
        "websigner@softplan_com_br"
      ];
    };
    certisign = {
      name = "certisign-websigner";
      host = "br.com.certisign.websigner";
      description = "Certisign WebSigner";
      run = fhs {
        name = "certisign-websigner";
        # Runs from the folder that has res/, with its dialogs (see the
        # extension's apply_extra.sh).
        folder = extension "CertisignWebSigner";
        program = "cswebsigner";
        aetpkss = aetpkssHideTrust;
      };
      chrome = [ "acfifjfajpekbmhmjppnmmjgmhjkildl" ];
      firefox = [ "websigner@certisign.com.br" ];
    };
  };

  path = s: "${s.run}/bin/tessera-${s.name}";

  # Firefox and the Chromium-based browsers take different manifests.
  firefoxManifest =
    s:
    builtins.toJSON {
      name = s.host;
      description = s.description;
      path = path s;
      type = "stdio";
      allowed_extensions = s.firefox;
    };
  chromiumManifest =
    s:
    builtins.toJSON {
      name = s.host;
      description = s.description;
      path = path s;
      type = "stdio";
      allowed_origins = map (id: "chrome-extension://${id}/") s.chrome;
    };

  manifests = pkgs.runCommand "tessera-web-signer-manifests" { } (
    ''
      mkdir -p $out/lib/mozilla/native-messaging-hosts $out/share/tessera/chromium
    ''
    + lib.concatMapStrings (
      n:
      let
        s = signers.${n};
      in
      ''
        cat > $out/lib/mozilla/native-messaging-hosts/${s.host}.json <<'EOF'
        ${firefoxManifest s}
        EOF
        cat > $out/share/tessera/chromium/${s.host}.json <<'EOF'
        ${chromiumManifest s}
        EOF
      ''
    ) wanted
  );

  # Where each Chromium-based browser looks for native messaging manifests
  # in the home folder.
  folders = {
    chromium = ".config/chromium/NativeMessagingHosts";
    chrome = ".config/google-chrome/NativeMessagingHosts";
    brave = ".config/BraveSoftware/Brave-Browser/NativeMessagingHosts";
    edge = ".config/microsoft-edge/NativeMessagingHosts";
  };
in
{
  # Native Firefox: its manifests through the NixOS option (only has an
  # effect with programs.firefox.enable = true).
  programs.firefox.nativeMessagingHosts.packages = [ manifests ];

  # Chromium-based browsers: links in each user's home folder, made at login.
  systemd.user.tmpfiles.rules = lib.concatMap (
    b:
    [ "d %h/${folders.${b}} 0755 - - -" ]
    ++ map (
      n:
      let
        host = signers.${n}.host;
      in
      "L+ %h/${folders.${b}}/${host}.json - - - - ${manifests}/share/tessera/chromium/${host}.json"
    ) wanted
  ) chromiums;
}
