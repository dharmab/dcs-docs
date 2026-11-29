# Trigger Predicates

This page lists every condition and action that a mission trigger can use, and the fields each one stores in the mission file.

## How Triggers Work

A trigger makes a mission react during play. When its conditions are true, it runs its actions. For example, a trigger can activate an enemy group when a player enters a zone. The [Mission Editor guide](../mission-editor.md#trigger-system) explains triggers from the designer's side.

In the `mission` file, each trigger is an entry in [`trigrules`](mission-file-schema.md#trigrules) with four parts:

| Part       | Field       | Purpose                                                                                          |
| ---------- | ----------- | ------------------------------------------------------------------------------------------------ |
| Type       | `predicate` | When the trigger can fire: `triggerOnce`, `triggerContinious`, `triggerStart`, or `triggerFront` |
| Event      | `eventlist` | Optional. Limits checks to when an event happens, such as `"shot"`. `""` checks continuously     |
| Conditions | `rules`     | Array of conditions. The trigger fires when they are true                                        |
| Actions    | `actions`   | Array of actions. They run in order when the trigger fires                                       |

## Predicates

Conditions and actions are both predicates. A predicate is a table that names a game function in its `predicate` field and gives the function's arguments as its other fields.

- **Conditions** name functions that return true or false. Their names start with `c_`.
- **Actions** name functions that change the mission, such as setting a flag or showing a message. Their names start with `a_`.

```lua
-- Condition: true when unit 12 is inside zone 3
{ predicate = "c_unit_in_zone", unit = 12, zone = 3 }

-- Action: explode unit 18 with volume 100
{ predicate = "a_explosion_unit", unit = 18, volume = 100 }
```

Conditions in `rules` are joined with `and`, and a `{ predicate = "or" }` entry starts a new `or` group. See [Trigger Condition](mission-file-schema.md#trigger-condition). A [goal rule](mission-file-schema.md#goal-rule) uses the same conditions.

### Fields and Arguments

The tables below list each predicate's fields in argument order. The compiled form of the trigger in [`trig`](mission-file-schema.md#trig) calls the function with the field values in that order. The action above compiles to `a_explosion_unit(18, 100);`.

Text fields compile to a dictionary lookup. For example, `{ predicate = "a_out_text_delay", KeyDict_text = "DictKey_26", seconds = 7, clearview = false, start_delay = 0 }` compiles to `a_out_text_delay(getValueDictByKey("DictKey_26"), 7, false, 0);`. File fields compile to `getValueResourceByKey(...)` in the same way.

An entry has every field listed for its predicate. Entries often also have fields left over from another predicate, such as `zone` and `coalitionlist` on a `c_flag_is_true` rule. The predicate ignores them.

## Common Fields

| Field                          | Type             | Meaning                                                                                                                                                                                                                                                                                                                             |
| ------------------------------ | ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `unit`                         | number           | `unitId` of a unit                                                                                                                                                                                                                                                                                                                  |
| `group`                        | number           | `groupId` of a group                                                                                                                                                                                                                                                                                                                |
| `zone`                         | number           | `zoneId` of a [trigger zone](mission-file-schema.md#trigger-zone)                                                                                                                                                                                                                                                                   |
| `flag`, `flag2`                | string or number | Flag name, as a string such as `"1"`. Older missions use numbers                                                                                                                                                                                                                                                                    |
| `value`                        | number           | Number to compare or set                                                                                                                                                                                                                                                                                                            |
| `seconds`                      | number           | Time in seconds. For a message, how long it shows                                                                                                                                                                                                                                                                                   |
| `coalitionlist`                | string or number | Coalition name: `"red"`, `"blue"`, or `"neutrals"`. The mission score conditions also take `"offline"`, and some actions take `"all"`. `c_coalition_has_airdrome` and `c_coalition_has_helipad` take a coalition ID instead: `0` neutral, `1` red, `2` blue                                                                         |
| `countrylist`                  | number           | Country ID                                                                                                                                                                                                                                                                                                                          |
| `text`, `radiotext`, `comment` | string           | A dictionary key such as `"DictKey_ActionText_5"`, whose text is in [`l10n/DEFAULT/dictionary`](miz-file-format.md#l10ndefaultdictionary). A matching `KeyDict_text`, `KeyDict_radiotext`, or `KeyDict_comment` field repeats the key, and the compiled call uses it. Exception: the `text` of `a_do_script` is the Lua code itself |
| `file`                         | string           | A resource key such as `"ResKey_Action_6"`, whose file name is in [`l10n/DEFAULT/mapResource`](miz-file-format.md#l10ndefaultmapresource)                                                                                                                                                                                           |
| `start_delay`                  | number           | Delay before the action runs (seconds)                                                                                                                                                                                                                                                                                              |
| `clearview`                    | boolean          | Clear earlier messages first                                                                                                                                                                                                                                                                                                        |
| `ai_task`, `set_ai_task`       | table            | `{ groupId, taskNumber }`: an entry in that group's [triggered actions](mission-file-schema.md#aircrafthelicopter-group) (`tasks`)                                                                                                                                                                                                  |
| `unitType`                     | string           | `"ALL"`, `"AIRPLANE"`, `"HELICOPTER"`, `"GROUND"`, or `"NAVAL"`                                                                                                                                                                                                                                                                     |
| `drawObject`                   | string           | Name of a [drawing](mission-file-schema.md#drawings) object                                                                                                                                                                                                                                                                         |
| `COCKPIT_ADDITIONAL_PLUGIN`    | string           | Module name for cockpit predicates; usually `""`                                                                                                                                                                                                                                                                                    |

## Conditions

| Predicate                             | Fields                                                       |
| ------------------------------------- | ------------------------------------------------------------ |
| `c_unit_damaged`                      | `unit`                                                       |
| `c_unit_alive`                        | `unit`                                                       |
| `c_unit_dead`                         | `unit`                                                       |
| `c_group_alive`                       | `group`                                                      |
| `c_group_dead`                        | `group`                                                      |
| `c_time_after`                        | `seconds`                                                    |
| `c_time_before`                       | `seconds`                                                    |
| `c_absolute_time_after`               | `seconds`                                                    |
| `c_absolute_time_before`              | `seconds`                                                    |
| `c_flag_is_true`                      | `flag`                                                       |
| `c_flag_is_false`                     | `flag`                                                       |
| `c_flag_more`                         | `flag`, `value`                                              |
| `c_flag_less`                         | `flag`, `value`                                              |
| `c_flag_less_flag`                    | `flag`, `flag2`                                              |
| `c_flag_equals`                       | `flag`, `value`                                              |
| `c_flag_equals_flag`                  | `flag`, `flag2`                                              |
| `c_time_since_flag`                   | `flag`, `seconds`                                            |
| `c_bomb_in_zone`                      | `typebomb`, `numbombs`, `zone`                               |
| `c_dead_zone`                         | `zone`                                                       |
| `c_missile_in_zone`                   | `typemissile`, `nummissiles`, `zone`                         |
| `c_mlrs_in_zone`                      | `typemlrs`, `nummissiles`, `zone`                            |
| `c_unit_in_zone`                      | `unit`, `zone`                                               |
| `c_unit_out_zone`                     | `unit`, `zone`                                               |
| `c_unit_in_zone_unit`                 | `unit`, `zone`, `zoneunit`                                   |
| `c_unit_out_zone_unit`                | `unit`, `zone`, `zoneunit`                                   |
| `c_random_less`                       | `percent`                                                    |
| `c_unit_altitude_higher`              | `unit`, `altitude`                                           |
| `c_unit_altitude_lower`               | `unit`, `altitude`                                           |
| `c_unit_altitude_higher_AGL`          | `unit`, `altitude`                                           |
| `c_unit_altitude_lower_AGL`           | `unit`, `altitude`                                           |
| `c_unit_speed_higher`                 | `unit`, `speedU`                                             |
| `c_unit_speed_lower`                  | `unit`, `speedU`                                             |
| `c_unit_heading`                      | `unit`, `min_unit_heading`, `max_unit_heading`               |
| `c_unit_pitch`                        | `unit`, `min_unit_pitch`, `max_unit_pitch`                   |
| `c_unit_bank`                         | `unit`, `min_unit_bank`, `max_unit_bank`                     |
| `c_unit_vertical_speed`               | `unit`, `min_unit_vertical_speed`, `max_unit_vertical_speed` |
| `c_mission_score_higher`              | `coalitionlist`, `score`                                     |
| `c_mission_score_lower`               | `coalitionlist`, `score`                                     |
| `c_coalition_has_airdrome`            | `coalitionlist`, `airdromelist`                              |
| `c_coalition_has_helipad`             | `coalitionlist`, `helipadlist`                               |
| `c_cockpit_highlight_visible`         | `highlight_id`                                               |
| `c_argument_in_range`                 | `argument`, `_min`, `_max`, `COCKPIT_ADDITIONAL_PLUGIN`      |
| `c_cockpit_param_in_range`            | `cockpit_param`, `_min2`, `_max2`                            |
| `c_cockpit_param_equal_to`            | `cockpit_param`, `value_text`                                |
| `c_cockpit_param_is_equal_to_another` | `cockpit_param`, `cockpit_param2`                            |
| `c_indication_txt_equal_to`           | `indicator_id`, `element_name`, `element_value`              |
| `c_all_of_group_in_zone`              | `group`, `zone`                                              |
| `c_all_of_group_out_zone`             | `group`, `zone`                                              |
| `c_part_of_group_in_zone`             | `group`, `zone`                                              |
| `c_cargo_unhooked_in_zone`            | `cargo`, `zone`                                              |
| `c_part_of_group_out_zone`            | `group`, `zone`                                              |
| `c_all_of_coalition_in_zone`          | `coalitionlist`, `zone`, `unitType`                          |
| `c_all_of_coalition_out_zone`         | `coalitionlist`, `zone`, `unitType`                          |
| `c_part_of_coalition_in_zone`         | `coalitionlist`, `zone`, `unitType`                          |
| `c_part_of_coalition_out_zone`        | `coalitionlist`, `zone`, `unitType`                          |
| `c_player_score_more`                 | `scores`                                                     |
| `c_player_score_less`                 | `scores`                                                     |
| `c_group_life_less`                   | `group`, `percent`                                           |
| `c_unit_life_less`                    | `unit`, `percent`                                            |
| `c_unit_argument_in_range`            | `unit`, `argument`, `_min`, `_max`                           |
| `c_player_unit_argument_in_range`     | `argument`, `_min`, `_max`                                   |
| `c_predicate`                         | `text`                                                       |
| `c_signal_flare_in_zone`              | `flare_color`, `numflares`, `zone`                           |
| `c_unit_hit`                          | `unit`, `numhits`                                            |
| `c_unit_fuel_less`                    | `unit`, `fuel_percent`                                       |
| `c_unit_fuel_higher`                  | `unit`, `fuel_percent`                                       |
| `c_group_member_fuel_less`            | `group`, `fuel_percent`, `members_number`                    |
| `c_group_member_fuel_higher`          | `group`, `fuel_percent`, `members_number`                    |

`or` is not a condition. A `{ predicate = "or" }` entry in `rules` splits the conditions into `or` groups; see [Trigger Condition](mission-file-schema.md#trigger-condition).

## Actions

| Predicate                            | Fields                                                                                                                                            |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `a_out_text_delay`                   | `text`, `seconds`, `clearview`, `start_delay`                                                                                                     |
| `a_out_text_delay_s`                 | `coalitionlist`, `text`, `seconds`, `clearview`, `start_delay`                                                                                    |
| `a_out_text_delay_g`                 | `group`, `text`, `seconds`, `clearview`, `start_delay`                                                                                            |
| `a_out_text_delay_u`                 | `unit`, `text`, `seconds`, `clearview`, `start_delay`                                                                                             |
| `a_out_text_delay_c`                 | `countrylist`, `text`, `seconds`, `clearview`, `start_delay`                                                                                      |
| `a_set_carrier_illumination_mode`    | `unit`, `lightsMode`                                                                                                                              |
| `a_mark_to_all`                      | `value`, `text`, `zone`, `readonly`, `comment`                                                                                                    |
| `a_mark_to_coalition`                | `value`, `text`, `zone`, `coalitionlist`, `readonly`, `comment`                                                                                   |
| `a_mark_to_group`                    | `value`, `text`, `zone`, `group`, `readonly`, `comment`                                                                                           |
| `a_remove_mark`                      | `value`                                                                                                                                           |
| `a_set_flag`                         | `flag`                                                                                                                                            |
| `a_clear_flag`                       | `flag`                                                                                                                                            |
| `a_set_flag_value`                   | `flag`, `value`                                                                                                                                   |
| `a_set_flag_random`                  | `flag`, `min_value`, `max_value`                                                                                                                  |
| `a_inc_flag`                         | `flag`, `value`                                                                                                                                   |
| `a_dec_flag`                         | `flag`, `value`                                                                                                                                   |
| `a_user_draw_show`                   | `coalitionlist`, `rolelist`                                                                                                                       |
| `a_user_draw_hide`                   | `coalitionlist`, `rolelist`                                                                                                                       |
| `a_out_picture`                      | `file`, `seconds`, `clearview`, `start_delay`, `horzAlignment`, `vertAlignment`, `size`, `size_units`, `picture_effect`                           |
| `a_out_picture_stop`                 | —                                                                                                                                                 |
| `a_out_picture_s`                    | `file`, `seconds`, `clearview`, `start_delay`, `horzAlignment`, `vertAlignment`, `size`, `size_units`, `picture_effect`, `coalitionlist`          |
| `a_out_picture_g`                    | `file`, `seconds`, `clearview`, `start_delay`, `horzAlignment`, `vertAlignment`, `size`, `size_units`, `picture_effect`, `group`                  |
| `a_out_picture_u`                    | `file`, `seconds`, `clearview`, `start_delay`, `horzAlignment`, `vertAlignment`, `size`, `size_units`, `picture_effect`, `unit`                   |
| `a_out_picture_c`                    | `file`, `seconds`, `clearview`, `start_delay`, `horzAlignment`, `vertAlignment`, `size`, `size_units`, `picture_effect`, `countrylist`            |
| `a_out_sound`                        | `file`, `start_delay`                                                                                                                             |
| `a_out_sound_stop`                   | —                                                                                                                                                 |
| `a_out_sound_s`                      | `coalitionlist`, `file`, `start_delay`                                                                                                            |
| `a_out_sound_g`                      | `group`, `file`, `start_delay`                                                                                                                    |
| `a_out_sound_u`                      | `unit`, `file`, `start_delay`                                                                                                                     |
| `a_out_sound_c`                      | `countrylist`, `file`, `start_delay`                                                                                                              |
| `a_activate_group`                   | `group`                                                                                                                                           |
| `a_activate_static`                  | `group`                                                                                                                                           |
| `a_fall_in_template`                 | `group`, `template`                                                                                                                               |
| `a_deactivate_group`                 | `group`                                                                                                                                           |
| `a_end_mission`                      | `winner`, `text`, `start_delay`                                                                                                                   |
| `a_qmg_end_mission`                  | `winner`, `start_delay`                                                                                                                           |
| `a_set_failure`                      | `failure`, `probability`, `random_pause`                                                                                                          |
| `a_set_ATC_silent_mode`              | `object`, `silent`                                                                                                                                |
| `a_set_internal_cargo`               | `cargo_mass`                                                                                                                                      |
| `a_set_internal_cargo_unit`          | `unit`, `cargo_mass`                                                                                                                              |
| `a_explosion`                        | `zone`, `altitude`, `volume`                                                                                                                      |
| `a_explosion_unit`                   | `unit`, `volume`                                                                                                                                  |
| `a_explosion_marker`                 | `zone`, `altitude`, `color`, `name`                                                                                                               |
| `a_explosion_marker_unit`            | `unit`, `color`, `name`                                                                                                                           |
| `a_aircraft_ctf_color_tag`           | `unit`, `color`                                                                                                                                   |
| `a_effect_smoke`                     | `zone`, `preset`, `density`, `name`                                                                                                               |
| `a_effect_smoke_stop`                | `name`                                                                                                                                            |
| `a_illumination_bomb`                | `zone`, `altitude`                                                                                                                                |
| `a_signal_flare`                     | `zone`, `altitude`, `color`, `bearing`                                                                                                            |
| `a_signal_flare_unit`                | `unit`, `color`, `bearing`                                                                                                                        |
| `a_play_argument`                    | `object`, `argument`, `start`, `stop`, `speed`                                                                                                    |
| `a_load_mission`                     | `file`                                                                                                                                            |
| `a_mission_restart`                  | —                                                                                                                                                 |
| `a_mission_pause`                    | —                                                                                                                                                 |
| `a_mission_resume`                   | —                                                                                                                                                 |
| `a_cockpit_highlight`                | `highlight_id`, `element_name`, `size_of_box`, `COCKPIT_ADDITIONAL_PLUGIN`                                                                        |
| `a_cockpit_highlight_position`       | `highlight_id`, `in_cockpit_position_x`, `in_cockpit_position_y`, `in_cockpit_position_z`, `size_of_box_x`, `size_of_box_y`, `size_of_box_z`      |
| `a_cockpit_highlight_indication`     | `highlight_id`, `indicator_id`, `element_name`, `size_of_box`, `COCKPIT_ADDITIONAL_PLUGIN`                                                        |
| `a_cockpit_remove_highlight`         | `highlight_id`                                                                                                                                    |
| `c_start_wait_for_user`              | `flag`, `flag_back`                                                                                                                               |
| `c_stop_wait_for_user`               | —                                                                                                                                                 |
| `a_set_command`                      | `command`                                                                                                                                         |
| `a_set_command_with_value`           | `command`, `value`                                                                                                                                |
| `a_start_listen_command`             | `command`, `flag`, `hit_count`, `min_value`, `max_value`, `cockpit_device`                                                                        |
| `a_start_listen_event`               | `event`, `flag`                                                                                                                                   |
| `a_cockpit_perform_clickable_action` | `cockpit_device`, `command`, `value`, `COCKPIT_ADDITIONAL_PLUGIN`                                                                                 |
| `a_cockpit_param_save_as`            | `source`, `destination`                                                                                                                           |
| `a_add_radio_item`                   | `radiotext`, `flag`, `value`                                                                                                                      |
| `a_remove_radio_item`                | `radiotext`                                                                                                                                       |
| `a_add_radio_item_for_coalition`     | `coalitionlist`, `radiotext`, `flag`, `value`                                                                                                     |
| `a_remove_radio_item_for_coalition`  | `coalitionlist`, `radiotext`                                                                                                                      |
| `a_add_radio_item_for_group`         | `group`, `radiotext`, `flag`, `value`                                                                                                             |
| `a_remove_radio_item_for_group`      | `group`, `radiotext`                                                                                                                              |
| `a_group_stop`                       | `group`                                                                                                                                           |
| `a_group_resume`                     | `group`                                                                                                                                           |
| `a_group_on`                         | `group`                                                                                                                                           |
| `a_group_off`                        | `group`                                                                                                                                           |
| `a_group_controllable_on`            | `group`                                                                                                                                           |
| `a_group_controllable_off`           | `group`                                                                                                                                           |
| `a_unit_on`                          | `unit`                                                                                                                                            |
| `a_unit_off`                         | `unit`                                                                                                                                            |
| `a_unit_set_life_percentage`         | `unit`, `life_percents`                                                                                                                           |
| `a_unit_emission_on`                 | `unit`                                                                                                                                            |
| `a_unit_emission_off`                | `unit`                                                                                                                                            |
| `a_set_ai_task`                      | `set_ai_task`                                                                                                                                     |
| `a_ai_task`                          | `ai_task`                                                                                                                                         |
| `a_prevent_controls_synchronization` | `value`                                                                                                                                           |
| `a_radio_transmission`               | `file`, `zone`, `modulation`, `loop`, `frequency`, `power`, `name`, `start_delay`, `mic_effects`, `squelch_effects`, `text`, `subtitles_duration` |
| `a_stop_radio_transmission`          | `name`                                                                                                                                            |
| `a_show_helper_gate`                 | `x`, `z`, `y`, `course`                                                                                                                           |
| `a_show_route_gates_for_unit`        | `unit`, `flag`                                                                                                                                    |
| `a_route_gates_set_current_point`    | `unit`, `number`                                                                                                                                  |
| `a_set_briefing`                     | `coalitionlist`, `file`, `text`                                                                                                                   |
| `a_do_script`                        | `text`                                                                                                                                            |
| `a_do_script_file`                   | `file`                                                                                                                                            |
| `a_cockpit_push_actor`               | `number`                                                                                                                                          |
| `a_cockpit_pop_actor`                | —                                                                                                                                                 |
| `a_cockpit_lock_player_seat`         | `number`                                                                                                                                          |
| `a_cockpit_unlock_player_seat`       | —                                                                                                                                                 |
| `a_shelling_zone`                    | `zone`, `TNT`, `shells_count`                                                                                                                     |
| `a_scenery_destruction_zone`         | `zone`, `destruction_level`                                                                                                                       |
| `a_remove_scene_objects`             | `zone`, `objects_mask`                                                                                                                            |
| `a_zone_increment_resize`            | `zone`, `meters`                                                                                                                                  |
| `a_unit_highlight`                   | `unit`, `value`                                                                                                                                   |
| `a_set_visible_draw`                 | `drawObject`, `value`                                                                                                                             |

`c_start_wait_for_user` and `c_stop_wait_for_user` are actions despite the `c_` prefix.
