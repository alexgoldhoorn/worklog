import QtQuick
import QtQuick.Controls
import QtTest
import WorkLogApp

// The UI audit fixes: the type scale, the block rows' accessible names and the lazily built More screens.
TestCase {
    id: tc
    name: "Audit"
    width: 480
    height: 820
    visible: true
    when: windowShown

    Component { id: blockList; BlockList {} }
    Component { id: mainWindow; Main {} }

    function initTestCase() {
        Api.serverUrl = testServer
        Api.username = ""
        Api.trayCapable = false   // the tests run on a QGuiApplication: Qt Labs Platform has no tray there
    }
    function cleanup() { Api.textScale = 1 }

    function test_type_scale_has_a_floor_and_follows_the_system() {
        compare(Api.fs(14), 14)
        compare(Api.fs(10), 12, "nothing under 12 px")
        compare(Api.fsFixed(10), 12)
        Api.textScale = 1.3
        compare(Api.fs(14), 18)
        compare(Api.fs(11), 14)
        compare(Api.fsFixed(13), 13, "text in a fixed shape does not scale")
        Api.textScale = 0.85
        compare(Api.fs(12), 12, "a small system text size stops at the floor")
    }

    function test_block_row_name_says_times_type_project_duration_and_warning() {
        const list = createTemporaryObject(blockList, tc, { width: 400 })
        compare(list.rowName({ start: "09:00", end: "10:30", type: "work", project: "Site", client: "Acme", duration: "01:30" }, "", ""),
                "09:00–10:30, work, Site · Acme, 01:30")
        compare(list.rowName({ start: "11:00", end: null, type: "work" }, "0:05", "Overlaps an earlier block"),
                "11:00–, work, 0:05, running, Overlaps an earlier block")
    }

    function test_block_rows_stack_their_times_when_the_text_is_too_large_for_the_card() {
        const list = createTemporaryObject(blockList, tc, { width: 264 })
        verify(list.tight, "a 320 px window's card is tight")
        list.width = 304
        verify(!list.tight, "a 360 px window's card is not")
        Api.textScale = 1.3
        verify(list.tight, "but it is with large text")
    }

    function test_more_screens_are_built_on_their_first_visit() {
        Api.username = "tester"
        const w = createTemporaryObject(mainWindow, null)
        Api.username = ""
        verify(w)
        w.current = w.navTimer
        const slot = findChild(w.contentItem, "findSlot")
        verify(slot, "the Find screen's slot")
        verify(!slot.active, "not built at start-up")
        w.openFind("add")
        compare(w.current, w.navFind)
        verify(slot.item, "built when asked for")
        compare(slot.item.mode, "add")
        w.current = w.navTimer
        w.openFind("find")
        compare(slot.item.mode, "find")
        w.current = w.navTimer
        verify(slot.active, "and kept afterwards")
    }
}
