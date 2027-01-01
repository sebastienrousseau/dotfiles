# What dot-ui does, and the tests that hold it

`tests/features.rs` fails when a test named in the last column does not exist,
or when a row names none.

## Commands

| Feature | Tests |
| :--- | :--- |
| `--version`, `-v` and `version` print the version | `the_version_is_printed_for_each_spelling` `the_built_program_says_its_version` |
| `--help`, `-h` and `help` name each command and option | `help_is_printed_for_each_spelling` |
| the manual page names what `--help` names | `the_manual_page_of_dot_ui_names_what_help_names` |
| no command or an unknown one: status 2 | `an_unknown_command_leaves_the_drawing_to_the_shell` |
| output that cannot be written: status 1 | `output_that_cannot_be_written_is_an_error` `a_live_view_says_when_it_cannot_write` |
| without a terminal, or with `DOT_UI_SNAPSHOT=1`: one still frame | `output_that_is_no_terminal_gets_plain_text` `a_still_frame_has_nothing_running` `a_still_picture_is_no_list` |

## Colours

| Feature | Tests |
| :--- | :--- |
| the environment says how many colours there are | `the_environment_says_how_many_colours_there_are` `colour_can_be_forced_without_a_terminal` `colour_forced_by_the_environment_reaches_the_output` |
| each `DOT_UI_*` variable sets its own colour; a malformed one is left out | `each_variable_sets_its_own_colour` `a_variable_that_is_no_colour_is_left_out` `only_three_or_six_hex_digits_are_a_colour` `any_colour_variable_gives_a_usable_palette` |
| the fixed colours read at 7:1 or better on light and dark, and a theme's are put right | `a_theme_whose_colours_cannot_be_read_is_put_right` `the_fixed_colours_read_on_light_and_dark_backgrounds` `white_is_21_times_as_bright_as_black` |
| a theme for the other kind of terminal is not used | `a_theme_of_the_other_kind_is_not_used` `a_background_is_dark_below_half_its_lightness` |
| the terminal is asked for its background, briefly, and only when it matters | `a_terminal_says_its_background` `a_silent_terminal_is_not_waited_for_long` `an_interrupt_ends_the_question` `ctrl_c_stops_the_question_for_the_background` `a_terminal_without_colours_is_not_asked_for_them` |
| a light terminal gets the light colours | `a_light_terminal_gets_colours_that_read_on_it` `a_light_terminal_gets_the_light_colours` |
| fewer colours: the nearest one | `a_colour_comes_down_to_what_the_terminal_has` `red_is_nearer_to_orange_than_to_blue` |

## `run`

| Feature | Tests |
| :--- | :--- |
| one JSON event a line; other lines are left out | `a_step_event_holds_its_fields` `a_line_that_is_no_event_is_left_out` `each_kind_of_json_value_is_read` `broken_json_gives_no_value` `json_nested_too_deep_is_not_followed` |
| `header`, `step`, `progress`, `wait` and `done` each have their place | `each_event_has_its_place_in_the_frame` `a_step_or_the_end_clears_the_wait` `the_bar_is_never_shorter_or_longer_than_itself` |
| a time reads as 42ms, 3.2s or 4m 08s | `a_time_is_written_as_people_say_it` |
| a step changes in place; one that does not apply is never shown | `news_of_a_known_step_changes_only_what_it_says` `a_step_changes_in_place_while_it_runs` `a_step_that_does_not_apply_is_never_shown` |
| labels line up | `labels_line_up_whatever_they_hold` |
| control and direction characters are made visible | `escape_sequences_in_an_event_are_made_harmless` `control_and_direction_characters_become_visible` `any_events_end_in_a_harmless_frame` |
| live on a terminal until `done` or the end of the input | `the_steps_are_drawn_live_on_a_terminal` `the_done_event_ends_the_live_view` `the_end_of_the_input_ends_the_live_view` `events_are_drawn_until_the_last` `a_resized_window_is_noticed` |
| it takes no key and leaves the cursor visible | `no_key_reaches_the_live_view` `the_cursor_stays_visible_below_the_steps` |
| Ctrl-C ends it: status 130 | `ctrl_c_ends_the_live_steps_as_an_interrupt` |

## `pick`

| Feature | Tests |
| :--- | :--- |
| one choice a line; blank lines are none | `blank_lines_are_no_choices` `any_choice_is_harmless_and_matches_itself` |
| typed characters narrow the list, in order, in any script | `a_query_matches_its_characters_in_order` `a_shorter_query_brings_every_choice_back` `pasted_text_is_one_harmless_line` |
| arrows, Ctrl-P, Ctrl-N, Enter, Esc, Backspace and Ctrl-C | `each_key_does_what_it_stands_for` |
| a long list follows the cursor, 3 to 20 rows at a time | `a_long_list_follows_the_cursor` `a_window_of_any_height_shows_3_to_20_rows` |
| `--header` and `--prompt` | `the_list_shows_header_prompt_rows_and_help` `a_list_without_titles_has_the_usual_prompt` `unknown_and_unfinished_flags_are_ignored` |
| the choice goes to stdout, status 0; nothing chosen: status 1 | `a_chosen_line_goes_to_the_script` `a_cancelled_list_gives_the_script_nothing` `the_answer_is_what_the_user_did` |
| nobody to choose: status 2 | `a_list_needs_somebody_to_choose` |

## `table`

| Feature | Tests |
| :--- | :--- |
| headers and rows in a round border | `headers_alone_are_a_table` `any_table_is_a_rectangle_of_harmless_text` |
| no rows, no table | `no_rows_draw_no_table` |
| short rows get blank cells | `short_rows_are_filled_with_blank_cells` |
| the terminal is never asked anything | `a_table_asks_the_terminal_nothing` |
| cells hold no control character | `cells_hold_no_control_characters` |
