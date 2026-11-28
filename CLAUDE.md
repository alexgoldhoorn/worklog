# worklog

A self-hosted work/break timer with reports and an optional day planner. Three front ends on one server:

- `worklog/`: the FastAPI server: JSON API (`worklog/web/api.py`) and web UI (`worklog/web/templates`, `static/`)
- `qt/`: a Qt Quick client for desktop (Windows, Linux) and Android, on the same JSON API
- `garmin/`: a Garmin Connect IQ widget

The Day/Week planner lives in `day/` and `balance/`; its host jobs are in `balance/jobs/`. Configuration: `docs/configuration.md`; API endpoints: `docs/api.md`; optional host modules: `docs/host-integration.md`.

## Hard rules

- **Public repo:** never commit personal names, hosts, IPs, emails, paths or data. Personal values belong in config (env vars, `DAY_RULES`); tests use the example household in `day/rules.example.json`. The pre-commit hook (`scripts/git-hooks/install.sh`) enforces a private deny list. Never `--no-verify`.
- **Live main checkout:** host jobs may import the main checkout on every run, so develop in a git worktree and keep the main checkout on `main`. `core.hooksPath` is shared by all worktrees: don't run `install.sh` from a worktree.
- **Auth:** HTTP Basic on everything except `/healthz` (realm `worklog`); unauthenticated: `401 {"error": "login required"}`.
- **Store:** schema version 8 (history in `docs/claude-reference/server.md`). Block writes, imports and the `at` check run under `_LOCK`.
- **One contract, three clients:** the web UI (`static/app.js`, `static/pomodoro.js`) is the reference for client behaviour. The Qt app mirrors it, so an API or web change usually needs the same change in `qt/`. The garmin brief API (`?brief=1`) must not change shape, and responses without `brief` must stay unchanged.
- Never commit `garmin/local.jungle`, `garmin/local/`, `.env` files, databases or data exports.

## Server

Run, test and Docker commands are in `README.md`. The app is created by `factory()`; there is no module-level `app`.

- Errors are always `{"error": "..."}` with a 4xx; an unexpected exception is 500 `{"error": "internal error"}`.
- Timer routes `/api/start|pause|stop` take `expect_state` (409 on mismatch), `request_id` (idempotent replay) and `at` (backdating). Elapsed time is true elapsed time across DST (`worklog/tzutil.py`).
- **Read `docs/claude-reference/server.md`** before changing timer routes, blocks, clients/break types, limits or the schema (DST folds, `cut`/merge, import, security headers).
- **Read `docs/claude-reference/web.md`** before changing web scripts or pages: `static/core.js` (`window.wl`) is the only fetch wrapper and server clock; no literal currency symbol (use `wl.currency()`); offline queue `wl.queue.act()`; `/sw.js`; navigation layout (shared with Qt).

## Qt app (`qt/`)

Qt 6.12 (system Qt 6.10 on Linux works), CMake; Android needs SDK, NDK 27, `android_openssl`, JDK 21. Build directory outside the source tree:

```sh
cmake -S qt -B <builddir> -DCMAKE_PREFIX_PATH=$QT/<desktop kit>
cmake --build <builddir> -j8
cmake --build <builddir> --target all_qmllint   # must print no warnings
# tests (against the real server on a throwaway DB):
cmake -S qt -B <builddir> -G Ninja -DCMAKE_PREFIX_PATH=$QT/<desktop kit> -DWORKLOG_TESTS=ON
cmake --build <builddir> --target tst_worklog && python qt/tests/run_tests.py <builddir>
```

- Register a new QML/C++ file once, in `qt/CMakeLists.txt` (`WL_QML_FILES`/`WL_SOURCES`); every `tst_*.qml` is picked up automatically. `tst_pages.qml` fails on any QML warning.
- `Api.qml` is the singleton for requests, settings, server clock (`Api.now()`/`Api.today()`, never `new Date()`), shared `Api.status`, palette and formatting. Never a literal "€" (`Api.currency`/`fmtEur()`); never hard-code a break type (`defaultBreak()`).
- No raw `Button`/`ToolButton`/`Dialog`/`Switch` (a test enforces it): use `AppButton`, `AppIconButton`, `AppRoundButton`, `ActionButton`, `AppDialog`, `AppSwitch`; every time input is a `TimeField`.
- Navigation names, order and icons match the web's `templates/base.html`; change both. Several Qt pages mirror web panes (Week, Day/Planner, Reports): change both.
- QML traps: don't name properties `state`, `scale`, `data`, `top`, `window`, or `on` + capital; use `RegularExpressionValidator` + `Api.parseNum()` for numbers; delegates use `pragma ComponentBehavior: Bound`.
- **Read `docs/claude-reference/qt.md`** before building releases (Windows/Linux/APK), changing a Qt file (full file-by-file layout table), the offline queue, refresh logic, tests or screenshot harness; it also has the full QML pitfalls list.
- **Read `docs/claude-reference/qt-android.md`** before Android work (widget/tile/notification, biometric unlock, Pomodoro alarm, local network permission, Back key, keyboard, edge to edge) and for what is still missing compared with the web.

## Garmin widget (`garmin/`)

Connect IQ widget for the Forerunner 965 (Monkey C); commands in `garmin/README.md`. It uses only `?brief=1` on `GET /api/status` and `POST /api/start|pause|stop`. **Read `docs/claude-reference/garmin.md`** before changing it (HTTPS rule, glance code annotations, key-press guard, simulator quirks, login on the watch).

## Git

- Conventional commits (`feat:`, `fix:`, `docs:`, `chore:`).
- `qt/` and `garmin/` are not imported by the server.
