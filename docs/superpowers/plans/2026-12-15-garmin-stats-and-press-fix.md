# Garmin today/week stats and press fix: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The widget always reacts to a press, and shows today worked vs expected, done-at and a week balance.

**Architecture:** The server's `brief()` gains three additive fields. All formatting lives in pure `Logic` helpers
(unit-tested); `MainView` splits its single `busy` flag into `fetching`/`acting`, uses two clients and seeds from
the glance cache; the glance draws a second line.

**Tech Stack:** FastAPI + pytest (server); Monkey C, Connect IQ SDK 9.3, FR965 (watch; built on the Windows PC).

**Spec:** `docs/superpowers/specs/2026-12-15-garmin-stats-and-press-fix-design.md`

## Global Constraints

- Existing brief keys keep name, type and meaning; only new keys are added. Responses without `brief` unchanged.
- Every function the glance calls carries `(:glance)`; test helpers that are not tests carry `(:debug)`.
- Actions keep sending `expect_state` (`Logic.withExpect`); 409 handling unchanged.
- The `settled()` 500 ms guard stays on every menu select.
- Watch text uses ASCII `-` for negative balances (font coverage of U+2212 is unknown).
- Public repo: no personal names, hosts or data in code, tests or docs.
- Build must end in `BUILD SUCCESSFUL` with no warnings (`-w`).

## Review Focus

1. Press while a status fetch is in flight and its reply is lost → menu opens at once; the 60 s refresh resumes after 30 s.
2. Status reply that started before an action arrives after the action's reply → ignored, the screen keeps the action result.
3. Weekend/holiday (`today_expected_h` 0) → "Today 1:10", no bar, no done-at, week line still shown.
4. Older server without the new keys (or a cache written by the old build) → today line without target, no bar, no week line, no crash.
5. Widget opened with no cache at all (fresh install) → "…" until the first reply; Select retries a failed first load as now.

Each has a test or a simulator step in the task that owns it (Tasks 1–4).

---

### Task 1: Server: three additive brief fields

**Files:**
- Modify: `worklog/status.py` (`brief()`)
- Modify: `tests/test_api.py` (`test_brief_status_stopped`, `test_brief_actions_and_resume`; new tests beside them)
- Modify: `garmin/tools/mock_server.py` (`brief()`), `docs/api.md` (brief section), `garmin/README.md` (payload line)

**Interfaces:**
- Produces: brief keys `today_expected_h: float`, `week_work_h: float` (live, 2 decimals), `week_due_h: float`
  (expected hours of the ISO week's days with `date <= today`, 2 decimals).

- [ ] **Step 1: Write the failing tests** (fixture clock is Tue 2026-10-20 09:00; weekdays expect 7 h)

```python
def test_brief_today_and_week_fields(client, app):
    r = client.get("/api/status?brief=1").json()
    assert (r["today_expected_h"], r["week_work_h"], r["week_due_h"]) == (7.0, 0.0, 14.0)
    client.post("/api/start?brief=1", json={"project": "acme"})
    app.state.clock = lambda: datetime(2026, 10, 20, 10, 30)
    r = client.get("/api/status?brief=1").json()
    assert (r["today_work_h"], r["week_work_h"]) == (1.5, 1.5)   # running block counts live

def test_brief_week_due_on_a_day_off(client):
    client.put("/api/days/2026-10-20", json={"expected_h": 0})   # use the existing day-override route
    r = client.get("/api/status?brief=1").json()
    assert (r["today_expected_h"], r["week_due_h"]) == (0.0, 7.0)
```

Update the two exact-shape assertions to include the three new keys (`set(r) == {..., "today_expected_h", "week_work_h", "week_due_h"}`; the stopped dict gains `"today_expected_h": 7.0, "week_work_h": 0.0, "week_due_h": 14.0`). Check the real day-override route name in `worklog/web/api.py` before writing the second test.

- [ ] **Step 2: Run, expect FAIL** — `uv run pytest -q tests/test_api.py -k brief` → KeyError / assertion on the new keys.

- [ ] **Step 3: Implement in `brief()`** using `_week(conn, now, today, holidays, live_min(...from week start))` as `build()` does; `today_expected_h` from that week's `days`; `week_due_h` = sum of `expected_h` of days with `date <= today`. Round to 2 decimals.

- [ ] **Step 4: Run** `uv run pytest -q` → all pass (golden `tests/golden/characterization.json` untouched: it pins the non-brief status).

- [ ] **Step 5: Mock + docs.** Mock returns `today_expected_h: 7.0`, `week_work_h` = 20 h + today's work, `week_due_h: 21.0`, and `/ctl?expected=0` sets today's expected to 0 (for Review Focus 3). Add the keys to `docs/api.md` and the README payload line.

- [ ] **Step 6: Commit** `feat(api): brief status carries today expected, week worked and week due hours`

### Task 2: Logic helpers for the new lines and the richer cache

**Files:**
- Modify: `garmin/source/Logic.mc`, `garmin/source/LogicTest.mc`

**Interfaces:**
- Consumes: Task 1 keys.
- Produces (all in module `Logic`; `adv` = seconds since the status was received, applied only while `state == "working"`):
  - `(:glance) hm(h) as String` — hours (any numeric) → `"4:38"`; negative → `"-0:30"`. Non-number → `"0:00"`.
  - `(:glance) liveH(st as Dictionary, key as String, adv as Number) as Float or Null` — `st[key]` + adv/3600 when working; null when missing.
  - `(:glance) todayLine(st, adv) as String` — `"Today 4:38 / 7:00"`; `"Today 4:38"` when expected missing or 0.
  - `(:glance) glanceToday(st, adv) as String` — compact `"Today 4:38/7:00"` / `"Today 4:38"`.
  - `todayFraction(st, adv) as Float or Null` — worked/expected clamped to 0..1; null when expected missing or 0.
  - `doneLine(st, adv, nowMin as Number) as String` — nowMin = minutes since local midnight. Working and below target: `"done ~17:42"`; working at/over: `"+0:20 over"`; break and below: `"2:22 left"`; otherwise `""`.
  - `weekBalance(st, adv) as Float or Null` — `week_work_h(live) - week_due_h`; null if either missing.
  - `weekLine(st, adv) as String` — `"Week 22:30 · -0:30"` / `"Week 22:30 · +1:30"`; `""` when weekBalance is null.
  - `cacheOf` additionally stores `x` today_expected_h, `w` week_work_h, `d` week_due_h, `y` type, `r` resume, `b` breaks (only when present and of the right type).
  - `(:glance) statusFromCache(c as Dictionary) as Dictionary` — brief-shaped dict (`state, elapsed_s, project, type, today_work_h, today_expected_h, week_work_h, week_due_h, resume, breaks`) from a cache entry, values as stored (the caller ages them).

- [ ] **Step 1: Write failing tests** in `LogicTest.mc`, one `(:test)` per helper:

```monkeyc
// st: working, today 4.633 h of 7, week 22.5 h, due 23 h
var st = {"state" => "working", "today_work_h" => 4.633, "today_expected_h" => 7.0, "week_work_h" => 22.5, "week_due_h" => 23.0};
check(logger, Logic.hm(4.633), "4:38") & check(logger, Logic.hm(-0.5), "-0:30") & check(logger, Logic.hm(null), "0:00")
check(logger, Logic.todayLine(st, 0), "Today 4:38 / 7:00")
check(logger, Logic.todayLine(st, 600), "Today 4:48 / 7:00")                       // advances while working
check(logger, Logic.todayLine({"state" => "break", "today_work_h" => 4.633, "today_expected_h" => 7.0}, 600), "Today 4:38 / 7:00")  // not on a break
check(logger, Logic.todayLine({"state" => "working", "today_work_h" => 1.166, "today_expected_h" => 0}, 0), "Today 1:10")
check(logger, Logic.todayLine({"state" => "stopped", "today_work_h" => 6.5}, 0), "Today 6:30")   // old server
check(logger, Logic.glanceToday(st, 0), "Today 4:38/7:00")
check(logger, Logic.doneLine(st, 0, 15 * 60 + 20), "done ~17:42")
check(logger, Logic.doneLine({"state" => "working", "today_work_h" => 7.333, "today_expected_h" => 7.0}, 0, 600), "+0:20 over")
check(logger, Logic.doneLine({"state" => "break", "today_work_h" => 4.633, "today_expected_h" => 7.0}, 0, 600), "2:22 left")
check(logger, Logic.doneLine({"state" => "stopped", "today_work_h" => 4.633, "today_expected_h" => 7.0}, 0, 600), "")
check(logger, Logic.doneLine({"state" => "working", "today_work_h" => 1.0, "today_expected_h" => 0}, 0, 600), "")
check(logger, Logic.weekLine(st, 0), "Week 22:30 · -0:30")
check(logger, Logic.weekLine({"state" => "stopped", "week_work_h" => 24.5, "week_due_h" => 23.0}, 0), "Week 24:30 · +1:30")
check(logger, Logic.weekLine({"state" => "stopped"}, 0), "")
// todayFraction: 0.66 ±0.01 for st; 1.0 when over; null when expected 0
// cache round trip: statusFromCache(cacheOf(full brief, 100)) has the same state/resume/breaks/today/week values;
// statusFromCache of an old entry {"s","t","e","p","h"} gives null for the new keys and no crash.
```

- [ ] **Step 2: Build tests on Windows, expect compile errors** (functions missing): `monkeyc ... --unit-test` (README).
- [ ] **Step 3: Implement the helpers** in `Logic.mc`. done-at wraps past midnight (`% 1440`).
- [ ] **Step 4: Build + run tests** → `PASSED` with the new count, no warnings.
- [ ] **Step 5: Commit** `feat(garmin): helpers for today, done-at and week lines; cache keeps the full brief`

### Task 3: Presses never get lost

**Files:**
- Modify: `garmin/source/MainView.mc`, `garmin/source/MainDelegate.mc`, `garmin/source/ActionMenuDelegate.mc`

**Interfaces:**
- Consumes: `Logic.statusFromCache`, `Logic.cacheAge`, `Logic.cacheStale`.
- Produces on `MainView`: `var fetching as Boolean`, `var acting as Boolean` (replace `busy`); `function notifyBusy() as Void`
  (message `"Sending…"`, one short buzz, redraw). Delegates read `acting`, never `fetching`.

- [ ] **Step 1: Split state.** `busy` → `fetching` + `acting`, each with its own 30 s watchdog. Fetch watchdog: clear `fetching` quietly. Action watchdog: current behaviour ("Timed out", one quiet refresh, keep message).
- [ ] **Step 2: Two clients.** `_statusClient` and `_actionClient` (`WorklogClient` holds one callback; one shared client lets an action steal a fetch's reply).
- [ ] **Step 3: Sequence guard.** `_seq` increments in `act()`; `refresh()` stores `_fetchSeq = _seq`; `onStatus` drops the reply when `_fetchSeq != _seq` (it started before the last action). Still clear `fetching`.
- [ ] **Step 4: Seed from cache** in `initialize`: if `Storage["glance"]` is a Dictionary → `status = Logic.statusFromCache(c)`, `receivedAt = System.getTimer() - age*1000` (age from `Logic.cacheAge`, 0 when null), `message = "Updating…"` until the first reply.
- [ ] **Step 5: Delegates.** `MainDelegate.onSelect`: `acting` → `notifyBusy()`; not settled → ignore; `status == null` → `refresh(false)` (no cache and first load failed); else open the menu. `act()`: `acting` → `notifyBusy()`. `onShow`: refresh unless `fetching || acting`. A 60 s tick refreshes only when `!fetching && !acting`.
- [ ] **Step 6: Simulator check** with the mock (`--delay 40`): open widget, `/ctl?fail=slow`, wait for a tick refresh, press Select → menu opens; pick Pause → POST reaches the mock (mock log); after 30 s the tick refresh resumes. Press Select during the POST → "Sending…" + buzz. Fresh install (delete the app's storage in the simulator) → "…" then state.
- [ ] **Step 7: Commit** `fix(garmin): status fetches no longer swallow presses; widget opens on the last known state`

### Task 4: Layout: today, done-at, week; glance second line

**Files:**
- Modify: `garmin/source/MainView.mc` (`onUpdate`), `garmin/source/GlanceView.mc`

**Interfaces:**
- Consumes: Task 2 helpers; `adv = (System.getTimer() - receivedAt) / 1000`; `nowMin` from `System.getClockTime()`.

- [ ] **Step 1: Widget `onUpdate`** per the spec layout (y fractions .18 / .38 / .57 / .65 / .74 / .83 / .91): header `"Working · acme"` (state colour), big block clock (`FONT_NUMBER_HOT`; stopped: today's total `hm`), `todayLine`, bar (~60 % width, 4 px, only when `todayFraction` non-null), `doneLine`, `weekLine` (green when `weekBalance >= 0`, orange otherwise), message. Redraw-on-minute logic (`shownMinutes`) unchanged.
- [ ] **Step 2: Glance**: if `dc.getHeight()` fits two `FONT_TINY` lines (`2 * dc.getFontHeight(FONT_TINY) <= dc.getHeight()`), draw `glanceLine` + `glanceToday`; else one line as now. Cached path uses `statusFromCache` + age.
- [ ] **Step 3: Simulator check, each state** via `/ctl?state=working|break|stopped` and `/ctl?expected=0`: nothing clipped by the round edge; if the week line collides with the message, drop the week line (spec priority) and note it in the commit.
- [ ] **Step 4: Release build** (`-r`), no warnings. Sideload; on the watch, open the widget and press Select at once.
- [ ] **Step 5: Docs**: `docs/claude-reference/garmin.md` (busy split, two clients, seq guard, cache seed, new keys), `garmin/README.md` (layout description).
- [ ] **Step 6: Commit** `feat(garmin): today vs expected, done-at and week balance on the widget; two-line glance`
