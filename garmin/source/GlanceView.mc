import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! The glance: state, elapsed time and project, and below it today's total against the target when
//! the glance is tall enough for two lines (the top line then leaves out the stopped total). The
//! last answer is cached in Application.Storage and
//! shown at once (marked " ?" when old); the fetch then replaces it.
(:glance)
class WorklogGlanceView extends WatchUi.GlanceView {
    private var _client as WorklogClient;
    private var _text as String;
    private var _top as String;  // _text without today's total, above the second line
    private var _today as String;
    private var _ok as Boolean;

    function initialize() {
        GlanceView.initialize();
        _client = new WorklogClient();
        _text = "…";
        _top = _text;
        _today = "";
        _ok = true;
        var c = cached();
        if (c != null) {
            _text = Logic.cachedLine(c, Time.now().value(), false);
            _top = Logic.cachedLine(Logic.without(c, "h"), Time.now().value(), false);
            _today = cachedToday(c);
        }
    }

    //! The stored entry, without its day figures when it is from an earlier day (cacheForToday).
    private function cached() as Dictionary or Null {
        var c = Application.Storage.getValue("glance");
        if (!(c instanceof Dictionary)) {
            return null;
        }
        return Logic.cacheForToday(c, Time.now().value(), System.getClockTime().timeZoneOffset);
    }

    //! Today's line from a cache entry, advanced by its age while working ("" without a total).
    private function cachedToday(c as Dictionary) as String {
        var age = Logic.cacheAge(Time.now().value(), c["t"]);
        return Logic.glanceToday(Logic.statusFromCache(c), age == null ? 0 : age);
    }

    function onShow() as Void {
        _client.call(:status, null, method(:onStatus));
    }

    function onStatus(ok as Boolean, result as Dictionary or String, code as Number) as Void {
        _ok = ok;
        if (ok) {
            _text = Logic.glanceLine(result as Dictionary);
            _top = Logic.glanceLine(Logic.without(result as Dictionary, "today_work_h"));
            _today = Logic.glanceToday(result as Dictionary, 0);
        } else {
            // Keep the last known state when the phone is away; give the reason only if there is none.
            var c = cached();
            if (c != null) {
                _text = Logic.cachedLine(c, Time.now().value(), true);
                _top = Logic.cachedLine(Logic.without(c, "h"), Time.now().value(), true);
                _today = cachedToday(c);
            } else {
                _text = result as String;
                _top = _text;
                _today = "";
            }
        }
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Dc) as Void {
        var h = dc.getHeight();
        var fh = dc.getFontHeight(Graphics.FONT_TINY);
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(_ok ? Graphics.COLOR_WHITE : Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        if (_today.length() > 0 && 2 * fh <= h) {
            dc.drawText(0, h / 2 - fh / 2, Graphics.FONT_TINY, _top, left);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(0, h / 2 + fh / 2, Graphics.FONT_TINY, _today, left);
        } else {
            dc.drawText(0, h / 2, Graphics.FONT_TINY, _text, left);
        }
    }
}
