# Compatibility

What has been checked, and how. "Automatically" means continuous integration checks it on every push; "by hand" means someone used it with a real token. Anything not listed is expected to work but has not been confirmed.

To add a line, open an issue with the **Compatibility report** template (or tell the [Telegram group](https://t.me/advogados_linux)): distribution and desktop, token or certificate, app (Flatpak or native) and what happened.

## Checked automatically (CI)

| What | Where | How |
|---|---|---|
| Serving a token to apps, signing with PSS and PKCS#1 v1.5, refusing a wrong PIN | Ubuntu 24.04 | SoftHSM token through `tessera serve`, `tessera remote` and `p11-kit-client.so` (`tests/drivers.rs`) |
| The SerproID defect (a driver that keeps the mechanism pointer) | Ubuntu 24.04 | Fake driver that fails without Tessera's copy (`tests/drivers.rs`) |
| A driver that never answers is not published | Ubuntu 24.04 | Fake driver (`tests/drivers.rs`) |
| A USB driver served by one process to every connection, signing at once from several, and its RSA-PSS made with raw RSA verified by OpenSSL | Ubuntu 24.04 | SoftHSM as a `usb = true` driver with `TESSERA_PSS_VIA_RAW=1` (`tests/drivers.rs`) |
| A driver with `shared = true` and no USB served by one process | Ubuntu 24.04 | SoftHSM (`tests/drivers.rs`) |
| A USB driver held back until its one-time setup, with the setup row shown; a driver that is off offering to undo what is left of its setup | Ubuntu 24.04 | Window test, with `TESSERA_TEST_READERS` standing in for pcscd and `TESSERA_TEST_USB_IDS` for the plugged token |
| The window's buttons: native Firefox, Okular and Papers, PJeOffice Pro, and the Firefox Flatpak's step 2 | Ubuntu 24.04 | Through the accessibility tree, on a made-up home folder (`tests/gui/test_window.py`) |
| The p11-kit path written into PJeOffice Pro's `list.a3` exists | Fedora, Debian 13, Ubuntu 24.04, Arch Linux, openSUSE Tumbleweed | Containers with each distribution's default packages (`detection_matches_this_system`) |
| Whether NSS already loads p11-kit (no Set up needed) matches Tessera's verdict | Same five | A fresh NSS database, as a browser makes it, listed with `modutil`. On Fedora, NSS loads p11-kit through crypto-policies; on the other four, it does not |
| The vendors' downloads still match their pinned SHA256 | — | Weekly workflow (`check-downloads.yml`); a mismatch opens an issue |
| The Flatpak builds, with every icon the window uses | GNOME 51 runtime | `flatpak-builder` |
| Each driver extension builds, installs on the real vendor downloads, and leaves its module and tools where `driver.toml` says | GNOME 51 runtime | `flatpak-builder`, then `flatpak install` (`ci.yml`) |
| A token's reader or ATR points to the right driver extension | — | `src/catalog.rs` tests (eToken 5110, StarSign CUT S; none for the ePass2003's reader) |
| Each web signer extension builds, installs on the real vendor download, and has its start script, program and library link; Certisign's dialog paths are all rewritten | GNOME 51 runtime | `flatpak-builder`, then `flatpak install` (`ci.yml`) |
| A browser's command for a web signer writes valid manifests in each of its folders, in `sh` (and so bash and zsh) and fish; the override shows whether it is done | — | `src/signers.rs` tests; fish by hand |

## Tested by hand

| Desktop | Token or certificate | App | Result |
|---|---|---|---|
| Bluefin (GNOME) | SafeSign (GD Burti) | Firefox, Chromium, Google Chrome, Microsoft Edge and Brave (Flatpak) | Token visible, PIN asked once (after the fix to the duplicate module, [History](history.md) item 35) |
| Bluefin (GNOME) | SafeSign (GD Burti) | Okular and Papers (Flatpak) | Signs PDFs |
| Bluefin (GNOME) | SafeSign (GD Burti) | PJeOffice Pro (FlatPark) | Signs, with no steps |
| Bluefin (GNOME) | SerproID | Firefox (Flatpak), TLS 1.3 sites | Works since the fix in `stable.rs` (see [Drivers](drivers.md)) |
| Bluefin (GNOME) | a real token (type not recorded) | Tessera 0.2.x: Flatpak and native apps | Works |
| Fedora 44 (VM) | SerproID | Native Firefox (RPM), nothing set up | Token visible through the system's own p11-kit (crypto-policies); Tessera shows it as ready, with no button |
| KDE Plasma | — | Window, icons and tray icon on a dark panel | Works |
| KDE Plasma | SerproID | Flatpak apps, several signatures in a row | Each "approve on your phone" notification shows (since the portal notification gets a new ID each time, [History](history.md) item 36) |
| KDE Plasma | a real token (type not recorded) | Native Firefox and Chromium-based browsers | Works after Set up |
| KDE Plasma | a real token (type not recorded) | Native PJeOffice Pro (`list.a3` with p11-kit) | Works |
| KDE Plasma | a real token (type not recorded) | Native Okular and Papers, through the native Firefox's database | Sign PDFs |
| Arch Linux (a user's report) | SafeNet | PJeOffice Pro | Works (Tessera 0.2.x, with the driver built in; the 0.3.0 extension carries the same package) |
| Not recorded (a user's report in the Telegram group) | SafeNet, through the SafeNet extension from FlatPark | Not recorded | Works |
| openSUSE Tumbleweed | a real token (type not recorded) | Tessera from FlatPark, with `p11-kit-server` and its socket | Works |
| openSUSE Tumbleweed | a real token (type not recorded) | Native Firefox | Shows **Set up** (openSUSE's NSS does not load p11-kit on its own, as the CI check found); sees the token after Set up |
| Ubuntu 24.04 | — | The host's p11-kit server as a user service (Ubuntu ships no `p11-kit-server.socket`; see [README](../README.md#1-prepare-the-system-once)) | Works (the connection only). Signing fails there as on MX Linux below, by p11-kit version (0.25.3): Ubuntu 24.04 is not supported |
| Ubuntu 26.04 | a real token (type not recorded) | p11-kit 0.26.2, with the server as a user service (no `p11-kit-server.socket`) | Works |
| Bluefin (GNOME) | SafeSign (GD Burti), through the SafeSign extension (test build) | Tessera's window and apps | Works. The token first hung while Tessera's OpenSC was on; OpenSC now ignores the "StarSign" readers ([History](history.md) item 42), and with OpenSC on again the token shows once, signs and no longer hangs |
| MX Linux (Debian 13), systemd | SafeSign and SerproID | Native Firefox, Brave (Flatpak) | **Signing fails** (`SSL_ERROR_HANDSHAKE_FAILED`; `sign-test.py` through the system's p11-kit gives `CKR 0x71` with SafeSign and `CKR 0x63` with SerproID, at once). The tokens show and the PIN is asked. Cause: the system's p11-kit 0.25.5 ([History](history.md) item 38). Not supported with MX's own p11-kit |
| MX Linux (Debian 13), systemd | SafeSign and SerproID | Native Firefox, Brave (Flatpak) | Works after updating p11-kit to 0.26.x from the MX Test Repo (backported by MX on request), which confirms the cause above |
| CachyOS | SafeSign (GD Burti), through the SafeSign extension (test build) | Master PDF Editor (Flatpak) | Signs, with step 2 done by Tessera's **Set up** (`pkcs11-helper-provider`) |
| CachyOS | SerproID (cloud), through the SerproID extension (test build) | Master PDF Editor (Flatpak) | Does not sign: Master PDF Editor apparently does not wait for the approval on the phone (to be confirmed) |
| CachyOS | SafeSign (GD Burti), through the SafeSign extension (test build) | JSignPdf (Flatpak) | Signs, with the keystore type PKCS11 and the PIN as the keystore password. With OpenSC on and no card in it, the token was missing for every app until Tessera listed its drivers without a token last ([History](history.md) item 43) |
| Bluefin (GNOME) | SafeSign (GD Burti), through Tessera's extensions (test build) | Web PKI, Softplan WebSigner and Certisign WebSigner as extensions, Firefox and Brave (Flatpak) | Work, with each browser's command from the Web signers section. Certisign's after hiding the trust store's slots from it ([Web signers](signers.md)) |
| Bluefin (GNOME) | SafeSign (GD Burti) | The system's OpenSC switched off by Tessera (`~/.config/pkcs11/modules/opensc.module`) | `p11-kit list-modules` no longer lists it; the switch in the Service section turns it back on |
| Bluefin Dakota (GNOME) | a real token (type not recorded), through Tessera 0.4.9 and the three web signer extensions from FlatPark | Web PKI, Softplan WebSigner and Certisign WebSigner, Firefox 162.0.1 (Flatpak) | Not detected, all three at once, with the browser set up and each program starting fine in Firefox's sandbox; work again with `widget.use-xdg-desktop-portal.native-messaging-proxy` at 0 (December 15, 2026; [History](history.md) item 71) |
| Bluefin (GNOME) | SafeSign (GD Burti), through Tessera 0.4.0 and the three web signer extensions from FlatPark (system installation) | Web PKI, Softplan WebSigner and Certisign WebSigner, Firefox and Brave (Flatpak) | Work, with the six commands from the window, three per browser (November 10, 2026, after removing the test build) |
| CachyOS | SafeSign (GD Burti) and SerproID, through Tessera's extensions (test build) | PJeOffice Pro (FlatPark) | Lists both. Before 0.4.2 it listed only the GD Burti: SerproID's serial was the same as the trust store's ([Drivers](drivers.md#its-serial-number)) (November 12, 2026) |
| CachyOS | SafeSign (GD Burti) and SerproID, through Tessera's extensions (test build) | PJeOffice Pro, native | Switching a driver off with PJeOffice open no longer takes the other tokens away ([History](history.md) item 56) (November 12, 2026) |
| Bluefin (GNOME) | ePass2003 (Feitian, from Soluti), through the ePass2003 extension (test build) | Firefox, Brave and PJeOffice Pro (Flatpak) | Works after the two one-time steps: Serpro's client certificate test (`ccd.serpro.gov.br/testeaqui`, TLS 1.3) passes in Firefox and Brave, PJeOffice signs with Firefox open on the same token. Before Tessera made PSS itself, Firefox failed the handshake after the PIN ([Drivers](drivers.md#epass2003-feitian)) (November 16, 2026) |
| Bluefin (GNOME) | ePass2003 in the free format (formatted by OpenSC, two A1 certificates then, three later), through Tessera's OpenSC (test builds of 0.4.6 and 0.4.7) | Firefox (Flatpak) and PJeOffice Pro | Works: listed with its five certificates, Serpro's client certificate test passes in Firefox, and PJeOffice signs from 0.4.7 on (before, Java dropped OpenSC's RSA mechanism). With a process per connection it worked but Firefox hung; served by one process, it does not ([Drivers](drivers.md#opensc)) (November 17, 2026) |
| Bluefin (GNOME) | SafeSign, the older GD Burti (StarSign Crypto USB Token), through the SafeSign extension from FlatPark with the registry fix of November 18 | `pkcs11-tool` through the host's p11-kit, and PJeOffice Pro | Signs (SHA-256 and MD5 digests with RSA-PKCS; login to PJe). Before, every signature failed with `CKR_DEVICE_ERROR` ([History](history.md) item 68) |
| NixOS 26.05 | a real token (type not recorded) | Tessera's test build with the NixOS changes (after 0.4.8, [History](history.md) item 70), with the README's `configuration.nix` lines | Signs |
| NixOS 26.05 | a real token (type not recorded) | Web PKI and WebSigner from Tessera's extensions, in native browsers through the module now in `docs/nixos/web-signers.nix` (then part of nixos-adv-br) | Work |
| KDE Plasma (CachyOS) | a real token (type not recorded) | Web PKI and WebSigner, vendors' official packages, native browsers | Work with p11-kit's library (`/lib/libp11-kit.so`, the same module as `p11-kit-proxy.so` there) added by hand under the plugin's custom options |

Not yet confirmed by hand:

- **The apps added in November 2026** (see [Apps](apps.md)): Thunderbird and Evolution, as Flatpaks and native; LibreOffice, as a Flatpak and native; Assinador SERPRO, as a Flatpak. Their set-up is checked by unit tests on a made-up home folder, but they have not been tried with a real token yet (JSignPdf and Master PDF Editor have, above).
- **The OpenSC driver** (November 2026; see [Drivers](drivers.md#opensc)): built into Tessera, it serves every card OpenSC knows. Tried with one token so far, the ePass2003 it formats itself (above), in Firefox and PJeOffice: the other apps, and OpenSC's other cards (PIV and YubiKey, OpenPGP, IDPrime without SafeNet's driver), are still to be tried. An ePass2003 formatted by Feitian's software is recognized but not read ("PKCS#15 binding failed: Unsupported card"; the [ePass2003 extension](drivers.md#epass2003-feitian) reads it).
- **Undoing the ePass2003 extension's setup** from the rows of the driver switched off: the rows are checked by the window test; the commands were run by hand before the rows existed. In 0.4.6 and 0.4.7 the card service row did not show with the published extension, whose `driver.toml` had no `usb_id` (fixed in 0.4.8; the extension on FlatPark has had it since later that November).
- **The ePass2003 extension** beyond the first session: unplugging and plugging the token back with Tessera open, a reboot, suspend; Flatpak older than 1.15.11 (`--device=all`); distributions other than Bluefin.
- **RemoteID** (see [Drivers](drivers.md#remoteid)): listed as experimental; not yet tried with a real account.
- **Snap** packages (Ubuntu's Firefox and Chromium): not supported.
