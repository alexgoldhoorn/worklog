from datetime import date

from balance import config, inputs

T = date(2026, 11, 9)


def _stub(monkeypatch):
    late = {T}
    monkeypatch.setattr(inputs, "read_worklog", lambda *a, **k: ({T: 9.0}, late))
    monkeypatch.setattr(inputs, "read_wellness", lambda *a, **k: [])
    monkeypatch.setattr(inputs, "read_plan", lambda *a, **k: [])
    monkeypatch.setattr(inputs, "read_runs_done", lambda *a, **k: [])
    monkeypatch.setattr(inputs, "illness_open", lambda *a, **k: False)


def test_evenings_count_while_the_hard_stop_is_on(monkeypatch, tmp_path):
    _stub(monkeypatch)
    inp = inputs.gather(T, str(tmp_path), dict(config.DEFAULT_RULES), {"hard_stop": "18:00"})
    assert inp.evening_days == {T}


def test_hard_stop_off_drops_the_evenings_signal(monkeypatch, tmp_path):
    _stub(monkeypatch)
    settings = {"hard_stop": "18:00", "hard_stop_on": "0"}
    inp = inputs.gather(T, str(tmp_path), dict(config.DEFAULT_RULES), settings)
    assert inp.evening_days == set() and inp.work_hours == {T: 9.0}
