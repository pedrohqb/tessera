# Architecture

## The path from a token to the app

```
USB token ──► pcscd (system)
                 │  --socket=pcsc
                 ▼
┌──────────────── Tessera's sandbox ─────────────────┐
│ one p11-kit server per driver:                     │
│   $XDG_RUNTIME_DIR/tessera/safesign  ◄─ libaetpkss │
│   $XDG_RUNTIME_DIR/tessera/safenet   ◄─ libeToken  │
│   $XDG_RUNTIME_DIR/tessera/serproid  ◄─ libserproidp11 ──► Serpro cloud
│ each connection is handled by `tessera remote`     │
│ shared drivers: one `tessera shared` instead:       │
│   $XDG_RUNTIME_DIR/tessera/opensc    ◄─ opensc-pkcs11 │
│   $XDG_RUNTIME_DIR/tessera/epass2003 ◄─ libcastle ──► USB (own access)
│     (needs --device=usb, given by the user)        │
└────────────────────────────────────────────────────┘
                 ▲  "remote: unix:path=…" in
                 │  ~/.config/pkcs11/modules/tessera-<driver>.module
┌──────────────── system ────────────────────────────┐
│ p11-kit-server.socket ($XDG_RUNTIME_DIR/p11-kit/pkcs11)
│   serves: system trust + system modules            │
│           (OpenSC, if any) + Tessera's drivers     │
└────────────────────────────────────────────────────┘
                 ▲  --filesystem=xdg-run/p11-kit/pkcs11
                 │  + the runtime's p11-kit-client.so
   PJeOffice Pro · Firefox · Chromium · Chrome · Edge · Brave · Papers · Okular
```

1. Tessera starts one p11-kit server for each enabled driver, each with its own socket in `$XDG_RUNTIME_DIR/tessera/<driver>` (for OpenSC and for a driver that talks to its token over USB itself, `tessera shared` instead: [below](#one-process-for-a-usb-driver)).
2. For each driver that answers, it writes the file `~/.config/pkcs11/modules/tessera-<driver>.module` on the system, with a single meaningful line: `remote: unix:path=/run/user/<uid>/tessera/<driver>`. This way the system's p11-kit starts including these tokens among its modules.
3. The system's own p11-kit server (`p11-kit-server.socket`, activated once by the user; on Debian, Ubuntu and NixOS, which ship no units for it, a plain user service at the same path) serves all of this at `$XDG_RUNTIME_DIR/p11-kit/pkcs11`: the system trust, the system modules and Tessera's drivers.
4. A Flatpak app that is given `--filesystem=xdg-run/p11-kit/pkcs11` finds that socket in the same place and uses it through the runtime's `p11-kit-client.so`. Native apps see it through `p11-kit-proxy.so`.

No vendor package is installed on the system. The only things Tessera writes outside its own sandbox are the `tessera-*.module` files and, in the apps, the module's registration in the NSS database (see [Apps](apps.md)).

## Why not a simpler shortcut

The path has one extra hop (the system server) because two Flatpak rules make the direct path impossible:

- **Flatpak turns off p11-kit's user configuration in every sandbox.** It writes `/etc/pkcs11/pkcs11.conf` with `user-config: none`. So no process inside a sandbox can load a p11-kit configuration of its own (for example, a list of Tessera's modules). That is why each driver has its own server, which needs no configuration at all (`--provider <driver>`), and joining the drivers together is left to the system's p11-kit, which reads `~/.config/pkcs11/modules`.
- **Flatpak occupies `$XDG_RUNTIME_DIR/p11-kit` with its own trust server** (from `flatpak-session-helper`) and removes `P11_KIT_SERVER_ADDRESS` from the environment. That is why Tessera cannot serve at the default address. The attempt to mount `xdg-run/p11-kit` inside Tessera's sandbox failed with `bwrap: Can't mount on symlink destination /run/user/1000/p11-kit`. The sockets live in `xdg-run/tessera`.

The `xdg-run/p11-kit/pkcs11` permission given to an app replaces, for that app only, Flatpak's trust server with the system server. Since the system server also serves the system trust, the app does not lose the root certificates.

## The process that loads the driver

`p11-kit-server` creates one process per connection and, in that process, runs the `p11-kit-remote` executable from the `P11_KIT_PRIVATEDIR` directory. Tessera points that variable to `$XDG_DATA_HOME/tessera/libexec`, where it writes a `p11-kit-remote` that only runs `tessera remote "$@"`. This way, the one that loads the driver is Tessera itself (`src/remote.rs`). Before loading the driver, `tessera remote`:

- resets all signals to their default behavior and unblocks the mask (`p11-kit-server` ignores some, and ignored signals carry across `exec`);
- moves the p11-kit channel off standard input and output, which become `/dev/null` and the log, so that a driver that writes to standard output does not corrupt the protocol;
- wraps the driver's function table to hand it stable copies of the mechanism parameters (see [SerproID](drivers.md#serproid)). This is the fix that made SerproID work through p11-kit;
- with `TESSERA_TOKEN_SERIAL` in the driver's environment (SerproID's, by default), reports that serial number for its tokens, so apps that tell tokens apart by serial do not take it for p11-kit's trust store (see [SerproID's serial number](drivers.md#its-serial-number));
- with `TESSERA_PSS_VIA_RAW=1` (the ePass2003's), makes RSA-PSS signatures with the driver's raw RSA, since the driver's own PSS fails (`src/pss.rs`; see [ePass2003](drivers.md#epass2003-feitian));
- with `TESSERA_REMOTE_TRACE=1`, records each call in the log (see [Troubleshooting](troubleshooting.md)).

Each driver's environment comes from the `[env]` of its `driver.toml` (for example, SerproID's `LD_PRELOAD`), and `LD_LIBRARY_PATH` comes from `library_path`.

### One process for a USB driver

A driver whose `driver.toml` says `usb = true` (Feitian's ePass2003 library) talks to its token over USB itself, not through pcscd. What follows also serves a driver that says `shared = true` (OpenSC, whose cards can be slow to open), without the USB part. A process per connection would have each app, and each listing, load it anew, and two processes would hold the same USB device. So its server is `tessera shared --socket … --provider …` (`src/shared.rs`), one process that:

- loads and initializes the driver once, and reads its tokens once at start (warm-up), with timings in the driver's log;
- serves each connection on a thread of its own (named `tessera-conn`, which is how supervision tells an app is connected), through the same `p11_kit_remote_serve_tokens` as `tessera remote`, with the same wrappers (`stable`, `serial`, `pss`, `trace`);
- gives each connection a function list whose `C_Initialize` and `C_Finalize` leave the driver initialized, whose sessions are kept apart per connection (`C_CloseAllSessions` and a closed connection close only that connection's), and which lets one call at a time into the driver.

The login state belongs to the driver, so the apps share it: once one has entered the PIN, the others find the token logged in while a session is open. Such a driver's listing may take 60 s instead of 10, since giving up on it ends only the listing's own process, not the one talking to the token.

Such a driver can also need the USB devices and pcscd to leave its reader alone (`pcscd_ignore = "<reader name>"`): Tessera holds it back until both are so, and the window shows the commands (`src/setup.rs`; see [ePass2003](drivers.md#epass2003-feitian)). `--device=usb` is not in the manifest: the user gives it with `flatpak override`, only if they use such a driver.

## Supervision of the drivers

Supervision runs in the service, with or without the window (`supervise` in `src/ui/supervise.rs`, `check_drivers` in `src/main.rs`):

- Every 4 s with the window open, every 16 s with it closed (and every 10 s in `tessera serve`), Tessera lists the tokens of each running driver. It does this in a separate process (`tessera list-tokens`), with a 10 s limit, so that a hung driver does not hang the window.
- The drivers that answer are published on the system. Those that do not answer within 10 s stop being published and are restarted; those that answer with an error only stop being published. After 3 times in a row without an answer, the driver is stopped, and the reason appears in its row in the window. A hung driver published on the system would hang every app that loads p11-kit. That is what happened with SafeNet without a token in the first test in Firefox.
- Each (re)start of the service (opening, Start/Restart, switching a driver on or off, Quit) increments a "generation". A listing that started before is discarded and redone right away. Before this rule, the stale result switched off the driver that had just come back.
- **Quit** stops the servers and deletes the `tessera-*.module` files, so the apps do not wait for servers that do not exist.

## Window, tray and background

- The service is an `adw::Application` with a "hold": it keeps running when the window closes.
- While the service runs, with the window open or closed, there is a tray icon (it can be removed on the System page, with **Show an icon in the tray**) (StatusNotifierItem, through the `ksni` library) with the summary ("Serving · 2/2 driver(s) · 2 published · 2 token(s)"), **Open Tessera** and **Quit (stop serving the tokens)**. GNOME shows this icon with the AppIndicator extension, which Bluefin, Aurora and Ubuntu already ship; KDE shows it without an extension. The same summary goes to the Background portal, which GNOME shows in the list of background apps.
- `tessera --background` starts only the service. It is the command the Background portal uses when automatic start is on.

## Flatpak permissions

| Permission | What for |
|---|---|
| `--share=ipc`, `--device=dri` | The window (X11 shared memory, graphics acceleration) |
| `--socket=pcsc` | Talking to the system's `pcscd`, which owns the USB readers |
| `--device=usb` (not in the manifest) | Only for a driver that talks to the token over USB itself (the ePass2003's); the user adds it with `flatpak override --user --device=usb io.github.pedrohqb.Tessera`, as the window shows |
| `--share=network` | SerproID (cloud) and revocation checks by the vendor tools |
| `--socket=x11`, `--socket=wayland` | The window; full X11 because SerproID (JavaFX) and Token Administration only draw through X11 |
| `--filesystem=xdg-run/tessera:create` | The sockets of the driver servers |
| `--filesystem=xdg-config/pkcs11:create` | Writing the `tessera-*.module` files; no other file is touched |
| `--filesystem=xdg-run/p11-kit/pkcs11` | Checking whether the apps see Tessera's tokens through the system server (see [Apps](apps.md)) |
| `--filesystem=xdg-data/flatpak/overrides:ro` | Showing whether step 1 of each app has already been done |
| `--filesystem=xdg-data/flatpak/appstream:ro` and `/var/lib/flatpak/appstream:ro` | Showing each app with its own icon, installed or not: the AppStream data Flatpak keeps for each remote (Flathub, FlatPark) has the icons of every app in it |
| `--filesystem=xdg-data/flatpak/app:ro` and `/var/lib/flatpak/app:ro` | Knowing which Flatpak apps are installed: the Thunderbird ESR and old-ID rows show only then, and the native Chromium-based browsers, Evolution and LibreOffice are not set up in `~/.pki/nssdb` when the Chromium or Evolution Flatpak, which reads it too, is installed. Nothing is written |
| `--filesystem=~/.var/app/org.gnome.Papers/config`, `~/.var/app/org.kde.okular/config` | Their config folders, where Tessera makes the own NSS database of Papers and of Okular (no `:create`: Tessera makes no folders for apps that are not installed) |
| `--filesystem=~/.var/app/org.mozilla.firefox/config/mozilla/firefox` and `.../.mozilla/firefox` | Registering the module in the Firefox profiles |
| `--filesystem=~/.pki/nssdb` and, for Chromium, Brave, Chrome and Edge, `~/.var/app/<browser>/data/pki/nssdb` and `~/.var/app/<browser>/.pki/nssdb` | Registering the module in the NSS database of the Chromium-based browsers (the new one, since Chromium 146, and the old one) |
| `--filesystem=~/.var/app/org.mozilla.thunderbird/.thunderbird` and `.../config/thunderbird`, the same for `org.mozilla.thunderbird_esr`, and `~/.var/app/org.mozilla.Thunderbird/.thunderbird` | Registering the module in the Thunderbird profiles |
| `--filesystem=~/.var/app/org.gnome.Evolution/data/pki/nssdb` | Evolution's own database, when it has no `~/.pki/nssdb`: only removing a duplicate module |
| `--filesystem=~/.var/app/org.libreoffice.LibreOffice/config/libreoffice` and `.../data` | LibreOffice's certificate path (`CertDir` in `registrymodifications.xcu`) and the empty NSS database it points to |
| `--filesystem=~/.var/app/io.github.intoolswetrust.JSignPdf/config` | JSignPdf's `jsignpdf/pkcs11.cfg` and its keystore type (`jsignpdf/config.properties`) |
| `--filesystem=~/.var/app/net.code_industry.MasterPDFEditor/config` | Master PDF Editor's PKCS#11 provider (`Code Industry/Master PDF Editor 5.conf`) |
| `--filesystem=~/.mozilla/firefox`, `xdg-config/mozilla/firefox` and `xdg-data/pki/nssdb` | The native apps (see [Apps](apps.md#native-apps)): the native Firefox's profiles and the database the native Chromium-based browsers (and Evolution) share since Chromium 146 |
| `--filesystem=~/.pjeoffice-pro` | The native PJeOffice Pro's list of A3 libraries (`list.a3`) |
| `--filesystem=~/.thunderbird` and `xdg-config/thunderbird` | The native Thunderbird's profiles |
| `--filesystem=xdg-config/libreoffice` | The native LibreOffice's certificate path (`CertDir`) |
| `--talk-name=org.kde.StatusNotifierWatcher` | The tray icon |
| `--persist=.config/serproid` | SerproID's certificate folder and log stay in Tessera's own data |

The web signer extensions (`io.github.pedrohqb.Tessera.Signer.<Name>`, see [Web signers](signers.md)) add no permission: Tessera only reads their `signer.toml`, and the browsers run them, with the access the user gives each browser by a command.

The app folders do not get `:create`. The app creates its own folders the first time it runs, and Tessera does not create folders for apps that are not installed. A folder that did not exist when Tessera started stays invisible to it until it restarts; so does a driver extension installed since. For that, the menu has **Restart Tessera**, and an app's step 2 offers it when the app is installed but its folder is not seen: Tessera starts again through the Flatpak portal (`Spawn`), in a sandbox mounted afresh, and the new instance waits for the old one to leave the session bus before taking its place.

## Security

What Tessera protects against, what it does not, and why.

**Downloads.** The vendor drivers, each a separate extension installed only by those who need it, come from the vendors' own sites over HTTPS, at install time, and Flatpak checks each file against the SHA256 pinned in the extension's manifest: a file changed on the way, or on the vendor's site, makes the installation fail. FlatPark's package pins Tessera's own release tarball the same way. A weekly workflow (`check-downloads.yml`) opens an issue if a vendor's file stops matching.

**No network path.** Everything between the apps and the drivers goes through Unix sockets under `$XDG_RUNTIME_DIR` (`/run/user/<uid>`), a folder only the user (and root) can open; p11-kit also creates its sockets without access for group and others. Nothing listens on a network port, so nobody on another machine, and no other user of the same machine, can reach a token through Tessera.

**What crosses the sockets.** PKCS#11 calls: listing tokens and certificates, the PIN when an app logs in, the data to sign and the signature. For a TLS login, that is the hash of the handshake and its signature; the TLS session keys stay in the browser, so watching or tampering with this channel does not open or alter the connection to the site.

**The limit: programs running as the user.** A program that already runs unsandboxed as the user can connect to Tessera's sockets and use a token as the user would (it still needs the PIN, unless the driver keeps a token logged in across connections, which varies; SerproID asks for approval on the phone for every signature). It could also pose as a token, by editing a `tessera-*.module` file in `~/.config/pkcs11/modules` or by listening on a driver's socket path while Tessera is closed, and so catch the PIN the next time it is typed. This is the same trust boundary as `ssh-agent` or `gpg-agent`, whose sockets are protected only by the user's permissions, and as a native vendor install, where any such program can load the vendor's library itself or edit Firefox's `pkcs11.txt`. On a Linux desktop, code running as the user is trusted with what the user can do.

**Sandboxed apps.** A Flatpak app reaches the tokens only after step 1 (`--filesystem=xdg-run/p11-kit/pkcs11`), which the user grants per app. An app without it does not see the system's p11-kit server, and so no token.

**The drivers.** The vendors' drivers are closed source. They run inside Tessera's sandbox, one process per connection (one for all, for OpenSC and a USB driver), with Tessera's permissions only (the list above; a Flatpak extension has none of its own): they do not see the home folder, and nothing of theirs is installed on the system. A native install, by contrast, runs the vendors' install scripts as root and loads their libraries into every app that uses the token.

**The web signers.** Web PKI and the WebSigners are closed source too, and run in each browser's sandbox, not Tessera's, with that browser's permissions plus what their command adds: read access to the extension's own folder, a data folder in the browser's own, and, in Firefox, X11. They reach the tokens as the browser does, and ask for the PIN in their own dialog. The vendors' packages, by contrast, put their manifests in the system's browser folders and run their install scripts as root.

**Tessera's own reach.** Tessera writes to other apps' certificate databases (the `pkcs11.txt` of the Firefox profiles and of the Chromium-based browsers' NSS databases, PJeOffice Pro's `list.a3`) and to `~/.config/pkcs11/modules`, where, besides its own modules, it switches the system's OpenSC off (two files of its own, which stay with Tessera closed; a switch in the window removes them; see [Drivers](drivers.md#opensc)). Only Tessera's own entries are added or removed, and other programs' modules are never touched, but a compromised Tessera could register a module of its choice there. That is why its permissions are listed above one by one, why each one is limited to the folder it needs, and why none of the browser folders gets `:create`.
