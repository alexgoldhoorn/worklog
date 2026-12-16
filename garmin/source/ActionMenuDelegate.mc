import Toybox.Lang;
import Toybox.WatchUi;

class ActionMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _view as MainView;
    private var _shown as String or Null;

    //! shown: the state the menu was built for, sent as expect_state.
    function initialize(view as MainView, shown as String or Null) {
        Menu2InputDelegate.initialize();
        _view = view;
        _shown = shown;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        if (!_view.settled()) {
            return; // the release of the press that opened the menu
        }
        if (item.getId() == :pause) {
            var choices = Logic.breakChoices(_view.status);
            if (choices.size() > 1) {
                // Pick the break type; the action menu stays underneath and closes with it.
                var menu = new WatchUi.Menu2({:title => "Break"});
                for (var i = 0; i < choices.size(); i++) {
                    menu.addItem(new WatchUi.MenuItem(choices[i], null, choices[i], null));
                }
                _view.markNav();
                WatchUi.pushView(menu, new BreakMenuDelegate(_view, _shown), WatchUi.SLIDE_UP);
                return;
            }
        }
        // Send first: acting is set before the main view's onShow runs, so it doesn't refetch.
        _view.act(item.getId() as Symbol, null, _shown);
        _view.markNav();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}

//! Second step of Pause: the break type. Same press/release guard as the action menu.
class BreakMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _view as MainView;
    private var _shown as String or Null;

    function initialize(view as MainView, shown as String or Null) {
        Menu2InputDelegate.initialize();
        _view = view;
        _shown = shown;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        if (!_view.settled()) {
            return;
        }
        _view.act(:pause, Logic.pauseBody(item.getId() as String), _shown);
        _view.markNav();
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE); // this menu
        WatchUi.popView(WatchUi.SLIDE_DOWN);      // the action menu
    }
}
