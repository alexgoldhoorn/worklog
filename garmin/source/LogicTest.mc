import Toybox.Lang;
import Toybox.Test;

// Unit tests for Logic. Compiled only with --unit-test; run with `monkeydo <prg> <device> -t`.

(:debug)
function check(logger as Logger, got, want) as Boolean {
    var ok = (got == null && want == null) || (got != null && got.equals(want));
    if (!ok) {
        logger.error("got '" + got + "', want '" + want + "'");
    }
    return ok;
}

(:test)
function testFormatElapsed(logger as Logger) as Boolean {
    return check(logger, Logic.formatElapsed(null), "")
        & check(logger, Logic.formatElapsed(5), "0:00")
        & check(logger, Logic.formatElapsed(8040), "2:14")
        & check(logger, Logic.formatElapsed(108000), "30:00");
}

(:test)
function testStateLabel(logger as Logger) as Boolean {
    return check(logger, Logic.stateLabel("working"), "Working")
        & check(logger, Logic.stateLabel("break"), "On break")
        & check(logger, Logic.stateLabel("stopped"), "Stopped")
        & check(logger, Logic.stateLabel("odd"), "Stopped");
}

(:test)
function testGlanceLine(logger as Logger) as Boolean {
    return check(logger, Logic.glanceLine({"state" => "working", "elapsed_s" => 8040, "project" => "acme"}), "Working 2:14 · acme")
        & check(logger, Logic.glanceLine({"state" => "working", "elapsed_s" => 8040, "project" => null}), "Working 2:14")
        & check(logger, Logic.glanceLine({"state" => "break", "elapsed_s" => 720, "project" => null}), "On break 0:12")
        & check(logger, Logic.glanceLine({"state" => "stopped", "elapsed_s" => null, "today_work_h" => 6.5}), "Stopped · 6.5 h")
        & check(logger, Logic.glanceLine({"state" => "stopped", "elapsed_s" => null, "today_work_h" => 0}), "Stopped · 0.0 h")
        & check(logger, Logic.glanceLine({"state" => "stopped", "elapsed_s" => null}), "Stopped")
        & check(logger, Logic.glanceLine(Logic.without({"state" => "stopped", "today_work_h" => 6.5}, "today_work_h")), "Stopped")
        & check(logger, Logic.glanceLine(Logic.without({"state" => "working", "elapsed_s" => 8040, "project" => "acme", "today_work_h" => 6.5}, "today_work_h")), "Working 2:14 · acme")
        & check(logger, Logic.cachedLine(Logic.without({"s" => "stopped", "t" => 1000, "h" => 6.5}, "h"), 9000, false), "Stopped ?");
}

(:test)
function testSettledAt(logger as Logger) as Boolean {
    // System.getTimer() counts ms since boot and goes negative after about 24.8 days
    return check(logger, Logic.settledAt(1000, null), true)
        & check(logger, Logic.settledAt(-2000000000, null), true)
        & check(logger, Logic.settledAt(1000, 800), false)
        & check(logger, Logic.settledAt(1300, 800), false)
        & check(logger, Logic.settledAt(1301, 800), true)
        & check(logger, Logic.settledAt(-1999999700, -2000000000), false)
        & check(logger, Logic.settledAt(-1999999000, -2000000000), true)
        & check(logger, Logic.settledAt(-2147483000, 2147483000), true)  // across the roll-over
        & check(logger, Logic.settledAt(500, 1000), true);  // clock behind the mark: don't block
}

(:test)
function testLocalDay(logger as Logger) as Boolean {
    return check(logger, Logic.localDay(86399, 0), 0)
        & check(logger, Logic.localDay(86400, 0), 1)
        & check(logger, Logic.localDay(82799, 3600), 0)
        & check(logger, Logic.localDay(82800, 3600), 1)
        & check(logger, Logic.localDay(90000, -7200), 0);
}

(:test)
function testCacheForToday(logger as Logger) as Boolean {
    // stored at 23:53:20 UTC; the day figures belong to that day only
    var c = Logic.cacheOf({"state" => "stopped", "elapsed_s" => null, "today_work_h" => 6.5,
        "today_expected_h" => 7.0, "week_work_h" => 22.5, "week_due_h" => 23.0,
        "resume" => {"type" => "dev"}}, 86000);
    var same = Logic.cacheForToday(c, 86300, 0);
    var next = Logic.cacheForToday(c, 86500, 0);
    // UTC+0:05: stored 23:58:20 local, now 00:01:40 local, still the same UTC day
    var nextLocal = Logic.cacheForToday(c, 86200, 300);
    var noTime = Logic.cacheForToday({"s" => "stopped", "h" => 6.5}, 86300, 0);
    var back = Logic.cacheForToday(c, 85000, 0);  // clock went backwards
    var st = Logic.statusFromCache(next);
    return check(logger, same["h"], 6.5) & check(logger, same["w"], 22.5)
        & check(logger, next["h"], null) & check(logger, next["x"], null)
        & check(logger, next["w"], null) & check(logger, next["d"], null)
        & check(logger, next["s"], "stopped") & check(logger, next["t"], 86000)
        & check(logger, (next["r"] as Dictionary)["type"], "dev")
        & check(logger, nextLocal["h"], null)
        & check(logger, noTime["h"], null) & check(logger, back["h"], null)
        & check(logger, c["h"], 6.5)  // the stored entry is not changed
        & check(logger, Logic.cachedLine(next, 86500, false), "Stopped")
        & check(logger, Logic.todayLine(st, 0), "") & check(logger, Logic.glanceToday(st, 0), "")
        & check(logger, Logic.todayFraction(st, 0), null) & check(logger, Logic.doneLine(st, 0, 5), "")
        & check(logger, Logic.weekLine(st, 0), "");
}

(:test)
function testErrorText(logger as Logger) as Boolean {
    return check(logger, Logic.errorText(-1001, null), "Needs https://")
        & check(logger, Logic.errorText(-104, null), "No phone link")
        & check(logger, Logic.errorText(-2, null), "No phone link")
        & check(logger, Logic.errorText(-300, null), "Timed out")
        & check(logger, Logic.errorText(401, {"error" => "login required"}), "Login required")
        & check(logger, Logic.errorText(409, {"error" => "state changed", "state" => "break"}), "Changed elsewhere")
        & check(logger, Logic.errorText(409, {"error" => "nope"}), "nope")
        & check(logger, Logic.errorText(400, {"error" => "0123456789012345678901234567890123456789XYZ"}),
            "0123456789012345678901234567890123456789")
        & check(logger, Logic.errorText(404, "not json"), "Error 404")
        & check(logger, Logic.errorText(500, {"error" => "boom"}), "Server error")
        & check(logger, Logic.errorText(503, null), "Server error")
        & check(logger, Logic.errorText(-400, null), "Error -400");
}

(:test)
function testConflictAndLoginProblem(logger as Logger) as Boolean {
    return check(logger, Logic.isConflict(409, {"error" => "state changed"}), true)
        & check(logger, Logic.isConflict(409, {"error" => "x"}), false)
        & check(logger, Logic.isConflict(500, {"error" => "state changed"}), false)
        & check(logger, Logic.loginProblem("https://x", "a", "b"), null)
        & check(logger, Logic.loginProblem("http://127.0.0.1:8503", "a", "b"), null)
        & check(logger, Logic.loginProblem("http://x", "a", "b"), "Needs https://")
        & check(logger, Logic.loginProblem("x.example", "a", "b"), "Needs https://")
        & check(logger, Logic.loginProblem("", "a", "b"), "No login")
        & check(logger, Logic.loginProblem("https://x", "", "b"), "No login")
        & check(logger, Logic.loginProblem("https://x", "a", null), "No login");
}

(:test)
function testWithExpect(logger as Logger) as Boolean {
    var base = {"type" => "dev"};
    var a = Logic.withExpect(base, "break");
    var b = Logic.withExpect(null, "working");
    return check(logger, a["expect_state"], "break") & check(logger, a["type"], "dev")
        & check(logger, base.hasKey("expect_state"), false)
        & check(logger, b.size(), 1) & check(logger, b["expect_state"], "working")
        & check(logger, Logic.withExpect({}, null).size(), 0);
}

(:test)
function testGlanceCache(logger as Logger) as Boolean {
    var c = Logic.cacheOf({"state" => "working", "elapsed_s" => 8040, "project" => "acme",
        "today_work_h" => 3.5, "resume" => {"type" => "dev"}, "breaks" => ["eat"]}, 1000);
    var stopped = Logic.cacheOf({"state" => "stopped", "elapsed_s" => null, "project" => null, "today_work_h" => 6.5}, 1000);
    return check(logger, c.size(), 7)
        & check(logger, Logic.cachedLine(c, 1000, false), "Working 2:14 · acme")
        & check(logger, Logic.cachedLine(c, 1120, false), "Working 2:16 · acme")
        & check(logger, Logic.cachedLine(c, 1120, true), "Working 2:16 ?")
        & check(logger, Logic.cachedLine(c, 1601, false), "Working 2:24 ?")
        & check(logger, Logic.cachedLine(c, 900, false), "Working 2:14 ?")
        & check(logger, Logic.cachedLine(stopped, 1050, false), "Stopped · 6.5 h")
        & check(logger, Logic.cachedLine(stopped, 9000, false), "Stopped · 6.5 h ?");
}

(:test)
function testCacheStale(logger as Logger) as Boolean {
    return check(logger, Logic.cacheStale(1599, 1000), false)
        & check(logger, Logic.cacheStale(1600, 1000), false)
        & check(logger, Logic.cacheStale(1601, 1000), true)
        & check(logger, Logic.cacheStale(1000, 1000), false)
        & check(logger, Logic.cacheStale(1000, null), true)
        & check(logger, Logic.cacheStale(1000, 0), true)
        & check(logger, Logic.cacheStale(900, 1000), true)
        & check(logger, Logic.cacheAge(1234, 1000), 234)
        & check(logger, Logic.cacheAge(900, 1000), null)
        & check(logger, Logic.cacheAge(1000, 0), null);
}

(:test)
function testCachedLineNoTime(logger as Logger) as Boolean {
    // A cache without a usable time is marked stale and its elapsed time is not advanced.
    var c = {"s" => "working", "e" => 60, "p" => "acme", "t" => 0};
    var missing = {"s" => "break", "e" => 720};
    return check(logger, Logic.cachedLine(c, 1700000000, false), "Working 0:01 ?")
        & check(logger, Logic.cachedLine(missing, 1700000000, false), "On break 0:12 ?");
}

(:test)
function testBaseUrl(logger as Logger) as Boolean {
    return check(logger, Logic.baseUrl(" https://x/ "), "https://x")
        & check(logger, Logic.baseUrl("https://x//"), "https://x")
        & check(logger, Logic.baseUrl("https://x"), "https://x")
        & check(logger, Logic.baseUrl(null), "");
}

(:test)
function testHasLogin(logger as Logger) as Boolean {
    return check(logger, Logic.hasLogin("https://x", "a", "b"), true)
        & check(logger, Logic.hasLogin("https://x/ ", "a", "b"), true)
        & check(logger, Logic.hasLogin("http://x", "a", "b"), false)
        & check(logger, Logic.hasLogin("x", "a", "b"), false)
        & check(logger, Logic.hasLogin("https://x", "", "b"), false)
        & check(logger, Logic.hasLogin("https://x", "a", ""), false)
        & check(logger, Logic.hasLogin("https://x", null, "b"), false)
        & check(logger, Logic.hasLogin("", "a", "b"), false)
        & check(logger, Logic.hasLogin("http://127.0.0.1:8503", "a", "b"), true);
}

(:test)
function testBasicAuth(logger as Logger) as Boolean {
    return check(logger, Logic.basicAuth("sam", "s3cret:x"), "Basic c2FtOnMzY3JldDp4");
}

(:test)
function testStartBody(logger as Logger) as Boolean {
    var empty = Logic.startBody({"resume" => null});
    var full = Logic.startBody({"resume" => {"type" => "dev", "project" => "acme"}});
    var noProject = Logic.startBody({"resume" => {"type" => "dev", "project" => null}});
    return check(logger, empty.size(), 0)
        & check(logger, Logic.startBody(null).size(), 0)
        & check(logger, full.size(), 2) & check(logger, full["type"], "dev") & check(logger, full["project"], "acme")
        & check(logger, noProject.size(), 1) & check(logger, noProject.hasKey("project"), false);
}

(:test)
function testActionsFor(logger as Logger) as Boolean {
    var w = Logic.actionsFor("working");
    var b = Logic.actionsFor("break");
    var s = Logic.actionsFor("stopped");
    return check(logger, w.size(), 2) & check(logger, w[0] == :pause && w[1] == :stop, true)
        & check(logger, b.size(), 2) & check(logger, b[0] == :start && b[1] == :stop, true)
        & check(logger, s.size(), 1) & check(logger, s[0] == :start, true);
}

(:test)
function testBreakChoices(logger as Logger) as Boolean {
    var none = Logic.breakChoices({"breaks" => null});
    var some = Logic.breakChoices({"breaks" => ["eat", "walk", 3, "", "run", "a", "b", "c", "d"]});
    return check(logger, Logic.breakChoices(null).size(), 1) & check(logger, none[0], "eat")
        & check(logger, some.size(), 6) & check(logger, some[1], "walk") & check(logger, some[2], "run")
        & check(logger, Logic.pauseBody("walk")["type"], "walk");
}

(:test)
function testActionLabel(logger as Logger) as Boolean {
    return check(logger, Logic.actionLabel(:start, "break"), "Resume")
        & check(logger, Logic.actionLabel(:start, "stopped"), "Start")
        & check(logger, Logic.actionLabel(:start, null), "Start")
        & check(logger, Logic.actionLabel(:pause, "working"), "Pause")
        & check(logger, Logic.actionLabel(:stop, "break"), "Stop");
}

(:debug)
function testSt() as Dictionary {
    // working, today 4:38 of 7:00, week 22:30 against 23:00 due
    return {"state" => "working", "today_work_h" => 4.633, "today_expected_h" => 7.0,
        "week_work_h" => 22.5, "week_due_h" => 23.0};
}

(:test)
function testHm(logger as Logger) as Boolean {
    return check(logger, Logic.hm(4.633), "4:38")
        & check(logger, Logic.hm(7), "7:00")
        & check(logger, Logic.hm(-0.5), "-0:30")
        & check(logger, Logic.hm(0.001), "0:00")
        & check(logger, Logic.hm(-0.001), "0:00")
        & check(logger, Logic.hm(null), "0:00")
        & check(logger, Logic.hm("x"), "0:00");
}

(:test)
function testTodayLine(logger as Logger) as Boolean {
    var brk = {"state" => "break", "today_work_h" => 4.633, "today_expected_h" => 7.0};
    return check(logger, Logic.todayLine(testSt(), 0), "Today 4:38 / 7:00")
        & check(logger, Logic.todayLine(testSt(), 600), "Today 4:48 / 7:00")
        & check(logger, Logic.todayLine(brk, 600), "Today 4:38 / 7:00")
        & check(logger, Logic.todayLine({"state" => "working", "today_work_h" => 1.166, "today_expected_h" => 0}, 0), "Today 1:10")
        & check(logger, Logic.todayLine({"state" => "stopped", "today_work_h" => 6.5}, 0), "Today 6:30")
        & check(logger, Logic.todayLine({"state" => "working", "today_expected_h" => 7.0}, 0), "")
        & check(logger, Logic.glanceToday(testSt(), 0), "D 4:38/7:00")
        & check(logger, Logic.glanceToday({"state" => "stopped", "today_work_h" => 6.5}, 0), "D 6:30");
}

(:test)
function testTodayFraction(logger as Logger) as Boolean {
    var f = Logic.todayFraction(testSt(), 0);
    return check(logger, f != null && f > 0.65 && f < 0.67, true)
        & check(logger, Logic.todayFraction({"state" => "working", "today_work_h" => 8.0, "today_expected_h" => 7.0}, 0), 1.0)
        & check(logger, Logic.todayFraction({"state" => "working", "today_work_h" => 1.0, "today_expected_h" => 0}, 0), null)
        & check(logger, Logic.todayFraction({"state" => "stopped", "today_work_h" => 1.0}, 0), null);
}

(:test)
function testDoneLine(logger as Logger) as Boolean {
    return check(logger, Logic.doneLine(testSt(), 0, 15 * 60 + 20), "done ~17:42")
        & check(logger, Logic.doneLine(testSt(), 0, 23 * 60), "done ~1:22")
        & check(logger, Logic.doneLine({"state" => "working", "today_work_h" => 7.333, "today_expected_h" => 7.0}, 0, 600), "+0:20 over")
        & check(logger, Logic.doneLine({"state" => "break", "today_work_h" => 4.633, "today_expected_h" => 7.0}, 0, 600), "2:22 left")
        & check(logger, Logic.doneLine({"state" => "break", "today_work_h" => 7.5, "today_expected_h" => 7.0}, 0, 600), "")
        & check(logger, Logic.doneLine({"state" => "stopped", "today_work_h" => 4.633, "today_expected_h" => 7.0}, 0, 600), "")
        & check(logger, Logic.doneLine({"state" => "working", "today_work_h" => 1.0, "today_expected_h" => 0}, 0, 600), "")
        & check(logger, Logic.doneLine({"state" => "working", "today_work_h" => 1.0}, 0, 600), "");
}

(:test)
function testWeekLine(logger as Logger) as Boolean {
    var b = Logic.weekBalance(testSt(), 0);
    return check(logger, Logic.weekLine(testSt(), 0), "W 22:30 · -0:30")
        & check(logger, Logic.weekLine(testSt(), 3600), "W 23:30 · +0:30")
        & check(logger, Logic.weekLine({"state" => "stopped", "week_work_h" => 24.5, "week_due_h" => 23.0}, 0), "W 24:30 · +1:30")
        & check(logger, Logic.weekLine({"state" => "stopped", "week_work_h" => 23.0, "week_due_h" => 23.0}, 0), "W 23:00 · +0:00")
        & check(logger, Logic.weekLine({"state" => "stopped"}, 0), "")
        & check(logger, b != null && b < -0.49 && b > -0.51, true)
        & check(logger, Logic.weekBalance({"state" => "stopped", "week_work_h" => 1.0}, 0), null);
}

(:test)
function testStatusFromCache(logger as Logger) as Boolean {
    var full = {"state" => "working", "elapsed_s" => 60, "project" => "acme", "type" => "dev",
        "today_work_h" => 4.633, "today_expected_h" => 7.0, "week_work_h" => 22.5, "week_due_h" => 23.0,
        "resume" => {"type" => "dev", "project" => "acme"}, "breaks" => ["eat", "walk"]};
    var st = Logic.statusFromCache(Logic.cacheOf(full, 100));
    var old = Logic.statusFromCache({"s" => "stopped", "t" => 100, "h" => 6.5});
    return check(logger, st["state"], "working") & check(logger, st["elapsed_s"], 60)
        & check(logger, st["type"], "dev") & check(logger, st["project"], "acme")
        & check(logger, Logic.todayLine(st, 0), "Today 4:38 / 7:00")
        & check(logger, Logic.weekLine(st, 0), "W 22:30 · -0:30")
        & check(logger, Logic.startBody(st)["project"], "acme")
        & check(logger, Logic.breakChoices(st).size(), 2)
        & check(logger, old["state"], "stopped") & check(logger, old["today_expected_h"], null)
        & check(logger, old["resume"], null)
        & check(logger, Logic.todayLine(old, 0), "Today 6:30") & check(logger, Logic.weekLine(old, 0), "");
}
