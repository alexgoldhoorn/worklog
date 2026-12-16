import Toybox.Lang;
import Toybox.WatchUi;

//! Select (button or tap) opens the action menu for the current state.
class MainDelegate extends WatchUi.BehaviorDelegate {
    private var _view as MainView;

    function initialize(view as MainView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onSelect() as Boolean {
        // settled first: the release of the press that picked a menu item lands here while acting
        if (!_view.settled()) {
            return true; // the menu just closed: the release of the same press
        }
        if (_view.acting) {
            _view.notifyBusy(); // an action is in flight: say so, don't send a second one
            return true;
        }
        if (_view.status == null || _view.needsFirstReply()) {
            _view.refresh(false); // no state yet, or a cached one Start can't resume from: fetch first
            return true;
        }
        // the state the menu offers actions for; it travels as expect_state even if a reply
        // changes the view while the menu is open
        var shown = _view.state();
        var menu = new WatchUi.Menu2({:title => "worklog"});
        var actions = Logic.actionsFor(shown);
        for (var i = 0; i < actions.size(); i++) {
            menu.addItem(new WatchUi.MenuItem(Logic.actionLabel(actions[i], shown), null, actions[i], null));
        }
        _view.markNav();
        WatchUi.pushView(menu, new ActionMenuDelegate(_view, shown), WatchUi.SLIDE_UP);
        return true;
    }

    function onMenu() as Boolean {
        return onSelect();
    }
}
