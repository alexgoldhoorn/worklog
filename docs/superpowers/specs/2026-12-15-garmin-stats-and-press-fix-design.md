# Garmin widget: today + week stats, and presses that never get lost

Date: 2026-12-15. Size: small change (watch + one additive server change).

## Why

1. **Bug.** On 2026-12-15 at 20:02 the user pressed Select on the open widget. The screen showed the current
   state, the menu never opened, and no POST reached the server (proxy log: two status GETs, then nothing; the user
   paused from the phone at 20:03:37). Root cause: `MainDelegate.onSelect` returns silently while `busy`
   (`MainDelegate.mc:14`), and `busy` is also set by every *status* fetch: the one on open and the quiet one
   every 60 s (`MainView.refresh`). A quiet refresh shows nothing on screen, and if the phone loses the reply,
   presses are dropped for up to 30 s (watchdog). From the description (state visible, no menu) tthe user
   open-time or 60 s status fetch was in flight.
2. **Feature.** The user wants today's worked time always visible, and the week if it fits ("at least today stats,
   if fits week"). Today's total is in the brief payload but only drawn when stopped.

## Goals / non-goals / anti-goals

- Goal: a press on the widget always does something visible within a second.
- Goal: one screen shows the current block, today worked vs expected, and the week.
- Non-goal: background updates or push (still fetch-on-show + 60 s while open; battery).
- Non-goal: changing the Pause break-type picker (kept as built in `a519ff5`).
- Anti-goal: an action sent against a state the server no longer has. `expect_state` + 409 already guard this;
  the change must keep sending it.
- Anti-goal: changing the shape of existing brief keys (the Android widget reads them too). New keys only.

## Approaches (A was picked)

- **A. One screen: today + a week line.** Server adds three brief fields. Everything at a glance; tight on tthe user
  round screen, the week line is the first thing dropped if it doesn't fit. **Chosen.**
- B. Today on the main screen, week on a second page (swipe). Roomier, but the week costs a swipe and a second
  view to maintain.
- C. Today's total only, no server change. Smallest, but no target, no done-at, no week.

## Design

### Server (`worklog/status.py` `brief()`), additive

- `today_expected_h`: today's expected hours (same source as the full status' `today.expected_h`).
- `week_work_h`: ISO week worked hours, live (`week.worked_h_live`).
- `week_due_h`: expected hours of the week's days up to and including today. **Design call:** balance is shown
  against "due so far", not the full week, so mid-week it reads as "if I stopped now" rather than −15 h on
  Wednesday. Full-week expected stays out (not needed on the watch).
- Tests in `tests/test_api.py` next to the brief tests; the existing "status without brief unchanged" golden
  stays green. Mock server (`garmin/tools/mock_server.py`) emits the three fields.

### Widget layout (FR965, 454 px round)

```
 .18  Working · acme            FONT_SMALL, state colour
 .38      1:12                  FONT_NUMBER_HOT, current block
 .57  Today 4:38 / 7:00         FONT_MEDIUM
 .65  ▓▓▓▓▓▓▓▓░░░░░             thin bar, ~60 % width, today / expected
 .74  done ~17:42               FONT_SMALL (working); "2:22 left" on a break
 .83  Week 22:30 · −0:30        FONT_SMALL, balance = week_work − week_due, green ≥ 0, orange < 0
 .91  message                   FONT_XTINY
```

- Stopped: no big clock; `.38` shows today's total, `.57` drops to `/ 7:00`, no done-at.
- Expected 0 (weekend/holiday): no bar, no done-at, "Today 1:10".
- Today and week totals advance locally while working, like `elapsed_s` does.
- Done-at = now + (expected − today) while working and below target; at or past target: "+0:20 over".
- If the week line does not fit in the simulator, it is dropped (the priority: today first).
- Missing new fields (older server) → today line without target, no bar/done-at/week.

### Glance

Two lines if the FR965 glance has room (checked with `dc.getHeight()` in the simulator):
`Working 1:12` / `Today 4:38/7:00`. Otherwise one line as now. The cache (`Logic.cacheOf`) stores the new
fields so the cached glance shows them at once.

### The press fix

- **Status fetches never block Select.** Split `busy` into `fetching` (status) and `acting` (start/pause/stop).
  Only `acting` blocks; then the press shows "Sending…" and buzzes once instead of doing nothing.
- **Two client instances** (status and action): `WorklogClient` holds one callback, so today an action sent
  while a status fetch is in flight would overwrite it and the replies would cross.
- **A status reply never overwrites a newer action result:** each fetch carries a sequence number; a status
  reply that started before the last action is dropped.
- **Start from the last known state:** `MainView` seeds `status` from the glance cache (marked stale with a
  " ?" message) so Select opens the menu at once instead of waiting for the phone. The cache gains `resume`
  and `breaks` so Start and the Pause picker work from it; `expect_state` makes a stale state safe (409 →
  "Changed elsewhere", as today).
- The 500 ms `settled()` guard stays (it fixes the press/release double-fire).

## Testing

- Server: pytest (TDD) for the three fields, including a holiday, a weekend and a running block.
- Watch: `LogicTest.mc` unit tests for the pure helpers (done-at, balance text, today line, cache round trip).
  The user builds and runs them on Windows (`--unit-test`), then the simulator with the mock: layout at each state,
  and a press while the mock's `/ctl?fail=slow` holds a status fetch (must open the menu).
- On the watch: sideload, press Select right after opening.

## Left to the builder

Exact y positions and fonts after seeing the simulator; wording of "Sending…"/"over"; whether the bar is an arc
or a line.
