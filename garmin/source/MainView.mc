import Toybox.Application;
import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

//! The full widget: state, a clock that ticks locally, the project and a feedback line.
//! It shows the status the server returned, never a local guess; until the first reply it shows the
//! last cached one (the glance's), so Select works at once. A status fetch never blocks Select: only
//! an action in flight does, and then a press says so ("Sending…") instead of doing nothing.
class MainView extends WatchUi.View {
    var status as Dictionary or Null;
    var message as String;
    var fetching as Boolean;
    var acting as Boolean;
    var receivedAt as Number;
    private var _navAt as Number or Null;
    // two clients: WorklogClient keeps one callback, so a shared one let an action take a fetch's reply
    private var _statusClient as WorklogClient;
    private var _actionClient as WorklogClient;
    private var _timer as Timer.Timer or Null;
    private var _fetchDog as Timer.Timer or Null;
    private var _actDog as Timer.Timer or Null;
    private var _ticks as Number;
    private var _drawnMin as Number;
    private var _keep as Boolean;
    private var _refetch as Boolean;
    // _seq counts actions; a status reply whose fetch started before the last action is dropped
    private var _seq as Number;
    private var _fetchSeq as Number;
    // the status is the cached one and no reply has come yet
    private var _fromCache as Boolean;

    function initialize() {
        View.initialize();
        status = null;
        message = "";
        fetching = false;
        acting = false;
        receivedAt = 0;
        _navAt = null;
        _statusClient = new WorklogClient();
        _actionClient = new WorklogClient();
        _timer = null;
        _fetchDog = null;
        _actDog = null;
        _ticks = 0;
        _drawnMin = -1;
        _keep = false;
        _refetch = false;
        _seq = 0;
        _fetchSeq = 0;
        _fromCache = false;
        var c = Application.Storage.getValue("glance");
        if (c instanceof Dictionary) {
            var now = Time.now().value();
            // an entry from before midnight keeps its state but not yesterday's totals
            status = Logic.statusFromCache(Logic.cacheForToday(c, now, System.getClockTime().timeZoneOffset));
            _fromCache = true;
            // age the cached clock and totals from when it was stored (capped at a day: no overflow)
            var age = Logic.cacheAge(now, c["t"]);
            var a = 0;
            if (age != null) {
                a = age > 86400 ? 86400 : age;
            }
            receivedAt = System.getTimer() - a * 1000;
        }
    }

    //! Called when the action menu opens or closes. A key press and its release can land on two
    //! different views (the release opening the menu's first item, or reopening the menu), so
    //! selects within 500 ms of a menu change are ignored.
    function markNav() as Void {
        _navAt = System.getTimer();
    }

    function settled() as Boolean {
        return Logic.settledAt(System.getTimer(), _navAt);
    }

    function onShow() as Void {
        if (_timer == null) {
            _timer = new Timer.Timer();
            _ticks = 0;
            _timer.start(method(:onTick), 10000, true);
        }
        // Coming back from the action menu while its request is in flight: don't fetch now.
        if (!fetching && !acting) {
            refresh(false);
        }
    }

    function onHide() as Void {
        if (_timer != null) {
            _timer.stop();
            _timer = null;
        }
    }

    //! Every 10 s: redraw only when the minute shown has changed; every 60 s fetch the status
    //! again (not while a request is in flight).
    function onTick() as Void {
        _ticks++;
        if (_ticks % 6 == 0 && !fetching && !acting) {
            refresh(true);
            return;
        }
        if (status != null && !"stopped".equals(state()) && shownMinutes() != _drawnMin) {
            WatchUi.requestUpdate();
        }
    }

    //! A cached state without `resume` (an entry from an older build) would start a block without
    //! a project: Select waits for the first reply then. Working needs no resume (Pause/Stop).
    function needsFirstReply() as Boolean {
        if (!_fromCache || status == null) {
            return false;
        }
        return !"working".equals(state()) && !((status as Dictionary)["resume"] instanceof Dictionary);
    }

    function state() as String or Null {
        return status == null ? null : (status as Dictionary)["state"] as String or Null;
    }

    //! Seconds since the status shown was received (the cached one counts from when it was stored).
    function adv() as Number {
        return (System.getTimer() - receivedAt) / 1000;
    }

    //! Whole minutes of elapsed time as drawn now (-1 when there is no clock).
    private function shownMinutes() as Number {
        var e = status == null ? null : (status as Dictionary)["elapsed_s"];
        if (!(e instanceof Number)) {
            return -1;
        }
        return (e + adv()) / 60;
    }

    //! quiet: a background refresh, which neither shows "…" nor keeps a failure on screen.
    //! A fetch already in flight is not doubled; it is repeated once when it answers.
    function refresh(quiet as Boolean) as Void {
        if (fetching) {
            _refetch = true;
            return;
        }
        setFetching(true);
        _fetchSeq = _seq;
        if (!quiet && !acting) {
            message = status == null ? "" : "…";
        }
        _statusClient.call(:status, null, method(:onStatus));
        WatchUi.requestUpdate();
    }

    function onStatus(ok as Boolean, result as Dictionary or String, code as Number) as Void {
        setFetching(false);
        if (_fetchSeq == _seq) {
            if (ok) {
                status = result as Dictionary;
                receivedAt = System.getTimer();
                _fromCache = false;
                if (!_keep && !acting) {
                    message = "";
                }
            } else if (!_keep && !acting) {
                message = result as String;
            }
            _keep = false;
        }
        if (_refetch) {
            _refetch = false;
            refresh(true);
        }
        WatchUi.requestUpdate();
    }

    //! A press while an action is in flight: say so instead of ignoring it.
    function notifyBusy() as Void {
        message = "Sending…";
        buzz([new Attention.VibeProfile(50, 80)]);
        WatchUi.requestUpdate();
    }

    //! Start, pause or stop. `body` overrides the default one (Pause sends the picked break type).
    //! `shown` is the state the menu was built for: it goes as expect_state, so the server refuses
    //! the action if the timer is no longer in it (another client, or a reply while the menu was open).
    function act(action as Symbol, body as Dictionary or Null, shown as String or Null) as Void {
        if (acting) {
            notifyBusy();
            return;
        }
        setActing(true);
        _seq++;
        message = "…";
        var base = body != null ? body : (action == :start ? Logic.startBody(status) : {});
        _actionClient.call(action, Logic.withExpect(base, shown), method(:onAction));
        WatchUi.requestUpdate();
    }

    function onAction(ok as Boolean, result as Dictionary or String, code as Number) as Void {
        setActing(false);
        _seq++; // a fetch started while this action was in flight may predate it: drop its reply
        if (ok) {
            status = result as Dictionary;
            receivedAt = System.getTimer();
            _fromCache = false;
            message = Logic.stateLabel(state());
            buzz([new Attention.VibeProfile(50, 150)]);
        } else {
            message = result as String;
            buzz([
                new Attention.VibeProfile(75, 150), new Attention.VibeProfile(0, 100),
                new Attention.VibeProfile(75, 150), new Attention.VibeProfile(0, 100),
                new Attention.VibeProfile(75, 150)
            ]);
            // The action may have been applied anyway (a timeout after the server acted), or
            // the state changed elsewhere (409): fetch the truth, keep the message, never retry.
            _keep = true;
            refresh(true);
        }
        WatchUi.requestUpdate();
    }

    //! fetching with a 30 s watchdog: a lost status reply must not stop the 60 s refresh.
    private function setFetching(b as Boolean) as Void {
        fetching = b;
        if (_fetchDog != null) {
            _fetchDog.stop();
            _fetchDog = null;
        }
        if (b) {
            _fetchDog = new Timer.Timer();
            _fetchDog.start(method(:onFetchDog), 30000, false);
        }
    }

    function onFetchDog() as Void {
        _fetchDog = null;
        if (fetching) {
            fetching = false;
            // a reply that still comes must not reach the next fetch's callback: new client
            _statusClient.cancel();
            _statusClient = new WorklogClient();
            if (_refetch) {
                _refetch = false;
                refresh(true);
            }
            WatchUi.requestUpdate();
        }
    }

    //! acting with a 30 s watchdog, so a lost action reply cannot leave the widget stuck on "…".
    private function setActing(b as Boolean) as Void {
        acting = b;
        if (_actDog != null) {
            _actDog.stop();
            _actDog = null;
        }
        if (b) {
            _actDog = new Timer.Timer();
            _actDog.start(method(:onActDog), 30000, false);
        }
    }

    function onActDog() as Void {
        _actDog = null;
        if (acting) {
            acting = false;
            // a late reply must not be taken for the next action's: new client (the status
            // fetch below shows what the server did)
            _actionClient.cancel();
            _actionClient = new WorklogClient();
            _seq++;
            message = "Timed out";
            // The action may have been applied anyway: fetch the truth, keep the message.
            _keep = true;
            refresh(true);
            WatchUi.requestUpdate();
        }
    }

    private function buzz(pattern as Array<Attention.VibeProfile>) as Void {
        if (Attention has :vibrate) {
            Attention.vibrate(pattern);
        }
    }

    //! Layout (fractions of the height, round screen): .18 state · project, .38 the block's clock
    //! (stopped: today's total), .57 today vs expected, .65 progress bar, .74 done-at / time left,
    //! .83 week balance, .91 feedback. Lines the server did not send are left out.
    function onUpdate(dc as Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var mid = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        if (status != null) {
            var s = status as Dictionary;
            var st = state();
            var a = adv();
            var stopped = "stopped".equals(st);
            var colour = Graphics.COLOR_WHITE;
            if ("working".equals(st)) {
                colour = Graphics.COLOR_GREEN;
            } else if ("break".equals(st)) {
                colour = Graphics.COLOR_ORANGE;
            }

            var head = Logic.stateLabel(st);
            if (!stopped) {
                var project = s["project"];
                var type = s["type"];
                var sub = project instanceof String && project.length() > 0 ? project : (type instanceof String ? type : "");
                if (sub.length() > 12) {
                    sub = sub.substring(0, 12) as String;
                }
                if (sub.length() > 0) {
                    head += " · " + sub;
                }
            }
            dc.setColor(colour, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.18, Graphics.FONT_SMALL, head, mid);

            var big = "";
            var bigFont = Graphics.FONT_NUMBER_HOT;
            var line = "";
            var x = Logic.expectedH(s);
            if (stopped && Logic.num(s["today_work_h"]) == null) {
                // a cached state from an earlier day: no total until the first reply
                big = "…";
                bigFont = Graphics.FONT_MEDIUM;
            } else if (stopped) {
                big = Logic.hm(Logic.todayH(s, a));
                line = x == null ? "today" : "today of " + Logic.hm(x);
            } else {
                var elapsed = s["elapsed_s"] as Number or Null;
                if (elapsed != null) {
                    elapsed = elapsed + a;
                }
                _drawnMin = shownMinutes();
                big = Logic.formatElapsed(elapsed);
                line = Logic.todayLine(s, a);
            }
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.38, bigFont, big, mid);
            dc.drawText(cx, h * 0.57, Graphics.FONT_MEDIUM, line, mid);

            var f = Logic.todayFraction(s, a);
            if (f != null) {
                var bw = (w * 0.6).toNumber();
                var x0 = cx - bw / 2;
                var y = (h * 0.65).toNumber();
                dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x0, y, bw, 4);
                dc.setColor(stopped ? Graphics.COLOR_LT_GRAY : colour, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x0, y, (bw * f).toNumber(), 4);
            }

            var ct = System.getClockTime();
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.74, Graphics.FONT_SMALL, Logic.doneLine(s, a, ct.hour * 60 + ct.min), mid);

            var week = Logic.weekLine(s, a);
            if (week.length() > 0) {
                var b = Logic.weekBalance(s, a);
                dc.setColor(b != null && b >= 0 ? Graphics.COLOR_GREEN : Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(cx, h * 0.83, Graphics.FONT_SMALL, week, mid);
            }
        } else {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.38, Graphics.FONT_MEDIUM, fetching ? "…" : "", mid);
        }

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.91, Graphics.FONT_XTINY, message, mid);
    }
}
