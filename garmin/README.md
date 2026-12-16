# worklog for Garmin (Connect IQ widget)

A widget with a glance for the Forerunner 965. The glance shows the timer state and elapsed
time (`Working 2:14 · acme`, `On break 0:12`, `Stopped · 6.5 h`). It shows the last answer at once
(cached in `Application.Storage`, elapsed time advanced from the stored time, trailing ` ?` when
older than 10 minutes or when the refresh failed; the project is dropped from such a line because
the glance is only about 16 characters wide and would cut the `?` off) and replaces it when the fetch answers. Opening it shows the state and project, the
current block's ticking clock (when stopped: today's total), `Today 4:38 / 7:00` with a progress bar,
`done ~17:42` while working (`+0:20 over` past the target, `2:22 left` on a break) and `W 22:30 · -0:30`
(week worked against the hours due up to today; green when ahead). Lines the server does not send are left
out, and on a day without a target there is no bar or done-at. When the glance is tall enough it shows a
second line, `D 4:38/7:00`, and the top line then leaves out the stopped total (`Stopped`). A cached answer from before midnight keeps its state and clock
but not its today and week figures (yesterday's totals): those lines stay empty until the phone answers. Select (button or tap) opens Start / Pause / Stop at once, also before the
phone has answered (the widget starts from the cached state); while an action is being sent a press shows
`Sending…`. After every action the watch
shows what the server returned, with one short vibration on success and three on failure.

It is sideloaded only and does no background work: it fetches when the glance or widget is shown.

## Layout

| File | Role |
|---|---|
| `manifest.xml` | App id, type `widget`, `minApiLevel` 3.4.0, product `fr965`, permission `Communications` |
| `source/Logic.mc` | Pure helpers (formatting, error text, URL/login checks, Basic auth, start body, actions) |
| `source/LogicTest.mc` | `(:test)` unit tests for `Logic` |
| `source/WorklogClient.mc` | `makeWebRequest` through the phone to `/api/<status|start|pause|stop>?brief=1` |
| `source/GlanceView.mc` | The glance (one line) |
| `source/MainView.mc`, `MainDelegate.mc`, `ActionMenuDelegate.mc` | The full widget, action menu, vibration |
| `resources/properties/`, `resources/settings/` | App settings: `serverUrl`, `user`, `password` (defaults; `local.jungle` swaps in a git-ignored `local/properties.xml` with the login) |
| `tools/mock_server.py` | Stdlib mock of the brief API for the simulator |

The server side is `?brief=1` on `GET /api/status` and `POST /api/start|pause|stop`
(`worklog/web/api.py`, `_brief`). Its payload is
`{state, date, since, elapsed_s, now, type, project, today_work_h, resume, breaks, today_expected_h,
week_work_h, week_due_h}`. `today_expected_h` is today's expected hours, `week_work_h` the ISO week's worked
hours including the running block, and `week_due_h` the expected hours of the week's days up to and including
today; the week balance the watch shows is `week_work_h - week_due_h`. `now` is the server's
wall clock; the watch does not use it (the Android widget does, for actions it queues offline). `resume` is the latest
work block today, else the latest of the previous 14 days: Start sends its type and project, so starting
after a break (or the next morning) continues the same project. `breaks` lists the break types (the server's default first,
then by recent use); Pause opens a second menu with them and sends the picked one. From a break the
action is called Resume (it sends the same `resume` body as Start).

Every start/pause/stop also sends `expect_state` (the state the watch shows). If another client changed
it, the server answers 409 `{"error": "state changed"}` and does nothing; the watch then shows
`Changed elsewhere`, vibrates the failure pattern, fetches the real state, and does not retry. After any
other failed action it also fetches the status again (a timeout may have happened after the server
acted), keeping the error text on screen. The open widget refreshes the status every 60 s (not while a
request is in flight), redraws only when the minute shown changes (10 s tick), and 30 s watchdogs clear
the fetching and sending states if no reply ever arrives (`Timed out`; if it was an action that timed out, the
status is fetched again, once, keeping the message).

Error texts: `Needs https://` (-1001, or a non-https URL configured), `Login required` (401),
`No phone link` (-104, -2), `Timed out` (-300), `Server error` (5xx), `Error <code>` otherwise;
`No login` when the URL, user or password is empty.

## Toolchain (Windows)

- Connect IQ SDK Manager with SDK 9.3.0 in `%APPDATA%/Garmin/ConnectIQ/Sdks/`. Download the
  **Forerunner 965** device in the SDK Manager (Devices tab). Java 21 is on the PATH.
- VS Code extension "Monkey C" (optional; the commands below work without it).
- Developer key: `~/.garmin/developer_key.der`, kept outside the repo. To make a new one:
  `openssl genrsa -out developer_key.pem 4096 && openssl pkcs8 -topk8 -inform PEM -outform DER -in developer_key.pem -out developer_key.der -nocrypt`
  (or *Monkey C: Generate a Developer Key* in VS Code). Sideloaded builds must be signed with the
  same key every time, or the watch treats it as a different app and drops its settings.

```sh
SDK="$APPDATA/Garmin/ConnectIQ/Sdks/connectiq-sdk-win-9.3.0-2026-10-20-95888f262/bin"
KEY=~/.garmin/developer_key.der
```

## Build, test, run (Git Bash, from the repo root)

```sh
"$SDK/monkeyc.bat" -d fr965 -f garmin/monkey.jungle -o garmin/bin/worklog.prg -y $KEY -w     # debug build
"$SDK/monkeyc.bat" -d fr965 -f garmin/monkey.jungle -o garmin/bin/test.prg -y $KEY --unit-test
"$SDK/monkeyc.bat" -d fr965 -f garmin/monkey.jungle -o garmin/bin/worklog.prg -y $KEY -r     # release, for the watch
```

Expect `BUILD SUCCESSFUL` and no warnings.

Run in the simulator (start it once with `"$SDK/simulator.exe" &`, then push builds to it).
`monkeydo.bat` takes Windows-style flags (`/t`; `-t` only prints the usage), so run the tests from
PowerShell:

```powershell
$sdk = "$env:APPDATA\Garmin\ConnectIQ\Sdks\connectiq-sdk-win-9.3.0-2026-10-20-95888f262\bin"
& "$sdk\monkeydo.bat" garmin\bin\test.prg fr965 /t   # unit tests: expect PASSED (passed=25)
& "$sdk\monkeydo.bat" garmin\bin\worklog.prg fr965   # the widget; it opens as the glance
```

In the simulator:

- The app opens as the glance. Click (tap) it to open the widget. **Enter** is Select; the arrow
  keys do not move through menus, so click a menu item to pick it.
- Settings: *File → Edit Persistent Storage → Edit Application.Properties* (serverUrl, user,
  password). Saved settings override the defaults in `properties.xml`, also across rebuilds; to
  reset them, delete `%TEMP%\com.garmin.connectiq\GARMIN\APPS\SETTINGS\*.SET`.
  The real server works with the HTTPS check left on.
- Phone link off: *Settings → Connection Type → BLE → Not Connected*. Expect `No phone link`.
- Memory is in the status bar. Measured on fr965 (2026-11-05): glance 8.6 kB of 59.9 kB, widget
  12.9 kB of 763.6 kB.
- Against the mock: untick *Settings → Use Device HTTPS Requirements* (otherwise every request
  fails with -1001 and shows `Needs https://`), run `python garmin/tools/mock_server.py` and set
  serverUrl to `http://127.0.0.1:8503`. Plain `http://` is accepted only for `127.0.0.1` /
  `localhost`; any other non-https URL shows `Needs https://`. `--fail 401` and `--fail 500` show
  `Login required` and `Server error`. The simulator never times out a request (it waited 130 s
  for `--fail slow` and showed the late reply), so `Timed out` (code -300, from the phone) can
  only be seen on the watch, e.g. with the phone paired but offline. The watchdog's `Timed out`
  (30 s) does show in the simulator. With *Connection Type → BLE → Not Connected* the requests
  fail with -104 and the widget shows `No phone link` (verified). Tick the HTTPS check again afterwards.
- `GET /ctl?state=working|break|stopped&fail=none|401|500|slow&delay=N` on the mock changes its
  state or failure mode while it runs (for the stale-state, refresh and error checks).
- If the app shows `No login` although `properties.xml` has defaults, an old saved settings file
  with empty values wins: delete `%TEMP%\com.garmin.connectiq\GARMIN\APPS\SETTINGS\*.SET` and relaunch.
  The simulator stores every app it runs as `TEST.PRG` with settings in `TEST.SET`, so the settings
  saved by one build (or by the unit tests) carry over to the next one.
- Mock login without the settings dialog: the repo's `properties.xml` has empty defaults (the debug
  build shows `No login`). Put a `properties.xml` with `http://127.0.0.1:8503` and any user/password
  in the git-ignored `garmin/bin/mock/`, and `garmin/bin/mock.jungle` with
  `base.resourcePath = ../resources/strings;../resources/drawables;../resources/settings;mock`
  (paths are relative to the jungle file; an absolute `C:` path breaks the `;` list), then build
  with `-f "garmin/monkey.jungle;garmin/bin/mock.jungle"` and delete `TEST.SET` before launching.

### Manual checks (simulator, then the watch)

1. Stopped → Select → Start: `Working`, and the web UI shows the block.
2. Select → Pause: `On break`, the clock restarts at `0:00`.
3. Select → Resume: `Working` with the same project as before the break (check the web Day view).
4. Select → Stop: `Stopped`, with today's hours below.
5. Press Select twice quickly while `…` shows: no menu opens, no double action. One press opens
   the menu without also picking its first item, and picking an item does not reopen the menu
   (selects within 500 ms of the menu opening or closing are ignored).
6. Stale state: with the widget showing Working, stop the timer from the web or `curl`; then Pause on the
   watch shows `Changed elsewhere` and the real state (`Stopped`), and nothing else happens.
7. Connection off: an action vibrates three times, shows `No phone link`, and the previous
   state stays on screen.

## Sideload to the watch

A sideloaded app does **not** appear in the Connect IQ phone app, so its settings can't be edited
there. The login is built into the app instead, as its default settings, from git-ignored files:

1. Once: `cp garmin/local.jungle.example garmin/local.jungle` and create
   `garmin/local/properties.xml` (same shape as `resources/properties/properties.xml`) with the
   URL, user and password. Both are git-ignored; never commit them.
2. Release build with the override:
   `"$SDK/monkeyc.bat" -d fr965 -f "garmin/monkey.jungle;garmin/local.jungle" -o garmin/bin/worklog.prg -y $KEY -r`
   (`grep -c <your user> garmin/bin/worklog.prg` should be non-zero).
3. Connect the watch over USB and copy `garmin/bin/worklog.prg` to `GARMIN/APPS/` (in Explorer:
   *This PC → Forerunner 965 → Internal Storage → GARMIN → Apps*; it is empty apart from system
   folders, store apps don't show there). If `GARMIN/APPS/SETTINGS/WORKLOG.SET` exists, delete it:
   saved settings override the built-in defaults. Unplug; the watch installs it.
4. On the watch, add *worklog* to the glance list (Up from the watch face → scroll to the end →
   Edit → Add).
5. Run the manual checks, once with Bluetooth off on the phone.

To change the login, edit `garmin/local/properties.xml` and repeat steps 2–3.

The real watch refuses plain `http://`, so it can only reach the public HTTPS server, not the LAN
one.

## Another device

Add one `<iq:product id="..."/>` line to `manifest.xml`, download the device in the SDK Manager,
build with `-d <id>`, and check the layout in the simulator (all positions are fractions of the
screen size). If the build warns about the launcher icon size, render `qt/icons/worklog.svg` to
the size from the device's `compiler.json` (`launcherIcon`), e.g.
`magick -background none qt/icons/worklog.svg -resize 65x65 garmin/resources/drawables/launcher.png`.
