import Toybox.Lang;
import Toybox.StringUtil;

//! Pure helpers: formatting, error text, auth and request bodies. No I/O, so it is unit-tested.
(:glance)
module Logic {

    //! Seconds as h:mm. null (stopped) gives "".
    (:glance)
    function formatElapsed(s as Number or Null) as String {
        if (s == null) {
            return "";
        }
        var m = s.toNumber() / 60;
        if (m < 0) {
            m = 0;
        }
        return (m / 60).format("%d") + ":" + (m % 60).format("%02d");
    }

    (:glance)
    function stateLabel(state as String or Null) as String {
        if ("working".equals(state)) {
            return "Working";
        }
        if ("break".equals(state)) {
            return "On break";
        }
        return "Stopped";
    }

    //! One line for the glance: "Working 2:14 · acme", "Break 0:12", "Stopped · 6.5 h".
    (:glance)
    function glanceLine(st as Dictionary) as String {
        var state = st["state"] as String or Null;
        var label = stateLabel(state);
        if ("working".equals(state) || "break".equals(state)) {
            var line = label + " " + formatElapsed(st["elapsed_s"] as Number or Null);
            var project = st["project"];
            if ("working".equals(state) && project instanceof String && project.length() > 0) {
                line += " · " + project;
            }
            return line;
        }
        // no today total (a cache entry from an earlier day, see cacheForToday): the state alone
        return num(st["today_work_h"]) == null ? label : label + " · " + hours(st["today_work_h"]) + " h";
    }

    //! A copy of d without key. The two-line glance drops today's total ("h" / "today_work_h")
    //! from its top line, since the second line shows it.
    (:glance)
    function without(d as Dictionary, key as String) as Dictionary {
        var r = {} as Dictionary;
        var ks = d.keys();
        for (var i = 0; i < ks.size(); i++) {
            if (!key.equals(ks[i])) {
                r[ks[i]] = d[ks[i]];
            }
        }
        return r;
    }

    //! Hours with one decimal; anything that is not a number counts as 0.
    (:glance)
    function hours(h) as String {
        if (h instanceof Number || h instanceof Float || h instanceof Long || h instanceof Double) {
            return h.toFloat().format("%.1f");
        }
        return "0.0";
    }

    //! Text for a failed request. code is the HTTP status or a Communications error (negative).
    (:glance)
    function errorText(code as Number, body) as String {
        if (code == -1001) {
            return "Needs https://";
        }
        if (code == -104 || code == -2) {
            return "No phone link";
        }
        if (code == -300) {
            return "Timed out";
        }
        if (code == 401) {
            return "Login required";
        }
        if (isConflict(code, body)) {
            return "Changed elsewhere";
        }
        if (code >= 400 && code < 500 && body instanceof Dictionary) {
            var e = body["error"];
            if (e instanceof String) {
                return e.length() > 40 ? e.substring(0, 40) as String : e;
            }
        }
        if (code >= 500) {
            return "Server error";
        }
        return "Error " + code;
    }

    //! The server refused because the state is no longer the one the watch showed (expect_state).
    (:glance)
    function isConflict(code as Number, body) as Boolean {
        return code == 409 && body instanceof Dictionary && "state changed".equals(body["error"]);
    }

    //! Why there is no usable login: "No login" (something missing) or "Needs https://".
    //! null when hasLogin() is true.
    (:glance)
    function loginProblem(url as String or Null, user as String or Null, password as String or Null) as String or Null {
        if (hasLogin(url, user, password)) {
            return null;
        }
        if (user != null && password != null && user.length() > 0 && password.length() > 0
            && baseUrl(url).length() > 0) {
            return "Needs https://";
        }
        return "No login";
    }

    //! A copy of body that tells the server which state the watch is showing; the server answers
    //! 409 if it differs. Unknown state (null) sends no expectation.
    (:glance)
    function withExpect(body as Dictionary or Null, state as String or Null) as Dictionary {
        var out = {} as Dictionary;
        if (body != null) {
            var keys = body.keys();
            for (var i = 0; i < keys.size(); i++) {
                out[keys[i]] = body[keys[i]];
            }
        }
        if (state != null) {
            out["expect_state"] = state;
        }
        return out;
    }

    //! The few fields the glance shows, for Application.Storage. t = receive time (epoch s).
    (:glance)
    function cacheOf(st as Dictionary, nowSec as Number) as Dictionary {
        var out = {"s" => st["state"], "t" => nowSec} as Dictionary;
        var e = st["elapsed_s"];
        if (e instanceof Number) {
            out["e"] = e;
        }
        var p = st["project"];
        if (p instanceof String && p.length() > 0) {
            out["p"] = p.length() > 30 ? p.substring(0, 30) : p;
        }
        var h = st["today_work_h"];
        if (h != null && !(h instanceof String)) {
            out["h"] = h;
        }
        // the widget opens on this entry (statusFromCache), so it keeps what the lines and actions need
        var nums = {"x" => "today_expected_h", "w" => "week_work_h", "d" => "week_due_h"};
        var ks = nums.keys();
        for (var i = 0; i < ks.size(); i++) {
            var v = num(st[nums[ks[i]]]);
            if (v != null) {
                out[ks[i]] = v;
            }
        }
        var ty = st["type"];
        if (ty instanceof String) {
            out["y"] = ty;
        }
        var r = st["resume"];
        if (r instanceof Dictionary) {
            out["r"] = r;
        }
        var b = st["breaks"];
        if (b instanceof Array) {
            out["b"] = b;
        }
        return out;
    }

    //! A brief-shaped status from a cache entry (cacheOf), values as stored: the caller ages them.
    //! An entry written by an older build lacks the new keys; they come back null.
    (:glance)
    function statusFromCache(c as Dictionary) as Dictionary {
        return {"state" => c["s"], "elapsed_s" => c["e"], "project" => c["p"], "type" => c["y"],
            "today_work_h" => c["h"], "today_expected_h" => c["x"], "week_work_h" => c["w"],
            "week_due_h" => c["d"], "resume" => c["r"], "breaks" => c["b"]} as Dictionary;
    }

    //! Any JSON number as a Float; null for anything else.
    (:glance)
    function num(v) as Float or Null {
        if (v instanceof Number || v instanceof Float || v instanceof Long || v instanceof Double) {
            return v.toFloat();
        }
        return null;
    }

    //! Hours as h:mm, rounded to the minute: 4.633 -> "4:38", -0.5 -> "-0:30". Not a number -> "0:00".
    (:glance)
    function hm(h) as String {
        var f = num(h);
        var x = f == null ? 0.0 : f as Float;
        var neg = x < 0;
        if (neg) {
            x = -x;
        }
        var m = (x * 60 + 0.5).toNumber();
        return (neg && m > 0 ? "-" : "") + (m / 60).format("%d") + ":" + (m % 60).format("%02d");
    }

    //! st[key] in hours, plus `adv` seconds while working (the time since the status was received).
    (:glance)
    function liveH(st as Dictionary, key as String, adv as Number) as Float or Null {
        var v = num(st[key]);
        if (v != null && "working".equals(st["state"])) {
            return v + adv / 3600.0;
        }
        return v;
    }

    //! Today's expected hours, or null when unknown or 0 (weekend, holiday, day off).
    (:glance)
    function expectedH(st as Dictionary) as Float or Null {
        var x = num(st["today_expected_h"]);
        return x != null && x > 0 ? x : null;
    }

    (:glance)
    function todayH(st as Dictionary, adv as Number) as Float {
        var w = liveH(st, "today_work_h", adv);
        return w == null ? 0.0 : w as Float;
    }

    //! "Today 4:38 / 7:00"; "Today 4:38" without a target; "" without today's total.
    function todayLine(st as Dictionary, adv as Number) as String {
        if (num(st["today_work_h"]) == null) {
            return "";
        }
        var x = expectedH(st);
        return "Today " + hm(todayH(st, adv)) + (x == null ? "" : " / " + hm(x));
    }

    //! The glance's narrow form: "D 4:38/7:00"; "" without today's total.
    (:glance)
    function glanceToday(st as Dictionary, adv as Number) as String {
        if (num(st["today_work_h"]) == null) {
            return "";
        }
        var x = expectedH(st);
        return "D " + hm(todayH(st, adv)) + (x == null ? "" : "/" + hm(x));
    }

    //! Worked / expected today, clamped to 0..1; null without a target.
    function todayFraction(st as Dictionary, adv as Number) as Float or Null {
        var x = expectedH(st);
        if (x == null) {
            return null;
        }
        var f = todayH(st, adv) / x;
        return f > 1.0 ? 1.0 : (f < 0.0 ? 0.0 : f);
    }

    //! Working: "done ~17:42" (nowMin = minutes since local midnight) or "+0:20 over" at/after the
    //! target. On a break: "2:22 left". Otherwise, or without a target: "".
    function doneLine(st as Dictionary, adv as Number, nowMin as Number) as String {
        var x = expectedH(st);
        if (x == null) {
            return "";
        }
        var left = x - todayH(st, adv);
        var state = st["state"];
        if ("working".equals(state)) {
            if (left <= 0) {
                return "+" + hm(-left) + " over";
            }
            var t = (nowMin + (left * 60 + 0.5).toNumber()) % 1440;
            return "done ~" + (t / 60).format("%d") + ":" + (t % 60).format("%02d");
        }
        if ("break".equals(state) && left > 0) {
            return hm(left) + " left";
        }
        return "";
    }

    //! Week worked minus the hours due up to today; null when the server did not send both.
    function weekBalance(st as Dictionary, adv as Number) as Float or Null {
        var w = liveH(st, "week_work_h", adv);
        var d = num(st["week_due_h"]);
        if (w == null || d == null) {
            return null;
        }
        return w - d;
    }

    //! "W 22:30 · -0:30" / "W 24:30 · +1:30"; "" when the server did not send the week.
    function weekLine(st as Dictionary, adv as Number) as String {
        var b = weekBalance(st, adv);
        if (b == null) {
            return "";
        }
        var bal = hm(b);
        return "W " + hm(liveH(st, "week_work_h", adv)) + " · " + (bal.substring(0, 1).equals("-") ? bal : "+" + bal);
    }

    //! Seconds since the cache entry was received (receivedAt, wall clock epoch seconds), or null
    //! when there is no usable time: missing, zero, or a clock that went backwards (now < receivedAt).
    (:glance)
    function cacheAge(nowSec as Number, receivedAt) as Number or Null {
        if (!(receivedAt instanceof Number) || receivedAt <= 0 || nowSec < receivedAt) {
            return null;
        }
        return nowSec - receivedAt;
    }

    //! Whether a key press at `now` (System.getTimer() ms) is past the 500 ms guard after the last
    //! menu change at `navAt` (null: none yet). getTimer() counts from boot and goes negative after
    //! about 24.8 days, so no fixed start value works: with -10000 the guard never passed then and
    //! Select did nothing. A negative difference (roll-over or a clock behind the mark) never blocks.
    function settledAt(now as Number, navAt as Number or Null) as Boolean {
        if (navAt == null) {
            return true;
        }
        var d = now - navAt;
        return d > 500 || d < 0;
    }

    //! Day number of an epoch time in local time; offset = System.getClockTime().timeZoneOffset
    //! (seconds east of UTC, DST included).
    (:glance)
    function localDay(sec as Number, offset as Number) as Number {
        return (sec + offset) / 86400;
    }

    //! The cache entry to show at nowSec: without its day figures (h today, x expected, w and d week)
    //! when it was stored on an earlier local day or has no usable time, since yesterday's totals are
    //! not today's. State, clock, project and resume stay. The entry itself is never changed: a
    //! current one is returned as is, an old one as a trimmed copy.
    (:glance)
    function cacheForToday(c as Dictionary, nowSec as Number, offset as Number) as Dictionary {
        var t = c["t"];
        if (cacheAge(nowSec, t) != null && localDay(t as Number, offset) == localDay(nowSec, offset)) {
            return c;
        }
        var out = {} as Dictionary;
        var ks = c.keys();
        for (var i = 0; i < ks.size(); i++) {
            var k = ks[i];
            if (!"h".equals(k) && !"x".equals(k) && !"w".equals(k) && !"d".equals(k)) {
                out[k] = c[k];
            }
        }
        return out;
    }

    //! A cache entry is stale when it has no usable time or is older than 10 minutes (600 s).
    (:glance)
    function cacheStale(nowSec as Number, receivedAt) as Boolean {
        var age = cacheAge(nowSec, receivedAt);
        return age == null || age > 600;
    }

    //! Glance line from a cache entry: elapsed advanced by the time since it was stored; a
    //! trailing " ?" when stale (see cacheStale) or when `old` (the refresh failed). The glance
    //! is narrow (about 16 characters), so a marked line drops the project to keep the "?" visible.
    (:glance)
    function cachedLine(c as Dictionary, nowSec as Number, old as Boolean) as String {
        var age = cacheAge(nowSec, c["t"]);
        var stale = old || age == null || age > 600;
        var e = c["e"];
        var st = {"state" => c["s"], "project" => stale ? null : c["p"], "today_work_h" => c["h"],
            "elapsed_s" => e instanceof Number ? (age == null ? e : e + age) : null} as Dictionary;
        var line = glanceLine(st);
        return stale ? line + " ?" : line;
    }

    (:glance)
    function isSpace(c as Char) as Boolean {
        return c == ' ' || c == '\t' || c == '\n' || c == '\r';
    }

    //! Trims whitespace and trailing slashes.
    (:glance)
    function baseUrl(url as String or Null) as String {
        if (url == null) {
            return "";
        }
        var chars = url.toCharArray();
        var a = 0;
        var b = chars.size();
        while (a < b && isSpace(chars[a])) {
            a++;
        }
        while (b > a && (isSpace(chars[b - 1]) || chars[b - 1] == '/')) {
            b--;
        }
        return url.substring(a, b) as String;
    }

    //! All three set and the URL is https://. Plain http is accepted only for the loopback
    //! mock (garmin/tools/mock_server.py), which the simulator reaches with its HTTPS check off.
    (:glance)
    function hasLogin(url as String or Null, user as String or Null, password as String or Null) as Boolean {
        var u = baseUrl(url);
        if (user == null || password == null || user.length() == 0 || password.length() == 0) {
            return false;
        }
        return startsWith(u, "https://") && u.length() > 8
            || startsWith(u, "http://127.0.0.1:") || startsWith(u, "http://localhost:");
    }

    (:glance)
    function startsWith(s as String, prefix as String) as Boolean {
        return s.length() >= prefix.length() && s.substring(0, prefix.length()).equals(prefix);
    }

    (:glance)
    function basicAuth(user as String, password as String) as String {
        var enc = StringUtil.convertEncodedString(user + ":" + password, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_BASE64
        });
        return "Basic " + enc;
    }

    //! Body for /api/start: resume the last work block's type and project, so a start after a
    //! break does not open a block without a project.
    (:glance)
    function startBody(st as Dictionary or Null) as Dictionary {
        if (st == null) {
            return {};
        }
        var r = st["resume"];
        if (!(r instanceof Dictionary)) {
            return {};
        }
        var out = {} as Dictionary<String, String>;
        var t = r["type"];
        if (t instanceof String) {
            out["type"] = t;
        }
        var p = r["project"];
        if (p instanceof String) {
            out["project"] = p;
        }
        return out;
    }

    //! Break types offered by Pause: the server's `breaks` (eat first), at most 6; ["eat"] if absent.
    (:glance)
    function breakChoices(st as Dictionary or Null) as Array<String> {
        var out = [] as Array<String>;
        if (st != null) {
            var b = st["breaks"];
            if (b instanceof Array) {
                for (var i = 0; i < b.size() && out.size() < 6; i++) {
                    if (b[i] instanceof String && b[i].length() > 0) {
                        out.add(b[i] as String);
                    }
                }
            }
        }
        if (out.size() == 0) {
            out.add("eat");
        }
        return out;
    }

    (:glance)
    function pauseBody(breakType as String) as Dictionary {
        return {"type" => breakType};
    }

    (:glance)
    function actionsFor(state as String or Null) as Array<Symbol> {
        if ("working".equals(state)) {
            return [:pause, :stop];
        }
        if ("break".equals(state)) {
            return [:start, :stop];
        }
        return [:start];
    }

    //! "Resume" from a break, else "Start".
    function actionLabel(action as Symbol, state as String or Null) as String {
        if (action == :start) {
            return "break".equals(state) ? "Resume" : "Start";
        }
        if (action == :pause) {
            return "Pause";
        }
        return "Stop";
    }
}
