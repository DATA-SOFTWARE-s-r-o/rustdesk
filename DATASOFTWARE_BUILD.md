# DataSoftware Remote — build and maintenance

`DataSoftware Remote` is a customised build of the RustDesk OSS client for
DataSoftware's self-hosted RustDesk infrastructure. It is a normal RustDesk
client: no RustDesk Server Pro features are used and no paid components are
required.

This document is the maintenance contract for the fork. It contains no secrets.

- Branch: `datasoftware-custom-client`
- Base: upstream tag `1.4.9`
- Upstream: <https://github.com/rustdesk/rustdesk>
- Fork: <https://github.com/DATA-SOFTWARE-s-r-o/rustdesk> — the update source
  since 1.5.0-3. The earlier <https://github.com/PeterLinuxOSS/rustdesk> keeps
  serving the bridge release to older clients; see section 7b.

---

## 1. What is customised

The customisation is deliberately tiny and kept in one place. Everything else
in the tree is untouched upstream code.

| File | Purpose |
| --- | --- |
| `src/datasoftware.rs` | **All** DataSoftware configuration and the update-source lookup. New file. |
| `src/lib.rs` | One line: `pub mod datasoftware;` |
| `src/common.rs` | Two marked hooks (see below). |
| `flutter/lib/desktop/pages/desktop_setting_page.dart` | About dialog: website link and copyright line. |
| `flutter/windows/runner/Runner.rc` | Windows executable metadata. |
| `Cargo.toml`, `Cargo.lock` | Build version (see §5). |
| `.github/workflows/datasoftware-windows.yml` | Windows x86_64 and macOS (x86_64, aarch64) build and release. New file. |
| `.github/datasoftware/package_macos.sh` | Brands, signs and packs the macOS app (§4d). New file. |
| `src/updater.rs` | One marked hook: the macOS root updater accepts this client (§4d). |
| `flutter/macos/Runner/AppIcon.icns`, `res/mac-icon.png` | Branded macOS icons. |
| `.github/workflows/datasoftware-upstream-sync.yml` | Weekly upstream merge proposal. New file. |
| `.github/datasoftware/set_version.py` | Keeps the build version and the release tag in sync. New file. |
| `.github/datasoftware/check_customisation.py` | Verifies the customisation is intact. New file. |
| `.github/datasoftware/merge_upstream.sh` | Performs an upstream merge safely. New file. |
| `.claude/agents/upstream-sync.md` | Claude Code agent for merges that need judgement. New file. |
| `.github/datasoftware/generate_icons.py` + `logo-source.png` | Regenerates every icon from the logo. New files. |
| `flutter/lib/datasoftware.dart` | First-run permanent password. New file. |
| `flutter/lib/desktop/pages/desktop_home_page.dart` | One hook: shows the first-run password. |
| `flutter/assets/icon.png`, `res/*.png`, `res/*.ico`, `app_icon.ico` | Branded icons. |
| `src/lang/sk.rs`, `src/lang/en.rs` | Strings for the password dialog. |
| `.gitignore` | Two `!` exceptions so the new PNGs are not ignored. |

The hooks in `src/common.rs` are wrapped in
`// >>> DataSoftware ... <<<` comment markers so they are easy to find in a
merge conflict.

### Branding

- Application name: **DataSoftware-Remote**
- Company / website: **DataSoftware**, <https://datasoftware.sk>

> **The app name must not contain a space.** It is not just a label: upstream
> interpolates it unquoted into Windows shell commands — `sc create {app_name}`,
> `sc stop/delete/start {app_name}` and `taskkill /F /IM {app_name}.exe`, 17
> places in `src/platform/windows.rs` — and `res/msi/preprocess.py` runs
> `<dist>/<app name>.exe` through cmd.exe without quoting the path. A space
> splits the service name and breaks installation and the MSI build. Upstream
> documents the same constraint in `src/lang.rs`: *"app_name only contains
> alphanumeric and hyphen"*. `src/datasoftware.rs` has a unit test enforcing it,
> and the build workflow checks that its `APP_NAME` matches the Rust constant.
>
> The spaced form **DataSoftware Remote** is therefore used only where it is
> purely cosmetic and safe: the Windows executable metadata
> (`ProductName`, `FileDescription`) in `flutter/windows/runner/Runner.rc`, which
> is what Explorer shows under Properties → Details.

The name is set once, via `config::APP_NAME`. Upstream derives a lot from that
single value, so most of the branding follows automatically:

- window title (`flutter/windows/runner/main.cpp` reads it from the DLL through
  `get_rustdesk_app_name`),
- install directory `C:\Program Files\DataSoftware-Remote`, installed
  executable `DataSoftware-Remote.exe`, Windows service name and the
  Add/Remove Programs entry (`src/platform/windows.rs`),
- configuration directory `%APPDATA%\DataSoftware-Remote`,
- every translated string: `src/lang.rs` replaces `RustDesk` with the app name
  for custom clients, so e.g. `About RustDesk` renders as
  `About DataSoftware-Remote`,
- `is_custom_client()`, which upstream defines as
  `get_app_name() != "RustDesk"`.

MSI branding is passed to `res/msi/preprocess.py` as build arguments
(`--app-name`, `-m`), not patched into the source.

**Deliberately left as `rustdesk`** — changing these would break the build, the
updater or Windows compatibility:

- the Cargo package name, the `rustdesk.exe` build output and the
  `rustdesk-*` release asset names (see §4),
- `InternalName` / `OriginalFilename` in `Runner.rc`, which describe the actual
  built file,
- DLL, printer-driver, virtual-display and service component names,
  `RuntimeBroker_rustdesk.exe`, the `rustdesk://` URI scheme and the IPC
  protocol identifiers.

### Server configuration

| Setting | Value |
| --- | --- |
| ID / rendezvous server | `api.datasoftware.sk` |
| API server | `https://remote.datasoftware.sk` |
| Relay server | empty — automatic |
| Public key | `7yMWvosWrAbR2iUFsvbyL0YrMx9P839UfShu+bdwMGg=` |
| `allow-auto-update` | `Y` |
| `allow-remote-config-modification` | `Y` (since 1.5.4-3) |

Only the **public** server key is shipped. The RustDesk server private key must
never be committed to this repository.

### Icons

Every icon comes from the DataSoftware logo, regenerated from one source by:

```bash
python3 .github/datasoftware/generate_icons.py
```

The source is `.github/datasoftware/logo-source.png` (512x512, the app icon
from datasoftware.sk). Replace it and re-run to change the logo. RustDesk reads
icons from four unrelated places, and all four have to be updated together:

| File | Where it shows |
| --- | --- |
| `flutter/assets/icon.png` | In-app logo (`loadIcon()`) **and** the Windows tray: `src/tray.rs::load_icon_from_asset()` reads `data\flutter_assets\assets\icon.png` next to the exe and only falls back to `res/tray-icon.ico` if it is missing |
| `flutter/windows/runner/resources/app_icon.ico` | The executable, via `Runner.rc` |
| `res/icon.ico` | Copied into the MSI by `res/msi/preprocess.py`: installer and Add/Remove Programs |
| `res/tray-icon.ico` | Tray fallback, compiled in by `src/tray.rs` |

`.gitignore` has a repository-wide `*png` rule. `flutter/assets/icon.png` and
the logo source are new files in this fork, so they needed explicit `!`
exceptions — without them the branded tray icon silently never ships. The
`res/*.png` files were already tracked, so the rule never affected them.

### Client behaviour

| Setting | Value | Map |
| --- | --- | --- |
| `disable-discovery-panel` | `Y` | `OVERWRITE_LOCAL_SETTINGS` |

Enforced, so the "Discovered" (LAN discovery) tab is gone and the customer
cannot switch it back on.

**`verification-method` is deliberately left alone.** Upstream's default is
`use-both-passwords`, under which the permanent password already works
(`hbb_common::password_security::permanent_enabled()` is true for anything but
`OnlyUseTemporaryPassword`). Pinning `use-permanent-password` would not enable
anything — it would only switch off the one-time password, and that is the
only credential a machine has until the UI runs for the first time. Upstream
never generates a permanent password on its own, so on a silent MSI install
where nobody opens the window, pinning it would leave `has_valid_password()`
false and the machine unreachable. A unit test and a customisation check both
assert the override stays absent.

---

## 1b. First-run permanent password

RustDesk stores the permanent password **hashed** — that is why the main window
shows `-` once one is set. The plaintext exists only at the moment it is
chosen, and upstream never creates one by itself.

`flutter/lib/datasoftware.dart` therefore, on the first start of an *installed*
client, generates a 14-character password with `Random.secure()`, applies it
with `mainSetPermanentPasswordWithResult`, and shows it once in a dialog with a
copy button. Its only hook into upstream code is one call in
`desktop_home_page.dart`'s `initState`.

Properties worth knowing:

- **Per machine.** One compromised endpoint exposes nothing else. A single
  shared password baked into the build would have to sit in the binary in
  readable form for the dialog to display it, and anyone with the installer
  could extract it.
- **Never stored in plaintext**, and it leaves the machine only sealed to
  DataSoftware's key, see "Reporting the password to support" below.
- **Dismissing without confirming is safe.** The next start generates and shows
  a *new* password rather than pretending to recover the old one, which is
  impossible. So the dialog always shows the password actually in effect.
- The acknowledgement is recorded in the local option
  `datasoftware-initial-password-acknowledged`.

  It lives in the **`[options]` table** of `<app name>_local.toml`, which is
  where `LocalConfig::get_option` reads it from. Setting it by appending to
  the end of that file puts it in whatever table happens to be last
  (`[ui_flutter]`), where it is silently ignored — and the dialog then
  generates a fresh password over whatever was there. That matters when
  adopting an existing identity, see §4c.
- The alphabet omits `0/O` and `1/l/I`, because this gets read off a screen and
  typed somewhere else.

### Reporting the password to support

Twice a customer clicked OK in the dialog without writing anything down, and
since the password is stored hashed it was gone. So, since 1.5.4-2, the client
also reports the generated password to DataSoftware's **ds-enroll** service
(source and deployment: `/root/ds-enroll` on the server):

- `flutter/lib/datasoftware.dart` calls `bind.mainDatasoftwareEnroll(id,
  password)` right before the dialog, and with empty arguments on every start
  of the installed UI. The bridge function is the one hook in
  `src/flutter_ffi.rs`.
- `src/datasoftware.rs::enroll()` seals the password with a libsodium sealed
  box to `ENROLL_PUBLIC_KEY` (X25519) and POSTs
  `{"v":1,"id","hostname","username","os","version","sealed"}` to
  `ENROLL_URL` (`https://enroll.datasoftware.sk/v1/enroll`). The installer
  contains only the public key; nothing on the machine can open the report
  again. The private key is `/root/datasoftware-secrets/enroll-x25519.key` —
  **never rotate it** without shipping a client with the new public key first,
  or every report in between is unreadable.
- Until the service answers 2xx, the sealed report stays in the local option
  `datasoftware-enroll-pending` and is retried (0 s, 15 s, 1 min, 5 min,
  15 min, 1 h), then again on the next start. A missing ID is filled in at
  delivery from the service.
- The service accepts only reports that open with its private key and keeps
  them sealed at rest. Its enroll listener is write-only; the list of devices
  and passwords is on a separate listener behind Cloudflare Access.

`check_customisation.py` checks the bridge function, both Dart calls, the URL
and that the key is a 32-byte key used with `sealedbox::seal`.

### Locking the password

`disable-change-permanent-password` **is** set, but only after a password has
been provisioned. It cannot be unconditional: the flag makes
`Config::set_permanent_password()` return false, so switching it on from the
start would block this generator too and leave the machine with no permanent
password and no way to set one.

`apply_builtin_config()` therefore turns it on only when the acknowledgement
local option is `Y`. Before the first confirmation the lock is off so the
password can be generated; afterwards it is on. That ordering is also what
keeps "dismiss the dialog and get a fresh password next start" working.

It is a *local* option, so it is evaluated per process, which is deliberate:

- **The UI** reads its own `LocalConfig`, so `Settings → Security` hides the
  password control — it already honours this flag upstream — and
  `set_permanent_password_with_result()` refuses before the IPC to the service
  is even attempted. That is the only route the customer has.
- **The service** does not get the flag, which leaves
  `rustdesk.exe --password <new>` working as an administrative reset. Nothing
  in the service changes the password on its own.

Since 1.5.4-3 the process kind decides too (`password_lock_applies_to()`):
`--server`, `--service` and `--password` never take the lock, even when they
can see the acknowledgement. On macOS the `--server` process is a LaunchAgent
of the logged-in user and reads that user's `LocalConfig`; up to 1.5.4-2 it
locked itself at start and refused every new password, including a reset,
until it was restarted with `launchctl` (issue #1).

### Resetting a forgotten password

Since 1.5.4-2 every generated password is on `klienti.datasoftware.sk`
(section "Reporting the password to support"), so look there first. To make
the client generate and report a new one:

1. Quit DataSoftware Remote (also from the tray / menu bar).
2. Remove the line `datasoftware-initial-password-acknowledged = 'Y'` from the
   `[options]` table of the logged-in user's local config:
   - Windows: `%APPDATA%\DataSoftware-Remote\config\DataSoftware-Remote_local.toml`
   - macOS: `~/Library/Preferences/com.carriez.DataSoftware-Remote/DataSoftware-Remote_local.toml`
3. Start the app. It shows the dialog with a new password, sets it and
   reports it.

Clients up to 1.5.4-2 on macOS also need the server restarted between steps
2 and 3, as the logged-in user:

```bash
launchctl kickstart -k gui/$(id -u)/com.carriez.DataSoftware-Remote_server
```

Alternatively, as an administrator on an installed client, set a password
directly with `--password <new>` (Windows: elevated prompt, the exe in the
install folder; macOS: `sudo` with the binary in `Contents/MacOS/` of the app).
That password is not reported, so record it.

The key literal is duplicated in `src/datasoftware.rs` (`INITIAL_PASSWORD_ACK`)
and `flutter/lib/datasoftware.dart` (`kDataSoftwareInitialPasswordAck`). A
drift would silently disable the lock, so `check_customisation.py` compares
them.

Dialog strings are translated; Slovak lives in `src/lang/sk.rs`, Czech in
`src/lang/cs.rs`, English in `src/lang/en.rs`. This applies to the review
invitation (section 1c) too. With the language left at its default, the app
follows the Windows regional format of the user (`sk-SK` → Slovak, `cs-CZ` →
Czech), and a key missing from that language falls back to English, not to a
related language. That is why `check_customisation.py` checks both Slovak and
Czech for the whole set.

---

## 1c. Google review invitation after a session

When a support session ends, the connection manager — the small window the
customer sees during a session — stays open and invites the customer to review
DataSoftware on Google, instead of closing. Everything lives in
`flutter/lib/datasoftware_review.dart`.

It is one neutral invitation for everybody. Google's review policy forbids
asking only satisfied customers, so there is deliberately no star rating in
front of it that would send only good ratings to Google.

It appears only when all of these hold:

- `kDataSoftwareGoogleReviewUrl` is set (empty turns the feature off),
- an accepted remote-control session of at least 3 minutes has ended — file
  transfers, terminals, camera views and port forwards do not count,
- no other session is still running and the window is not hidden by the "hide
  connection manager" option,
- this Windows user has neither opened the review nor chosen "Don't ask again",
  and was not invited in the last 30 days.

When it appears, the window is restored if the technician minimised it,
moved from the top-right corner to the centre of the screen and brought in
front of other windows. It closes on its own after 10 minutes, so it does not linger on unattended
machines. The state is two local options of the Windows user:
`datasoftware-review-done` (`Y`) and `datasoftware-review-last-shown` (epoch
milliseconds). To see it again while testing, delete both lines from
`%APPDATA%\DataSoftware-Remote\config\DataSoftware-Remote_local.toml`.

The connection manager hides or closes itself in three places after the last
session; each carries a hook that asks `holdsWindow()` first:

| File | Place | Without the hook |
|---|---|---|
| `flutter/lib/main.dart` | `hideCmWindow()` | hidden right after the session |
| `flutter/lib/models/server_model.dart` | timer callback | closed after 6 seconds |
| `flutter/lib/desktop/pages/server_page.dart` | `onRemoveId()` | closed with the last tab |

`server_page.dart` also calls `attach()` in the state constructor, which is how
sessions are counted, and wraps the "Waiting" text in `dataSoftwareReviewOr()`,
which shows the invitation in its place. `check_customisation.py` checks all of
these.

---

## 2. How the server configuration is implemented

`src/datasoftware.rs::apply_builtin_config()` is called from
`src/common.rs::load_custom_client()`.

Why there: `load_custom_client()` is the single function every process entry
point calls — `core_main()`, the Windows service (`src/service.rs`), the Flutter
FFI entry (`src/flutter_ffi.rs`) and the Windows installer path
(`src/platform/windows.rs`). Hooking the function instead of its call sites
means no process can start without the configuration. The Windows auto-updater
runs in the **service** process, so patching only `core_main()` would silently
break updates.

What it does:

- sets `config::APP_NAME`,
- puts the ID server, API server, public key and the (empty) relay into
  `config::OVERWRITE_SETTINGS`,
- puts `allow-auto-update = Y` and `allow-remote-config-modification = Y`
  into `config::DEFAULT_SETTINGS`. The second one is upstream's "Enable remote
  configuration modification": without it the settings page of the controlled
  machine is greyed out while somebody is connected, so a technician could not
  fix the configuration during the session. The permanent password stays
  locked either way (section 1b).

These are exactly the maps upstream fills from a signed custom client bundle,
so the resulting behaviour is upstream behaviour.

`OVERWRITE_SETTINGS` values are enforced: `Config::get_option()` prefers them
over the user's configuration file, and `Config::set_option()` refuses to
persist a different value. `DEFAULT_SETTINGS` values are only defaults, so an
administrator can still turn either off on a single machine.

Nothing is written to the user's configuration file, so a fresh install is
configured out of the box and unrelated user preferences are never overwritten
on startup.

### Why not upstream's `custom.txt`

Upstream's native custom-client mechanism (`read_custom_client()`) expects a
base64 blob that is **signed with a RustDesk-owned private key** and verified
against the public key hard-coded in `src/common.rs`. We cannot produce a valid
one, so we write the same values into the same maps directly.

The signed path is still intact: if a signed `custom.txt` is ever placed next
to the executable, `load_custom_client()` reads it after our defaults and it
wins.

The filename-based mechanism (`src/custom_server.rs`, the
`rustdesk-host=...,key=...` executable name, and the reversed-base64 config
string) also still works and takes priority via `EXE_RENDEZVOUS_SERVER`. It is
not used for this build.

---

## 3. How the updater was redirected

### Upstream flow (1.5.3)

1. `src/rendezvous_mediator.rs` starts `updater::start_auto_update()` on
   Windows when the client is installed and running as the server/service.
2. `src/updater.rs::check_update()` honours `allow-auto-update` and calls
   `common::do_check_software_update()`.
3. `do_check_software_update()` POSTs to `https://api.rustdesk.com/version/latest`
   (via `hbb_common::version_check_request`), which answers with a
   `https://github.com/rustdesk/rustdesk/releases/tag/<version>` URL. It is
   parsed by `release_id_from_update_url()` and
   `display_version_from_release_id()` and stored in
   `common::SOFTWARE_UPDATE_URL` if newer.
4. Since 1.5.1 (#15914), `src/updater/artifact.rs` downloads
   `rustdesk-update.json` and `rustdesk-update.json.sig` from that release,
   verifies the Ed25519 signature against the key compiled into
   `src/update_metadata.rs`, and takes the installer URL, size and SHA-256 from
   the metadata. The URL must lie in that same release.
5. It downloads the installer, checks size and hash, and runs it with
   `--update`.

### What we changed

**Step 3:** `do_check_software_update()` now calls
`datasoftware::fetch_latest_release_url()`, which does a plain
`GET https://api.github.com/repos/DATA-SOFTWARE-s-r-o/rustdesk/releases/latest`
and returns
`https://github.com/DATA-SOFTWARE-s-r-o/rustdesk/releases/tag/<tag_name>`.
Clients up to 1.5.0-2 ask `PeterLinuxOSS/rustdesk` instead; see section 7b.
`release_id_from_update_url()` accepts our repository instead of
`rustdesk/rustdesk`, and `display_version_from_release_id()` our
`<version>-<build>` tags; upstream takes only `X.Y.Z`.

**Step 4:** the metadata and the installers come from our release
(`datasoftware::release_download_prefix()`), and the client trusts our own
signing key instead of RustDesk's (section 3b).

**Step 5:** `get_update_download_file_from_url()` in `src/updater/artifact.rs`
accepts only our repository. Upstream #15529 made it accept only
`github.com/rustdesk/rustdesk/releases/download/...`. Merged unchanged, it made
**1.5.0-1 reject its own update URL**: such a client downloads nothing and has
to be updated by hand once.

Steps 1 and 2 and the download itself are untouched upstream code.

There is **no fallback** to `rustdesk/rustdesk` or to `api.rustdesk.com`: if the
GitHub lookup fails, the check simply fails and is retried later.

Each of these patches is pinned by a check in `check_customisation.py` with a
mutation in `test_tooling.py`, and by the unit tests in `src/datasoftware.rs`
(section 7).

### Clients up to 1.5.0-3

They predate step 4. They build the download URL themselves, with
`update_url.replace("tag", "download")` plus
`/rustdesk-<tag>-<arch>.<exe|msi>`, and never read the metadata. Every release
therefore still publishes the installers under exactly those names, and the
`--update` of the new version they run is the new code. The update e2e test
(section 7) walks this path whenever the previous release is 1.5.0-x.

Side effects, both intentional:

- `hbb_common::version_check_request()` now has no callers in this tree, so the
  client no longer reports a device fingerprint to `api.rustdesk.com`.
- `libs/hbb_common` is an unmodified upstream submodule. The redirect lives
  entirely in the main repository, so the submodule never needs forking.

### Other `rustdesk/rustdesk` references

A repository-wide search still finds `rustdesk/rustdesk`, but none of the
remaining hits are part of the update mechanism:

- source comments linking to upstream issues, discussions and commits,
- `.github/workflows/fdroid.yml` (Android F-Droid metadata, not built here),
- `flutter/lib/desktop/pages/desktop_home_page.dart::buildHelpCards()`, which
  links to `rustdesk.com/download` and to an upstream changelog. That whole
  branch is guarded by `!bind.isCustomClient()` and therefore never renders in
  this client.

Re-run the check after any upstream merge:

```bash
grep -rn "rustdesk/rustdesk\|api.rustdesk.com" src/ | grep -v "^src/[a-z_/]*\.rs:[0-9]*: *//"
```

The tests in `src/common.rs` and `src/updater/artifact.rs` still name
`rustdesk/rustdesk`, as URLs that must be refused.

---

## 3b. Update signing key

Since 1.5.3-1 a client installs an update only if the release's
`rustdesk-update.json` is signed with **our** Ed25519 key. RustDesk's key can
never sign our releases, so the fork carries its own:

| | |
| --- | --- |
| Key id | `datasoftware-2026-ed25519` (`src/update_metadata.rs`, `res/update/generate_update_metadata.py`) |
| Public key | `rLXWSxGq4aISi4f/DjlcUIaqDcSWMkGExYlXYP/WqXo=`, compiled into the client and written in `datasoftware-windows.yml` |
| Private key | the 32-byte seed, base64, **only** as the Actions secret `DATASOFTWARE_UPDATE_ED25519_SEED` of `DATA-SOFTWARE-s-r-o/rustdesk`, plus Peter's offline backup |

The private key is never committed and never printed by a workflow. The
release workflow's `check-key` step fails the build if the secret is missing or
is not the private half of the public key above.

**If the secret is lost or overwritten**, restore it from the backup:

```bash
gh secret set DATASOFTWARE_UPDATE_ED25519_SEED -R DATA-SOFTWARE-s-r-o/rustdesk
```

(paste the base64 seed when asked). **If the seed itself is lost**, no client
from 1.5.3-1 on can ever take another update. A new key needs a new client
build that trusts it, and that build has to be installed on every machine by
hand.

**Replacing the key on purpose** (for example after a leak): add the new key as
a second `TrustedUpdateKey` entry, ship a release still signed with the old
key, wait until the machines have it, and only then switch the signer and the
secret to the new key and remove the old entry. `check_customisation.py` pins
exactly one key, so it has to be updated for the transition as well.

---

## 4. Release assets

Every release carries these files:

```
rustdesk-<tag>-x86_64.exe      # what the Windows auto-updater installs
rustdesk-<tag>-x86_64.msi      # GPO / manual deployment
rustdesk-<tag>-x86_64.dmg      # macOS, Intel        (from 1.5.3-2, see §4d)
rustdesk-<tag>-aarch64.dmg     # macOS, Apple Silicon
rustdesk-update.json           # signed metadata, read by clients from 1.5.3-1 on
rustdesk-update.json.sig
```

One `rustdesk-update.json` lists every platform's installer; each client
picks its own entry (`windows/x86_64/exe`, `macos/<arch>/dmg`).

Clients up to 1.5.0-3 build the installer name themselves (section 3), so the
asset names **must** keep the `rustdesk-` prefix even though the installed
application is called DataSoftware-Remote. The metadata lists the same two
files, under `windows` / `x86_64` / `exe|msi`.

Two things follow from upstream's code:

- `update_msi = is_msi_installed() && !is_custom_client()`, and this is a custom
  client, so **the auto-updater always downloads the `.exe`**, even on machines
  installed from the MSI. The MSI is there for GPO/manual deployment.
- The release must be a **full release, not a pre-release**: the updater uses
  GitHub's `/releases/latest`, which skips drafts and pre-releases. The
  workflow already publishes with `prerelease: false`.

---

## 4b. Installing and updating — which method to use

Windows keeps one uninstall key per product, and `install_me()` and
`update_me()` in `src/platform/windows.rs` write it differently. That single
difference is the whole story behind the "The application is installed by
self-installation method, please uninstall it first" / error 2866 failures.

| registry value | `install_me()` | `update_me()` |
| --- | --- | --- |
| `UninstallString` | rewrites it to `"<exe>" --uninstall` | leaves it alone |
| `WindowsInstaller` | sets it to `0` | leaves it alone |
| `DisplayVersion`, `Version`, `BuildDate`, `VersionMajor/Minor/Build`, `EstimatedSize` | writes | writes |
| `%APPDATA%\<app name>\config` | untouched | untouched |

`is_msi_installed()` is exactly `WindowsInstaller == 1`. So a self-install on a
machine that was installed from the MSI flips that flag to `0`, and the MSI
registration becomes self-contradictory: msiexec still knows the ProductCode,
but the named key now claims a self-install. Every later MSI operation on that
machine fails with 2866.

| what you do | result |
| --- | --- |
| MSI over an MSI install | fine — WiX major upgrade, see the `Upgrade` table |
| EXE **Install** button over an EXE self-install | fine |
| EXE **Install** button over an MSI install | **breaks it** — the next MSI fails with 2866 |
| MSI over an EXE self-install | MSI refuses: "please uninstall it first" |
| auto-update | fine on both |

The auto-updater never calls `install_me()`. `updater.rs::update_new_version()`
launches `<downloaded>.exe --update`, which reaches `platform::update_me()`:
stop the service, copy the files, `rename_exe_cmd`, start the service. It writes
only version metadata, and on a custom client installed from the MSI it also
mirrors that metadata into the MSI's ProductCode key — see `get_reg_msi_key()`,
which deliberately requires `is_custom_client()`. Upstream built that path for
exactly this case, which is why `update_msi` excludes custom clients. **Do not
"fix" that condition**: it would move us off the path upstream tests.

One trap worth knowing: `is_setup()` is `name.ends_with("install.exe")` and the
release asset is `rustdesk-<tag>-<arch>.exe`, so double-clicking it does *not*
install anything — it opens the portable client. The damage only happens if
somebody then presses Install on a machine that came from the MSI.

**Rule: update with the same installer type you installed with, or let the
auto-updater do it.**

### When an update does not take

Seen on a Windows Server. The first update replaced most files, but the
restarted service still reported the previous version, saw the release as new
and relaunched the update - about once a minute, three times - until a service
start exceeded the 30 s SCM limit. With no recovery actions configured, the
service then stayed down for two days.

Why it happened, from `update_me()` in `src/platform/windows.rs`:

- `sc stop` only *asks* the service to stop and returns at once.
- The `XCOPY` right after it runs with **`/C`**, which skips any file it cannot
  open instead of failing. A service that is still stopping holds
  `librustdesk.dll`, the file that carries `crate::VERSION`.
- The batch has no error checking between steps and deletes its "undone"
  marker unconditionally, so `run_cmds` reports success either way.
- `XCOPY` keeps the **source** timestamps. The files in Program Files carry the
  time the payload was unpacked, not the time they were written, so file dates
  cannot tell you whether the copy took. The version the client reports to the
  server can: the BetterDesk audit log (`sysinfo_updated ... version:`) showed
  the old version at each of the extra rounds.

Two independent guards, both in our module with one-line hooks:

- **Wait for the service before copying.** `update_me()` now blocks on
  `WaitForStatus('Stopped')` for at most a minute before `XCOPY`
  (`datasoftware::wait_for_service_stop_cmd`). PowerShell rather than parsing
  `sc query`, because that output is localised.
- **Do not relaunch the same update within the hour.** `check_update()` records
  each launched version (`datasoftware-last-update-attempt`) and skips a repeat
  of the same one for `UPDATE_RETRY_AFTER_SECS`. Still being on the old version
  after launching it means it did not take; retrying every 30 s after each
  service start is what made the outage. A check started by hand ignores this.

And on the machine: **set recovery actions.** `tools/Migrate-ToDataSoftware.ps1`
does it for every machine it migrates; for one installed another way:

```
sc.exe failure DataSoftware-Remote reset= 86400 actions= restart/60000/restart/60000/restart/60000
```

Do not reach for `ServicesPipeTimeout` instead - it is machine-wide, needs a
reboot, and treats the symptom.

**Before merging an upstream release that contains rustdesk#15634** (hardened
installer scripts), deal with the wait above - otherwise it stops working with
no error at all. That change runs the update script with `PATH` restricted to
System32, where a bare `powershell` does not resolve; the batch then skips the
wait and carries on as if it were not there. It only works today because 1.4.9
inherits the machine `PATH`, which contains `WindowsPowerShell1.0`.

Check whether rustdesk#16335 has been merged. It fixes the same race upstream
with `tasklist` and `find` only, waiting for the processes rather than the
service state. If it has, drop `wait_for_service_stop_cmd` and its hook in
favour of it; if not, port that version. When porting before the merge, note
that 1.4.9 writes the update script with LF line endings, and `goto` labels are
unreliable in LF-only batch files - upstream's version relies on the CRLF that
#15634 introduces. `check_customisation.py` will not notice any of this: it
only reads the text of our function.

### Recovering a device the server refuses to register

The client's key pair lives in `%APPDATA%\<app name>\config\<app name>.toml`.
Nothing in our install, update or uninstall path removes it - the MSI's
`RemoveFile` table only drops the Start Menu folder, and its custom actions only
*read* the config. But if it is lost anyway (Windows reinstalled, profile wiped,
config cleaned by hand) the device keeps its ID, which is derived from the
machine, and presents a **new** public key.

The client then logs `server refused to register this device: NOT_SUPPORT`
every ~16 s and never registers. It does not regenerate its key, so restarting
or reinstalling does not help.

**`NOT_SUPPORT` is overloaded.** `signal/handler.go` returns it for three
different checks and the client cannot tell them apart:

| server log line | meaning | fix |
| --- | --- | --- |
| `Enrollment: queued unknown peer <id> for approval` | normal, managed mode | approve it in Device Enrollment Requests |
| `Rejected PK registration of deleted peer` | the device was deleted | hard delete, then approve |
| `PK mismatch for <id>` | stored key differs | hard delete, then approve |

Always read the server log before acting. The first case is by far the most
common - every freshly installed client starts there - and deleting such a
device instead of approving it only makes things worse.

**Changing the ID does not help.** The client-driven ID change renames the
database row and carries the stored public key with it, so a mismatch simply
follows the device to its new ID. It also needs a live source row, so it fails
outright once the device has been deleted.

**The console's delete is a soft delete, and that blocks re-enrolment.** A
soft-deleted peer is refused at `RegisterPk` on purpose - see the
`GHSA-3v82-3gf8-fxx8` comment in `signal/handler.go`: restoring the row would
let an attacker overwrite the stored key with their own. There is no "reset
key" endpoint either; `PATCH /api/peers/{id}` accepts only `note`, `user`,
`tags` and `display_name`.

So a stuck device needs a **hard** delete, which the console UI does not offer:

```bash
# on the BetterDesk host; KEY is the server's .api_key from its key directory
curl -X DELETE -H "X-API-Key: $KEY" "http://127.0.0.1:21114/api/peers/<id>?hard=true"
```

That removes the stored key, the device re-enrols within ~16 s and appears in
Device Enrollment Requests for approval.

---

## 4c. Migrating a machine from stock RustDesk

There is **no server-side push**. Stock RustDesk has its updater compiled in,
pointing at `api.rustdesk.com`; no `config_options`, strategy or telemetry
command from the console turns it into this client. The binary has to be
replaced on the machine, over the remote session already in place.

### The trap: both clients derive the same peer ID

The ID comes from the machine, so the freshly installed client computes the
same one the stock client already uses. The key pair does not come from the
machine — each client generates its own — so the second one to register is
refused with `PK mismatch` and stays unreachable for ever.

It does not look like a failure. `/api/sysinfo` is a separate HTTPS channel
that keeps working, so the console shows the new `version` and the device
appears migrated while the stock client is still the one answering.

### The fix: adopt the identity instead of creating a new one

Config values are encrypted with a key derived from the **machine** uid, not
from the application name — `hbb_common::password_security::symmetric_crypt()`
calls `get_uuid()`. So the stock client's stored blobs decrypt correctly in
this client on the same machine, and its identity can simply be copied across:

```
%APPDATA%\RustDesk\config\RustDesk.toml   ->   ...\DataSoftware-Remote.toml
```

That file holds `enc_id`, `key_pair`, `password`, `salt` and `key_confirmed` —
the whole identity. Do the same for the service profile under
`%WINDIR%\ServiceProfiles\LocalService`, with the service stopped.

The server then sees the same ID presenting the public key it already has:
no mismatch, no re-approval, and **no interruption** — verified on a live
machine, where the peer's `uptime` ran unbroken through both the adoption and
the removal of the stock client. The permanent password carries over too, so
nothing has to be handed out again.

**Set the acknowledgement flag in the same pass.** It belongs in the
`[options]` table of `<app>_local.toml`:

```toml
[options]
datasoftware-initial-password-acknowledged = 'Y'
```

Appending it to the end of the file puts it in whatever table happens to be
last (`[ui_flutter]`), where `LocalConfig::get_option` never looks — and the
first-run dialog then generates a fresh password straight over the adopted
one. See §1b.

### Running it

`tools/Migrate-ToDataSoftware.ps1` does all of the below in one pass, with a
transcript, a rollback, and a refusal to remove stock until registration is
confirmed. In an elevated PowerShell on the target:

```powershell
$s = "$env:WINDIR\Temp\mig.ps1"
iwr -UseBasicParsing https://raw.githubusercontent.com/DATA-SOFTWARE-s-r-o/rustdesk/datasoftware-custom-client/tools/Migrate-ToDataSoftware.ps1 -OutFile $s
powershell -NoProfile -ExecutionPolicy Bypass -File $s
```

Two details, both learned from RustDesk's own elevated terminal:

- **`C:\Windows\Temp`, not `$env:TEMP`.** That terminal runs as SYSTEM, whose
  profile frequently has no `AppData\Local\Temp`, so `$env:TEMP` names a
  directory that is not there and the download dies with
  `DirectoryNotFoundException`. The script itself resolves this the same way,
  see `Get-ScratchDir`.
- **`-ExecutionPolicy Bypass`,** because a downloaded script will otherwise be
  refused outright. Passing it on the command line affects only that one
  process; it changes nothing on the machine. If Group Policy pins the policy
  even that is ignored, and the script has to be run from a local copy the
  policy already trusts.

Across many machines, fetch the MSI once onto a share and pass `-MsiPath` so
each run does not pull 24 MB again.

**There is no way to push this from the server.** `sync.rs` consumes only
`sysinfo`, `modified_at` and `strategy.config_options` from the heartbeat
reply - a RustDesk client has no remote-execution channel at all, by design.
BetterDesk's `POST /api/peers/{id}/exec` does not help either: it dispatches
over the mesh or CDAP agent transports and answers *device not connected via
mesh or cdap* for an ordinary RustDesk peer. Someone has to be in a session on
the machine.

### Order of operations

1. install this client over the stock remote session (§4b: use the MSI)
2. stop the service, adopt the identity, set the flag, start the service
3. **check the server**, not the client: `key_confirmed` is worthless here
   because it was copied in. Look for `in_memory: true` on
   `/api/peers/{id}/status` and no `PK mismatch` in the signal log.
4. only then uninstall stock RustDesk

Step 3 is not ceremony. Uninstalling stock on a machine whose new client is
not registered removes the only way back in.

If a local guard is wanted for step 4, judge the client log by the timestamp
on each line and open it with `FileShare::ReadWrite` — the running service
holds it open, and filtering by the file's modified time matches refusals from
hours ago and blocks a machine that is perfectly healthy.

---

## 4d. macOS

Built by the `build-macos` job of `datasoftware-windows.yml` for Intel
(`macos-15-intel`) and Apple Silicon (`macos-15`), the same way upstream's
`build-for-macOS` job builds them. A tag push always builds both. The
Windows job waits for them, because it signs the one `rustdesk-update.json`
that lists every platform.

### Branding: a rename after the build

`build.py` produces upstream's `RustDesk.app`.
`.github/datasoftware/package_macos.sh` then turns it into
`DataSoftware-Remote.app`:

- `Contents/MacOS/RustDesk` becomes `Contents/MacOS/DataSoftware-Remote`, and
  `CFBundleExecutable` / `CFBundleName` / `CFBundleDisplayName` follow,
- `CFBundleIdentifier` becomes `sk.datasoftware.remote`,
- `CFBundleShortVersionString` becomes the release version, e.g. `1.5.3-2`.

This is the shape upstream expects of a custom client. `src/platform/macos.rs`
derives every path from the app name at run time: `is_installed()` checks
`/Applications/<app>.app`, the LaunchDaemon/LaunchAgent plists are generated
from it (`com.carriez.DataSoftware-Remote_service` / `_server`), and the
updater refuses a staged bundle without `Contents/MacOS/<app>` and
`Contents/MacOS/service`. The bundle identifier is read back from
`Info.plist`. The Xcode project and `build.py` stay untouched.

The version matters. The root updater compares the staged bundle's
`CFBundleShortVersionString` with the version in the signed metadata and
refuses a mismatch. Flutter would otherwise write `1.5.3` from
`pubspec.yaml`.

### Signing without an Apple Developer ID

There is no Apple Developer account, and there will not be one. So the DMGs
are **not notarised**, and Gatekeeper does not know the developer.

The bundle is signed with **our own self-signed certificate**, not ad hoc.
This is what makes auto-update usable on customer Macs:

- macOS keeps the Screen Recording and Accessibility permissions against the
  app's *designated requirement*. With an ad-hoc signature that is the code
  hash, which changes with every build. **Every update would silently revoke
  both permissions, and the Mac would stay unreachable until someone on site
  granted them again.**
- Our requirement is fixed by `package_macos.sh`:
  `identifier "sk.datasoftware.remote" and certificate leaf = H"<SHA-1>"`. It
  is the same for every release, so the permissions survive updates.
- No hardened runtime. It is only needed for notarisation, and its library
  validation would refuse frameworks signed without a Team ID.

| | |
| --- | --- |
| Certificate | `CN=DataSoftware Remote Code Signing, O=DataSoftware, C=SK`, RSA 2048, code signing, valid until 2051-12-04 |
| SHA-1 | `20D4793B880BF9A9019917D578845397526E9AF3`, pinned in `datasoftware-windows.yml` (`DATASOFTWARE_MACOS_CERT_SHA1`) |
| Secrets | `DATASOFTWARE_MACOS_P12_BASE64`, `DATASOFTWARE_MACOS_P12_PASSWORD` of `DATA-SOFTWARE-s-r-o/rustdesk` |
| Backup | Peter's offline copy of the `.p12` and its password |

The macOS job refuses to build if the secret holds a different certificate
than the pinned SHA-1. `package_macos.sh` verifies the designated requirement,
the identifier, the entitlements, `--version` and the DMG contents before
uploading.

**Never replace the certificate or the bundle identifier casually.** Either
change makes every Mac lose its permissions on the next update. If the
certificate is lost, a new one works for new installs, but every existing Mac
needs someone on site once. Restore the secrets from the backup instead:

```bash
base64 -w0 macos-codesign.p12 | gh secret set DATASOFTWARE_MACOS_P12_BASE64 -R DATA-SOFTWARE-s-r-o/rustdesk
gh secret set DATASOFTWARE_MACOS_P12_PASSWORD -R DATA-SOFTWARE-s-r-o/rustdesk < macos-codesign.p12.password
```

### Installing on a Mac (once per machine, on site or over a session)

1. Open the DMG and drag **DataSoftware-Remote** to Applications.
2. Start it. macOS refuses: *"cannot verify the developer"*. Open **System
   Settings → Privacy & Security** and click **Open Anyway** (on macOS 14 and
   older, right-click the app → Open also works). This is the price of not
   being notarised, and it is needed **only for this first install**. The
   updater downloads with its own HTTP client and sets no quarantine flag,
   so updates never ask again.
3. Grant **Screen Recording** and **Accessibility** when the app asks, then
   let it install its service (administrator password).
4. Note the permanent password the first-run dialog shows (§1b). It applies
   to Macs since this release.

### How a Mac updates

Upstream's silent root updater (`updater::start_auto_update_macos()`, run by
the LaunchDaemon) does the work. It checks 30 s after the service starts,
then daily, waits while a session is active, downloads the DMG, verifies it
against the signed metadata (size and SHA-256), checks the bundle identifier
and version, and swaps the bundle as root.

Upstream skips that updater for every custom client, because a custom
client must not install stock RustDesk. Ours updates from its own signed
releases, so the hook in `check_update_as_root()` lets
`APP_NAME == DataSoftware-Remote` through. No other path changed.

### What is not tested automatically

CI proves the bundle, the signature, the DMG layout, the signed metadata
and the upstream update tests. GitHub's runners cannot grant Screen
Recording, so **permissions surviving an update are verified by hand** on the
first two macOS releases: install release N, grant the permissions, wait for
N+1 to install itself, and check that a remote session still shows the
screen and takes input.

The macOS menu bar icon (`res/mac-tray-*.png`) is still upstream's: it is a
monochrome template image, and the colour logo does not reduce to one.

---

## 5. Versioning — important

`crate::VERSION` is generated from the `version` field of `Cargo.toml`
(`hbb_common::gen_version()` writes `src/version.rs`). The updater compares the
release tag against `crate::VERSION`.

**If the built client reports a lower version than its own release tag, it will
re-download and re-install the same release on every check, forever.**

Therefore the release tag and the `Cargo.toml` version must be identical. The
workflow enforces this: on a tag push it runs
`.github/datasoftware/set_version.py "$TAG"`, which updates `Cargo.toml` **and**
`Cargo.lock` (the build uses `cargo build --locked`).

Use tags of the form `1.4.9-1`, `1.4.9-2`, … Upstream's `get_version_number()`
reads a trailing `-N` as a numeric build suffix, so `1.4.9-1` compares as newer
than the `1.4.9` base. A non-numeric suffix such as `1.4.9-ds1` parses as plain
`1.4.9` and would never be offered as an update; `set_version.py` rejects it.

The tag must also not contain the substring `tag`, because clients up to
1.5.0-3 build the download URL with `update_url.replace("tag", "download")`.
`fetch_latest_release_url()` checks this at runtime.

Since 1.5.3-1 the tag is also the metadata's `release_id` and `version`, and
`display_version_from_release_id()` accepts exactly `X.Y.Z` or `X.Y.Z-N`.

---

## 6. How to build

### GitHub Actions (the supported way)

Workflow: `.github/workflows/datasoftware-windows.yml`, target Windows x86_64.

It reuses upstream's own reusable workflows for the prerequisites
(`.github/workflows/bridge.yml` and
`.github/workflows/third-party-RustDeskTempTopMostWindow.yml`) and mirrors the
Windows x86_64 steps of upstream's `.github/workflows/flutter-build.yml`.

Triggers:

- **manual** (`workflow_dispatch`) — optional `version`, and
  `publish-release` to also create the GitHub release,
- **tag push** matching `1.4.9` or `1.4.9-1` — builds and publishes the release.

A manual run can tick `skip-macos` to build Windows only, for a quick test.
A tag push always includes macOS.

Artifacts:

| Name | Contents |
| --- | --- |
| `rustdesk-<version>-x86_64.exe` | portable / self-extracting installer |
| `rustdesk-<version>-x86_64.msi` | Windows installer |
| `rustdesk-update.json`, `.sig` | signed update metadata (section 3b) |
| `datasoftware-remote-unsigned-windows-x86_64` | the unpacked build directory |

Every build, a test build included, signs the update metadata, so it needs the
`DATASOFTWARE_UPDATE_ED25519_SEED` secret (section 3b).

Code signing of the executables is not configured. Upstream's signing steps depend on
`secrets.SIGN_BASE_URL` / `secrets.SIGN_SECRET_KEY` and were left out.
Unsigned binaries will show a SmartScreen warning.

### Locally (Windows)

Requires Rust 1.75, Flutter 3.24.5, LLVM 15, vcpkg and Python 3. Follow
upstream's build instructions, then:

```bash
python3 .github/datasoftware/set_version.py 1.4.9-1
python3 build.py --portable --flutter --skip-portable-pack --hwcodec --vram
```

---

## 7. How to publish a release

1. Make sure `datasoftware-custom-client` is up to date and builds.
2. Pick the next build number, e.g. `1.4.9-2`.
3. Commit the version bump (optional — the workflow sets it anyway):
   ```bash
   python3 .github/datasoftware/set_version.py 1.4.9-2
   git commit -am "DataSoftware Remote 1.4.9-2"
   ```
4. Tag and push:
   ```bash
   git tag 1.4.9-2
   git push origin datasoftware-custom-client 1.4.9-2
   ```
5. The workflow builds, signs the update metadata, proves that the built
   client accepts it, and publishes the release with all four assets
   (section 4).
6. Wait for **DataSoftware Remote - update e2e** to go green (it starts on its
   own, see below). Do not announce the release before that.

Existing clients pick it up within a day (first check 30 s after start, then
every 24 h, skipped while a session is active).

### Update end-to-end test

1.5.0-1 passed every check and test, was published, and then refused every
update after it (section 3). Two guards exist because of that:

- **Before publishing**, two tests run in the build:
  - `this_build_can_update_to_its_next_release()` in `src/datasoftware.rs`
    takes this build's own `VERSION`, makes up the next release (`-N+1` and
    `99.0.0-1`), and walks it through the client's own steps: the tag URL
    parses, the version compares newer, and the installer URLs the signed
    metadata will name pass the download check, for both `exe` and `msi`.
  - `this_build_accepts_the_signed_release_it_ships_with()` runs after the
    signing step on the real `rustdesk-update.json(.sig)`. The client code of
    this very build must verify the signature, select both installers, and
    agree with their size and SHA-256. A wrong key, key id, version shape, URL
    or selector stops the build before anything is published.

  The checker fails the build if either test is removed, or if upstream
  reshapes the steps they repeat.
- **After publishing**, `.github/workflows/datasoftware-update-e2e.yml` runs
  when the release workflow finishes a tag build:
  - `published-release` — the tag is `/releases/latest` both in this
    repository and in the one the tag's clients ask (`UPDATE_OWNER` /
    `UPDATE_REPO`), both installers download from the URLs the updater
    builds, and, for a release with the signed updater, `rustdesk-update.json`
    names that release and its installers.
  - `customer-pc` — a clean Windows runner installs the previous release from
    its MSI and nobody touches it. Within 25 minutes the auto-updater alone
    must have moved it to the new release, the installed exe must report it,
    and the service must be running. The client logs are uploaded as an
    artifact either way.
    First it points `api.`, `remote.` and `enroll.datasoftware.sk` at
    `0.0.0.0` in the runner's hosts file: the update path only needs
    github.com, and without this every run left a `runnervm…` device in the
    console.

  It picks the previous release by itself. When there is none, for example the
  first release in a new repository, run it by hand with `from-repo` and
  `from-tag` (Actions → DataSoftware Remote - update e2e → Run workflow).

A red e2e run means customers are not getting the release. Fix it before
announcing the release. The first guard cannot see an upstream change that
stops the update after the URL check passes (download, `--update`, the service
restart). Only the second one catches that.

---

## 7b. Moving the update source

In November 2026 the update source moved from `PeterLinuxOSS/rustdesk` to
`DATA-SOFTWARE-s-r-o/rustdesk`. Clients cannot be told to look elsewhere: the
owner is compiled in (`UPDATE_OWNER` in `src/datasoftware.rs`), so the move
works through one **bridge release**:

1. 1.5.0-3 is built with `UPDATE_OWNER = "DATA-SOFTWARE-s-r-o"` and published
   in **both** repositories (the same tag is pushed to each; each repository's
   workflow builds and publishes it).
2. Clients up to 1.5.0-2 still ask `PeterLinuxOSS/rustdesk`, find 1.5.0-3 there
   and install it. From then on they ask the organisation.
3. All later releases are published only in the organisation.

This does not depend on GitHub's redirect for transferred repositories, which
would disappear for good the moment a new `PeterLinuxOSS/rustdesk` existed —
for example a fresh personal fork for an upstream pull request.

Rules that keep it working:

- **Never delete `PeterLinuxOSS/rustdesk` or its 1.5.0-3 release**, and do not
  publish anything newer there. A machine that was off for months still finds
  the bridge, updates to it, and then follows the organisation.
- **1.5.0-1 is the exception.** Its updater only accepts downloads from
  `rustdesk/rustdesk` (upstream #15529, see section 3), so no release can reach
  it. Machines on 1.5.0-1 need one manual install of any later version, for
  example during a remote session. They update by themselves after that.
- A machine on 1.4.9-x takes two steps (to 1.5.0-3 from `PeterLinuxOSS`, then
  on to whatever the organisation has), each on the next update check — within
  about a day while it is online.

---

## 8. How to merge a new upstream RustDesk release

This is mostly automated. Three pieces do the work:

| Piece | What it does |
| --- | --- |
| `.github/datasoftware/check_customisation.py` | Verifies every invariant below that can be checked mechanically. Runs in seconds, needs no toolchain. |
| `.github/datasoftware/merge_upstream.sh` | Does the merge, auto-resolves the version conflict, runs the checks, and refuses to commit a merge that breaks them. |
| `.github/workflows/datasoftware-upstream-sync.yml` | Weekly: finds the newest upstream release, runs the merge, and either opens a PR or opens an issue describing the conflicts. Never pushes to the DataSoftware branch. |

There is also a Claude Code agent, `.claude/agents/upstream-sync.md`, for the
conflicts that need judgement.

### The automated path

The scheduled workflow opens a pull request when a merge is clean. Review it,
run the Windows build, test on Windows, then merge. You can also start it by
hand from the Actions tab, optionally naming a specific tag.

### By hand

```bash
git remote add upstream https://github.com/rustdesk/rustdesk.git   # once
git fetch upstream --tags
git checkout -b upstream-sync/1.5.0 datasoftware-custom-client
bash .github/datasoftware/merge_upstream.sh 1.5.0
```

The script auto-resolves the one conflict that happens on **every** upstream
release — `Cargo.toml` and `Cargo.lock`, because upstream bumps the version and
we carry a `-N` build suffix — by taking upstream's files and re-applying our
version as `<upstream version>-1`. Those are the only lines we change in them.
Any other conflict is aborted and reported, because guessing at a conflict in
`src/common.rs` is how the auto-updater ends up pointing back at
`rustdesk/rustdesk`.

### What the automation cannot do

`check_customisation.py` is pattern matching. It proves the hooks are *present*;
it cannot prove upstream did not change what the surrounding code *means*. So
after any merge, read the upstream diff for `src/common.rs`, `src/updater.rs`,
`src/platform/windows.rs` and `res/msi/preprocess.py`, and check, in this order:

1. **`src/common.rs::do_check_software_update()`** — the most fragile hook. If
   upstream changed how the latest version is discovered, or the shape of the
   URL it stores in `SOFTWARE_UPDATE_URL`, adapt the hook. The contract our code
   must satisfy is: return `https://github.com/<owner>/<repo>/releases/tag/<version>`.
2. **`src/common.rs::load_custom_client()`** — confirm
   `apply_builtin_config()` is still called, and that it is still the single
   entry point used by every process.
3. **`src/updater.rs`, `src/updater/artifact.rs`, `src/update_metadata.rs`,
   `res/update/`** — the signed update chain (sections 3 and 3b). Confirm that
   the metadata is still read from the release the tag URL names, with the
   same file names, signature context and JSON fields, and that
   `datasoftware-windows.yml` signs what the client now expects. Any change in
   `generate_update_metadata.py` or its requirements has to reach the signing
   step and `.github/datasoftware/update_metadata_requirements-windows.txt`.
   The two tests in section 7 fail the build if the client would refuse its
   own release, but read the diff anyway.
4. **`keys::OPTION_*` constants** — `check_customisation.py` verifies these
   resolve from the crate `src/datasoftware.rs` imports them from, so a move is
   caught before the build. It has already happened: in 1.4.9 they live in
   `libs/hbb_common/src/config.rs`, but on `master` (1.5.0-dev) all of
   `OPTION_CUSTOM_RENDEZVOUS_SERVER`, `OPTION_API_SERVER`, `OPTION_KEY` and
   `OPTION_ALLOW_AUTO_UPDATE` moved to `libs/base/src/config/keys.rs`, leaving
   only "the keys hbb_common itself references" behind. **Merging 1.5.0 will
   therefore require changing the `use` in `src/datasoftware.rs` from
   `hbb_common::config::{self, keys, Config}` to import `keys` from `base`
   instead** — a one-line change. What the check cannot tell you is whether a
   key moved to a *different settings map*, which would silently change whether
   a value is enforced; verify that by hand against `KEYS_SETTINGS`.
5. **`config::APP_NAME` / `is_custom_client()`** — if upstream stops deriving
   custom-client behaviour from the app name, revisit the branding.
6. **`res/msi/preprocess.py`** — confirm `--app-name` and `-m` still exist and
   that the main executable is still expected as `<app name>.exe`.
7. **`flutter/windows/runner/Runner.rc`** and the About dialog strings —
   re-apply if upstream rewrote them.
8. **`.github/workflows/datasoftware-windows.yml`** — re-sync the `env:` block
   (`FLUTTER_VERSION`, `SCITER_RUST_VERSION`, `LLVM_VERSION`, `VCPKG_COMMIT_ID`)
   and the build steps with upstream's `flutter-build.yml`.

The workflow runs cheap guard rails before the long build: formatting of
`src/datasoftware.rs`, the presence of all three hooks, and a check that no
update path still points at `rustdesk/rustdesk` or `api.rustdesk.com`. It also
fails the build if the produced executable does not report the expected
branding and version.

---

## 9. Verifying a build on Windows

After installing the produced `.exe` or `.msi`:

1. The window title, Start menu entry and Add/Remove Programs say
   **DataSoftware-Remote**.
2. Right-click `DataSoftware-Remote.exe` → Properties → Details:
   Product name `DataSoftware Remote`, Company `DataSoftware` — the spaced
   form is intentional here; see the note in §1.
3. Settings → Network: ID server `api.datasoftware.sk`, API server
   `https://remote.datasoftware.sk`, relay empty, key ends with `+bdwMGg=`.
   These fields are enforced and cannot be changed.
4. The client gets an ID and a remote session works in both directions.
5. The window, taskbar, tray and Add/Remove Programs all show the DataSoftware
   logo, not the RustDesk one. The tray is the one most likely to be missed: it
   comes from `flutter_assets/assets/icon.png`, not from the `.ico`.
6. The peer list has no "Discovered" tab, and it cannot be re-enabled.
7. On the very first start a dialog shows a 14-character permanent password.
   Confirm it, restart, and check it does not appear again. Then connect from
   another machine using that password.
8. After confirming, `Settings → Security` no longer offers to change the
   password. `rustdesk.exe --password <new>` from an elevated prompt still
   works, which is the intended administrative reset.
9. `%APPDATA%\DataSoftware-Remote\config\RustDesk2.toml` contains no
   `custom-rendezvous-server` entry — the value comes from the built-in
   override, not from the user's file.
10. Auto-update: with a newer release published, the service picks it up within
    24 h. To test immediately, install an older build and watch
    `%APPDATA%\DataSoftware-Remote\log\` — the update check runs 30 s after the
    service starts.
11. Confirm in the log, or with a network capture, that the client contacts
    `api.github.com/repos/DATA-SOFTWARE-s-r-o/rustdesk` and never
    `api.rustdesk.com/version/latest`.

---

## 10. Licence

RustDesk is AGPL-3.0. This fork is a modified version of it and stays
AGPL-3.0; the corresponding source is this public repository.
