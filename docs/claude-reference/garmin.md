# Garmin widget reference (`garmin/`)

Moved from `CLAUDE.md`. Build, test, simulator and sideload commands are in `garmin/README.md`.

A Connect IQ widget with a glance for the Forerunner 965 (Monkey C). Build, test, simulator and sideload commands are in `garmin/README.md`.

- **Toolchain:** Connect IQ SDK 9.3, Java 21 and a developer key outside the repo (keep using the same key). Devices come from the SDK Manager.
- **API:** the watch only uses `?brief=1` on `GET /api/status` and `POST /api/start|pause|stop` (`_brief` in `worklog/web/api.py`). Without `brief` the responses must stay unchanged. The brief answer also carries `now` (the server's wall clock), which the Android widget uses to stamp queued actions; the watch ignores it. Start sends `resume` (the last work block's type and project), so a start after a break continues the same project.
- **HTTPS:** the real watch refuses plain `http://`. `Logic.hasLogin` allows `http://` only for `127.0.0.1`/`localhost` (the mock, `garmin/tools/mock_server.py`, with the simulator's HTTPS check off).
- **Glance code:** everything the glance uses carries `(:glance)`. Unit-test helpers that are not tests carry `(:debug)`, because a `(:test)` function must take exactly one `Logger`.
- **Glance cache:** the last brief status is kept in `Application.Storage` key "glance" (written by `WorklogClient`). The glance shows it at once and marks it " ?" when older than 10 minutes.
- `monkeydo.bat` takes Windows flags (`/t`); run it from PowerShell.
- **Key press and release can reach two views:** the press that opens the action menu was also selecting its first item, and the tap on an item reopened the menu. `MainView.markNav()`/`settled()` drop selects within 500 ms of the menu opening or closing. Keep that guard when changing the menu flow.
- **Actions:** they send `expect_state`; a 409 shows "Changed elsewhere", re-fetches and never retries. The widget refreshes every 60 s while open, redraws on a 10 s tick, and a 30 s watchdog clears `busy`. `ClientDone` callbacks take a third argument (the code) and `Logic.actionLabel` takes the state. Error texts: "Needs https://", "Login required", "No phone link", "Timed out", "Server error".
- **Simulator:** saved settings (`%TEMP%\com.garmin.connectiq\GARMIN\APPS\SETTINGS\*.SET`) override `properties.xml` defaults. With *Use Device HTTPS Requirements* ticked, `http://` fails with -1001. The simulator never times out a request. Enter is Select; arrow keys don't move menus.
- Private methods can't be named after a Toybox symbol checked with `has` (e.g. `vibrate`): the compiler warns.
- **Login on the watch:** sideloaded apps don't appear in the Connect IQ phone app, so settings can't be edited there. Build with `-f "garmin/monkey.jungle;garmin/local.jungle"`; `local.jungle` (git-ignored, from `local.jungle.example`) replaces `resources/properties/` with the git-ignored `garmin/local/properties.xml` holding the login. Never commit either.
- **Another device:** one `<iq:product>` line in `manifest.xml`, plus a simulator check and a launcher icon at the device's size.
