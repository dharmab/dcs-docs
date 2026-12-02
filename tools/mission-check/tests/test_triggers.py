"""Tests for mission_check.checks.triggers."""

from __future__ import annotations

from typing import Any

import pytest

from tests.builders import blue_group, make_mission, make_trigger_mission, make_zone


def test_duplicate_zone_id(run) -> None:
    mission = make_mission()
    mission["triggers"] = {"zones": [make_zone(1), make_zone(1)]}
    _, out = run(mission)
    assert "mission.triggers.zones[1]: duplicate zoneId 1" in out


def test_polygon_zone_needs_vertices(run) -> None:
    mission = make_mission()
    zone = make_zone(1, type=2, verticies=[{"x": 0, "y": 0}])
    mission["triggers"] = {"zones": [zone]}
    _, out = run(mission)
    assert "polygon zone needs at least 3 'verticies'" in out


def test_zone_color(run) -> None:
    mission = make_mission()
    mission["triggers"] = {"zones": [make_zone(1, color=[1, 0, 0, 255])]}
    _, out = run(mission)
    assert "'color' must be four numbers from 0 to 1" in out


TRIGGER_PATH = "mission.trigrules[0]"


def test_valid_trigger_passes(run) -> None:
    rules = [
        {"predicate": "c_unit_in_zone", "unit": 1, "zone": 1},
        {"predicate": "or"},
        {"predicate": "c_time_after", "seconds": 10},
    ]
    actions = [
        {"predicate": "a_activate_group", "group": 1},
        {
            "predicate": "a_out_text_delay",
            "KeyDict_text": "DictKey_sortie",
            "seconds": 10,
            "clearview": False,
            "start_delay": 0,
        },
    ]
    code, out = run(make_trigger_mission(rules, actions))
    assert code == 0, out


def test_trigger_type(run) -> None:
    mission = make_trigger_mission([], [])
    mission["trigrules"][0]["predicate"] = "triggerTwice"
    _, out = run(mission)
    assert f"{TRIGGER_PATH}: 'predicate' 'triggerTwice' must be one of" in out


def test_unknown_condition_with_suggestion(run) -> None:
    rules = [{"predicate": "c_flag_is_ture", "flag": "1"}]
    _, out = run(make_trigger_mission(rules, []))
    assert (
        f"{TRIGGER_PATH}.rules[0]: unknown predicate 'c_flag_is_ture' "
        "(did you mean 'c_flag_is_true'?)"
    ) in out


def test_action_missing_field(run) -> None:
    actions = [{"predicate": "a_set_flag_value", "flag": "1"}]
    _, out = run(make_trigger_mission([], actions))
    assert f"{TRIGGER_PATH}.actions[0]: a_set_flag_value needs field 'value'" in out


@pytest.mark.parametrize(
    ("rule", "message"),
    [
        ({"predicate": "c_unit_dead", "unit": 99}, "'unit' 99 is not a unitId"),
        ({"predicate": "c_group_dead", "group": 99}, "'group' 99 is not a groupId"),
        ({"predicate": "c_dead_zone", "zone": 99}, "'zone' 99 is not a zoneId"),
    ],
)
def test_condition_reference_must_exist(
    run, rule: dict[str, Any], message: str
) -> None:
    _, out = run(make_trigger_mission([rule], []))
    assert message in out


def test_ai_task_reference(run) -> None:
    mission = make_trigger_mission([], [{"predicate": "a_ai_task", "ai_task": [1, 2]}])
    blue_group(mission)["tasks"] = [{"number": 1, "id": "Orbit", "params": {}}]
    _, out = run(mission)
    assert "'ai_task' task 2 is not in group 1's tasks" in out


def test_trig_must_match_trigrules(run) -> None:
    mission = make_trigger_mission([], [])
    mission["trig"]["conditions"] = []
    mission["trig"]["flag"] = [True, True]
    _, out = run(mission)
    assert "mission.trig.conditions: has entries [none], expected [1]" in out
    assert "mission.trig.flag: must have one entry per trigger" in out


CHECK_1 = "if mission.trig.conditions[1]() then mission.trig.actions[1]() end"


def test_start_trigger_checked_at_startup(run) -> None:
    mission = make_trigger_mission([], [])
    mission["trigrules"][0]["predicate"] = "triggerStart"
    _, out = run(mission)
    assert (
        "mission.trig.func[1]: trigger 1 (triggerStart) belongs in "
        "mission.trig.funcStartup"
    ) in out
    assert "mission.trig.funcStartup[1]: missing the check for trigger 1" in out

    mission["trig"]["func"] = []
    mission["trig"]["funcStartup"] = [CHECK_1]
    mission["trig"]["actions"] = ["a_set_flag(1);"]
    code, out = run(mission)
    assert code == 0, out


def test_once_trigger_not_checked_at_startup(run) -> None:
    mission = make_trigger_mission([], [])
    mission["trig"]["funcStartup"] = [CHECK_1]
    _, out = run(mission)
    assert (
        "mission.trig.funcStartup[1]: trigger 1 (triggerOnce) belongs in "
        "mission.trig.func"
    ) in out


def test_event_trigger_checked_on_its_event(run) -> None:
    mission = make_trigger_mission([], [])
    mission["trigrules"][0]["eventlist"] = "shot"
    mission["trig"]["func"] = []
    mission["trig"]["events"] = {"shot": [CHECK_1]}
    mission["trig"]["actions"] = ['a_set_flag(1); mission.trig.events["shot"][1]=nil;']
    code, out = run(mission)
    assert code == 0, out

    mission["trig"]["actions"] = ["a_set_flag(1); mission.trig.func[1]=nil;"]
    _, out = run(mission)
    assert (
        "mission.trig.actions[1]: must end with 'mission.trig.events[\"shot\"][1]=nil;'"
    ) in out


def test_trigger_check_source(run) -> None:
    mission = make_trigger_mission([], [])
    mission["trig"]["func"] = [
        "if mission.trig.flag[1] and mission.trig.conditions[1]() then "
        "mission.trig.actions[1](); mission.trig.flag[1]=false end"
    ]
    mission["trig"]["actions"] = ["a_set_flag(1);"]
    _, out = run(mission)
    assert f"mission.trig.func[1]: must be {CHECK_1!r}" in out
    assert "mission.trig.actions[1]: must end with 'mission.trig.func[1]=nil;'" in out


def test_front_trigger_check_source(run) -> None:
    mission = make_trigger_mission([], [])
    mission["trigrules"][0]["predicate"] = "triggerFront"
    mission["trig"]["actions"] = ["a_set_flag(1);"]
    mission["trig"]["func"] = [
        "if mission.trig.conditions[1]() then if not mission.trig.flag[1] then "
        "mission.trig.actions[1](); mission.trig.flag[1] = true;end; "
        "else mission.trig.flag[1] = false; end;"
    ]
    code, out = run(mission)
    assert code == 0, out


def make_goal_mission(**goal_overrides: Any) -> dict[str, Any]:
    mission = make_mission()
    goal: dict[str, Any] = {
        "rules": [{"predicate": "c_flag_is_true", "flag": "1"}],
        "side": "BLUE",
        "score": 100,
        "predicate": "score",
        "comment": "Win",
    }
    goal.update(goal_overrides)
    mission["goals"] = [goal]
    mission["result"]["total"] = 1
    mission["result"]["blue"] = {
        "conditions": ['return(c_flag_is_true("1") )'],
        "actions": ["a_set_mission_result(100)"],
        "func": ["if ... end"],
    }
    return mission


def test_valid_goal_passes(run) -> None:
    code, out = run(make_goal_mission())
    assert code == 0, out


def test_goal_values(run) -> None:
    _, out = run(make_goal_mission(side="GREEN", score=200, predicate="win"))
    assert "mission.goals[0]: 'side' 'GREEN' must be one of" in out
    assert "mission.goals[0]: 'score' 200 must be -100 to 100" in out
    assert "mission.goals[0]: 'predicate' 'win' must be 'score'" in out


def test_result_must_match_goals(run) -> None:
    _, out = run(make_goal_mission(side="RED"))
    assert "mission.result.blue.conditions: has entries [1], expected [none]" in out
    assert "mission.result.red.conditions: has entries [none], expected [1]" in out


def test_result_total_must_match_goals(run) -> None:
    mission = make_goal_mission()
    mission["result"]["total"] = 2
    _, out = run(mission)
    assert "'total' 2 must equal the number of goals (1)" in out
