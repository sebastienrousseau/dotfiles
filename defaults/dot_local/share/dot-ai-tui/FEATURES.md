# What dot-ai-tui does, and the tests that hold it

`tests/features.rs` fails when a test named in the last column does not exist,
or when a row names none.

## Commands

| Feature | Tests |
| :--- | :--- |
| the first word names a command; no word opens the screen, an unknown one is an error | `the_first_word_names_the_command` `only_no_word_at_all_opens_the_screen` |
| the manual page names what `--help` names | `the_manual_page_names_what_help_names` |
| status 0, or 1 with the reason | `a_command_that_ends_well_has_status_0_and_one_that_fails_1` |
| the screen needs a terminal, and says so | `the_screen_says_that_it_needs_a_terminal` |
| `--log-event` adds a run to the run log | `an_event_is_added_to_the_run_log` `a_logged_run_is_a_row_of_the_log` `a_run_that_cannot_be_logged_says_why` |

## Threads

| Feature | Tests |
| :--- | :--- |
| a thread is kept, and goes on another day with the agent's own session | `a_message_gets_its_answer_and_the_thread_is_kept` `a_thread_goes_on_the_next_day` `a_thread_of_another_day_goes_on_with_its_session` `a_session_the_agent_forgot_does_not_block_the_thread` |
| only the owner can read them; a crash costs one line at most | `only_the_person_can_read_their_threads` `a_line_cut_by_a_crash_costs_only_itself` `a_thread_is_read_back_as_it_was_kept` |
| what a full disk refused is kept later, once | `what_was_said_while_the_disk_was_full_is_kept_later` `a_line_of_the_list_that_could_not_be_saved_is_saved_later` `a_write_that_stops_halfway_leaves_nothing_behind` |
| an answer under way is kept when the person leaves or the program is told to end (not after a kill or a closed window) | `an_answer_under_way_is_kept_when_the_person_leaves` `a_screen_that_is_told_to_end_keeps_the_turn_as_stopped` |
| two screens on one thread keep what the other changed | `a_screen_keeps_what_the_other_screen_changed` `a_thread_taken_up_again_is_as_the_other_screen_left_it` `a_line_is_joined_with_what_another_screen_wrote` |
| the list: search, pin, settle, delete | `the_list_is_searched_and_opened` `threads_are_pinned_settled_and_deleted_from_the_menu` `pinned_threads_come_first_and_settled_ones_last` `a_removed_thread_is_gone_with_all_it_said` |
| the thread above or below is a key away | `the_thread_above_or_below_is_a_key_away` |
| a draft waits in its thread | `a_draft_waits_in_its_thread` |
| a thread in a git worktree of its own | `a_worktree_is_a_new_thread_in_a_folder_of_its_own` `a_worktree_is_made_beside_the_project_on_its_own_branch` `a_worktree_that_cannot_be_made_is_said` |
| another agent goes on with the thread, and is told what was said | `another_agent_goes_on_with_the_thread` `another_agent_is_told_what_was_said` `a_long_conversation_is_handed_over_from_its_end` |

## Agents

| Feature | Tests |
| :--- | :--- |
| only installed agents are offered | `only_what_is_installed_is_offered` |
| each is started through `dot`, with its sandbox and policy | `a_first_message_starts_the_agent_through_dot` `claude_code_works_through_the_real_dot` `codex_works_through_the_real_dot` `an_agent_of_the_client_protocol_works_through_the_real_dot` |
| every AI works with every access in every tile, with the same keys, and the talk goes on from each kind to each other | `every_ai_works_with_every_access_in_every_tile` `an_ai_without_accesses_says_so_and_keeps_none` `the_talk_goes_on_from_each_kind_of_ai_to_each_other` |
| an agent without a protocol is run once for each message | `an_agent_without_a_protocol_is_run_for_each_message` `an_agent_without_a_protocol_only_prints_its_answer` `every_agent_has_a_wire_that_starts_it_by_name` |
| on Beonux its own AI is offered too, last: a model on this computer behind a socket, never started or loaded by `dot ai` | `beonux_offers_its_own_ai_last` `beonux_answers_on_the_screen` `beonux_is_started_by_this_program_and_told_a_little` `beonux_answers_in_pieces_and_remembers_the_talk` `beonux_is_sent_the_latest_of_the_talk_that_fits` `beonux_uses_the_room_that_its_model_has` `the_model_says_how_much_fits` `an_answer_in_chunks_is_put_together` `the_socket_is_the_persons_own` |
| its answer can be stopped; it says what to do when it is off, silent, loading, or was sent too much | `beonux_can_be_stopped_and_keeps_what_it_had_said` `an_answer_is_stopped_halfway_and_the_next_one_comes` `beonux_says_what_to_do_when_it_cannot_answer` `a_refusal_before_the_question_was_read_is_said` `a_model_that_is_off_or_silent_is_said` `a_beonux_without_an_ai_says_how_to_get_one` |
| the model comes from the agent's list, or is typed | `a_model_is_chosen_from_the_list_or_by_its_name` `claude_names_its_session_and_models` `the_model_asked_for_is_chosen_in_both_ways_the_protocol_has` |
| four kinds of access; full access is never remembered | `access_is_chosen_from_a_menu_that_says_what_it_means` `access_is_changed_with_a_key_and_full_access_is_not_remembered` `claude_is_started_with_the_access_model_and_session_asked_for` `codex_is_given_the_limits_of_each_access` `acp_questions_are_asked_as_the_access_says` `an_agent_that_would_not_ask_is_made_to` `antigravity_keeps_its_settings_and_asks_for_each_file` `a_file_changed_without_a_question_is_told_once` `an_unknown_access_word_is_the_careful_one` |
| nothing is changed under an agent that works | `nothing_is_changed_under_an_agent_that_works` |
| a failure is said in the thread, with its reason | `an_agent_that_fails_says_why_in_the_thread` `an_agent_that_dies_during_a_turn_says_why` `a_missing_dot_is_said_and_not_waited_for` `an_agent_not_signed_in_says_how_to_sign_in` |

## A turn

| Feature | Tests |
| :--- | :--- |
| an answer is shown as it comes, once | `an_answer_in_pieces_is_one_item` `claude_text_sent_in_pieces_is_shown_once` |
| Codex reads one file under `~/` unasked, as it does any other, and asks for all else | `codex_reads_a_file_of_the_home_as_it_reads_any_other` |
| a yes counts once the end of what is asked was in sight; a page folds long lines and a slip does not close it | `the_end_of_a_long_line_is_seen_before_a_yes_to_it_counts` `a_yes_to_what_is_not_all_in_sight_shows_it_first` `a_long_page_is_read_with_the_keys` |
| a question waits for a yes or no, by key or click | `a_question_waits_for_a_yes_or_no_that_is_no_letter_of_a_message` `an_approval_can_be_clicked_and_read_in_full` `a_question_is_answered_once_and_the_work_goes_on` |
| the colours fit the terminal, dark or light, also after a change; on Beonux they are those of the desktop; in tmux all of them are sent | `the_colours_follow_the_terminal_when_the_person_is_back` `a_beonux_has_its_colours_until_a_theme_is_chosen` `a_palette_may_hold_both_kinds` `in_tmux_every_colour_is_sent` |
| a tool that waits in silence shows what it says beside an answer, such as where to sign in | `a_tool_that_waits_for_the_person_says_so` `what_a_process_says_while_it_waits_is_known` |
| an answer typed too soon is confirmed by Enter | `enter_confirms_an_answer_that_came_too_soon` `enter_confirms_no_word_and_nothing_without_a_question` |
| a message during a turn steers the agent, or waits | `a_message_during_a_turn_steers_or_waits_its_turn` `a_message_during_a_codex_turn_steers_it` `what_is_written_to_a_busy_agent_that_cannot_be_steered_waits` |
| `Esc` stops it, within two seconds also when the agent does not listen; what waited comes back to the box | `escape_stops_the_turn` `a_person_does_not_wait_for_an_agent_that_does_not_listen` `a_stopped_turn_leaves_no_tool_running` `what_waited_comes_back_to_the_box_after_a_stop` |
| "Auto-accept edits" means the same for each agent: the project's files unasked, a command and the rest never | `claude_edits_the_project_unasked_and_asks_before_the_rest` `codex_edits_the_project_unasked_and_asks_before_the_rest` |
| a change is asked for as its lines, `-` and `+`, the same for each agent, and all that was given is there | `a_change_reads_the_same_whichever_agent_asks` `only_what_changes_is_shown_with_the_lines_beside_it` `a_change_that_the_protocol_tells_is_shown_once` `a_change_of_codex_is_shown_with_its_file` `nothing_an_agent_gives_is_left_out` `a_file_outside_the_project_is_named_in_full` `a_change_is_asked_for_as_lines_in_colour` |
| the diff of the turn, of the project only | `the_diff_of_a_turn_is_shown` `a_turn_s_changes_are_counted_by_file` `a_snapshot_leaves_the_person_s_index_as_it_was` |
| a bell for a person who looks elsewhere | `a_person_who_looks_elsewhere_hears_a_bell` |
| leaving while an agent works is asked twice | `leaving_while_an_agent_works_is_asked_twice` `a_closed_thread_ends_its_process` |
| no agent runs on unseen: its group ends with the thread, the screen, the terminal or the program | `a_stubborn_agent_and_its_helpers_end_with_the_thread` `what_an_agent_leaves_behind_ends_with_it` `no_agent_runs_on_after_the_person_left` `no_agent_runs_on_after_a_signal` `no_agent_runs_on_after_the_terminal_went_away` |
| a yes is the person's own, and to what they have read | `a_message_begun_as_the_question_comes_is_no_yes` `a_letter_among_others_is_no_yes` `a_click_on_a_question_that_only_just_came_is_no_yes` `an_agent_is_not_in_the_group_that_has_the_terminal` |
| a question that is not all in sight is opened before a yes counts, and shows what is hidden in it | `a_yes_to_what_is_not_all_in_sight_shows_it_first` `what_is_hidden_in_a_question_is_marked` |
| where edits pass, one out of the project is asked, also through a link | `an_edit_outside_the_project_is_asked_even_when_edits_pass` `an_edit_through_a_link_out_of_the_project_is_asked` |
| git runs no program of the project, and stays in it | `a_project_cannot_make_a_snapshot_run_its_programs` `a_project_cannot_name_another_folder_as_its_own` `a_project_cannot_have_its_changes_written_into_another_repository` `no_setting_of_a_project_or_of_one_in_it_makes_git_run_a_program` `a_file_in_the_place_of_a_folder_is_not_waited_for` |

## Commands and keys of the screen

| Feature | Tests |
| :--- | :--- |
| Claude Code's commands, one meaning each | `every_command_of_claude_code_that_makes_sense_here_is_one` `a_command_of_claude_code_that_is_done_elsewhere_says_how` `the_agents_own_commands_stand_below` |
| they do the same with every agent, in the words it has | `a_command_does_the_same_with_every_agent` `a_prompt_is_in_the_words_the_agent_has_for_it` `an_agent_shortens_what_it_remembers_in_its_own_way` `codex_is_asked_to_shorten_in_its_protocol` `codex_shortens_its_thread_once_there_is_one` `an_agent_says_which_commands_it_has` |
| a message is never taken for a command | `a_command_is_found_by_its_names_alone` `a_command_with_words_it_has_no_use_for_is_not_done` |
| words after a command | `tab_writes_the_command_to_add_words_to_it` `a_command_that_needs_words_waits_for_them` |
| Claude Code's keys | `the_keys_are_those_of_claude_code` `a_key_stops_the_agent_before_it_leaves` `a_thread_of_the_list_is_opened_by_its_number` |
| `/btw`, `/branch`: a second thread that knows what was said | `a_question_beside_the_work_leaves_the_work_alone` `a_second_thread_goes_on_from_here` |
| `/export`, `/copy`, `/context`, `/skills` | `a_thread_is_written_to_a_file_that_was_not_there` `the_last_answer_is_copied` `how_full_the_memory_is_is_said_when_it_is_known` `the_skills_are_a_command_too` |
| `/usage`, `/status`, `/doctor`, `/mcp` show what `dot` says | `dot_is_asked_and_its_answer_is_a_page` |
| your editor, and earlier messages | `a_message_is_written_in_the_persons_editor` `an_earlier_message_is_found_also_from_another_thread` |

## Agents at work

| Feature | Tests |
| :--- | :--- |
| who needs the person stands first, with the reason and since when | `what_needs_the_person_stands_first_until_it_was_seen` `who_needs_the_person_stands_first_with_the_reason` `what_an_agent_does_or_needs_is_one_line` `what_an_agent_did_is_one_line_until_it_was_seen` |
| the title of the window begins with how many need the person | `who_needs_the_person_stands_first_with_the_reason` |
| a look from the list: answer or write, and the list is back | `a_look_from_the_list_answers_and_comes_back` `a_message_from_a_look_is_sent_and_the_list_is_back` `a_look_ends_with_esc_and_stops_nobody` `after_a_look_the_same_thread_is_chosen_when_nobody_asks` |
| stop, delete, pin and rename in the list | `an_agent_is_stopped_in_the_list_and_a_thread_deleted_at_the_second_time` `the_second_time_has_to_be_at_the_same_thread` `a_thread_is_pinned_and_renamed_in_the_list` |
| the screen and its agents stay when a window closes, and any window shows them in its own size | `an_agent_goes_on_when_its_window_closes_and_another_window_shows_it` `agents_go_on_when_the_window_is_left` `the_screen_ends_when_nobody_works` `a_window_starts_the_screen_or_shows_the_one_there_is` `there_is_no_window_without_tmux_or_in_the_screen_itself` `tmux_says_whether_the_screen_runs_on` `a_screen_where_nobody_works_ends_with_its_tmux` `a_tmux_that_does_not_start_is_done_without` |
| who comes back sees the folder they are in, its latest thread or the list | `who_comes_back_sees_what_they_asked_for` `what_is_asked_in_one_window_is_heard_by_the_screen` `what_makes_no_sense_is_not_heard` |
| only the latest agents with nothing to do stay loaded; the others go on with their session | `only_the_latest_agents_with_nothing_to_do_stay_loaded` |
| a thread that rests is let go of, and read again from disk when it is shown | `a_thread_that_rests_is_read_again_from_disk_when_it_is_shown` |
| of ten agents that ask, the one answered is the one shown | `of_a_hundred_answers_each_reaches_the_agent_that_was_shown` |
| a turn that a crash cut off says so, and the thread goes on | `a_turn_that_was_cut_off_says_so_and_the_thread_goes_on` |
| news never moves the choice | `news_moves_the_threads_but_not_the_choice` |

## Going back and limits

| Feature | Tests |
| :--- | :--- |
| the files go back to the byte, whatever changed them, and forth again | `every_file_is_as_it_was_whatever_changed_it` `the_undoing_can_be_undone` `the_files_and_the_conversation_go_back_and_forth` `many_files_and_a_folder_below_the_top_are_no_matter` |
| what the person changed is left alone and named, and so is their index | `what_the_person_changed_since_is_left_alone` `what_the_person_changed_between_two_turns_is_left_alone` `the_index_of_the_person_is_not_touched` `the_files_alone_go_back_and_the_persons_own_stay` |
| the conversation alone goes back; the thread as it was is archived | `the_conversation_alone_goes_back` |
| undo never overwrites or removes what stands in the place of a file since, and gives each file back to the byte, private if it was | `what_stands_in_the_place_of_a_file_since_is_not_lost` `a_file_comes_back_to_the_byte_whatever_the_project_says_of_its_lines` `a_file_that_was_private_is_so_again` `a_file_that_git_was_told_not_to_look_at_is_looked_at` `a_repository_in_the_project_is_left_to_itself` `a_name_that_is_no_text_is_never_touched` `a_file_that_git_keeps_in_a_folder_it_ignores_goes_back` |
| the copies are in a folder of our own that only its owner can read, for 30 days | `only_its_owner_can_read_a_store` `each_project_has_a_store_of_its_own` `what_is_old_goes_once_a_day` `large_files_are_kept_while_there_is_room` |
| files that git ignores go back too, private ones stay private, and what was too much to keep is never touched | `what_git_ignores_goes_back_too` `a_file_only_its_owner_reads_stays_theirs` `what_is_too_much_to_keep_is_left_as_it_is` `a_file_the_person_made_too_large_to_keep_is_left_alone` `a_changed_list_of_what_git_ignores_costs_no_file` |
| what cannot go back says why, and nothing goes back under an agent at work | `what_cannot_be_undone_says_why` `files_that_cannot_go_back_say_why` `a_file_that_cannot_be_written_is_an_error_and_what_was_done_is_told` `what_went_back_is_told_in_a_line` `nothing_goes_back_under_an_agent_at_work` |
| an agent over its limit of money, time or steps is stopped, or ended | `money_stops_the_agent_at_work_and_nothing_goes_on_after_it` `steps_stop_it_too_and_the_list_says_why` `an_agent_that_does_not_listen_is_ended` `the_limit_reached_is_named` |
| a limit is kept over a restart, and is set from a menu or in words | `it_is_the_same_after_a_restart` `a_limit_is_chosen_from_a_menu_which_says_what_was_used` `a_limit_is_read_as_it_is_said` `a_limit_that_is_not_understood_is_none` |
| what an agent costs is known after each call, once, and corrected by its own sum | `a_call_of_claude_is_counted_once_however_often_it_is_told` `the_agents_own_sum_corrects_the_estimate` `codex_pays_for_what_its_totals_grew_by` |
| a limit of money or steps is refused where they are not known | `money_is_not_promised_where_the_cost_is_not_known` `steps_are_not_promised_where_they_are_not_told` `what_costs_nothing_or_has_no_price_says_so` |
| the time the person takes to answer is not counted | `the_time_the_person_takes_to_answer_is_theirs` `a_limit_set_while_it_works_counts_from_then` |

## Writing and reading

| Feature | Tests |
| :--- | :--- |
| a message of many lines; the last one comes back | `a_message_has_many_lines_and_the_last_one_comes_back` |
| files and skills are offered; a message may begin with `/` | `files_and_skills_are_offered_as_they_are_typed` `a_message_that_begins_with_a_slash_can_be_sent` |
| Markdown takes its shape, code stays as written | `lists_quotes_and_headings_take_their_shape` `code_is_shown_as_written_also_without_its_end` `a_table_keeps_its_columns_in_line` |
| the work of a turn that is over is one line, and unfolds | `the_work_of_a_turn_that_is_over_is_one_line` `the_work_of_a_turn_is_unfolded_with_a_key_or_a_click` `long_output_shows_its_end_and_says_what_is_left_out` |
| keys and wheel scroll, and new text does not move the reader | `a_page_is_turned_with_the_keys_and_the_wheel` `a_person_who_scrolled_up_stays_where_they_read` |
| what an agent writes cannot steer the terminal | `what_an_agent_writes_cannot_steer_the_terminal` `control_and_bidi_characters_are_replaced` |

## The window

| Feature | Tests |
| :--- | :--- |
| every size is drawn; one with no room says so | `every_size_is_drawn_without_a_line_too_wide` `a_window_with_no_room_says_so_and_comes_back` `the_box_never_takes_the_whole_window` |
| what matters is in sight in every tile | `a_question_can_be_answered_in_every_tile` `the_chosen_entry_is_in_sight_in_every_tile` `the_chosen_thread_is_in_sight_in_every_tile` `a_narrow_window_says_what_other_threads_want` |
| the threads and the panel can be hidden | `the_panes_are_hidden_and_shown_again` |
| the active theme, on a terminal of its kind; light and dark | `a_palette_is_used_only_on_a_terminal_of_its_kind` `a_terminal_that_is_light_gets_the_light_colours` `every_ink_can_be_read_whatever_the_palette_says` |
| `NO_COLOR` | `without_colour_nothing_is_coloured` |
| `DOTFILES_NO_MOTION=1`: no moving sign, no count of seconds, no blinking | `nothing_moves_where_the_person_wants_no_motion` |

## `cost`

| Feature | Tests |
| :--- | :--- |
| the reports are those the Go program printed | `every_report_is_the_one_go_printed` |
| by agent, host, day, model or session, or one session | `a_report_has_a_row_for_each_thing_it_is_by` `a_session_is_found_by_the_beginning_of_its_id` `each_option_sets_its_own_value` `a_wrong_option_is_refused` |
| `--json` is `ai/cost-report.v1` | `a_report_as_json_is_the_one_the_schema_is_checked_with` |
| `--spend`, for the policy's budget | `what_was_spent_is_todays_and_the_sessions` `tokens_without_a_price_are_told_where_they_would_count` |
| `--runs`: runs, failures and the latest of them | `a_report_of_runs_says_how_they_went` `only_the_ten_latest_failures_are_shown` |
| list prices; a model without one is counted apart | `a_turn_costs_what_claude_code_says_it_cost` `each_codex_model_has_a_price` `a_model_nobody_listed_has_no_price` `a_model_without_a_price_is_never_shown_as_free` |
| the gateway's log and other agents' runs count | `the_gateways_logs_count_with_the_cost_they_give` `each_run_of_another_agent_is_a_session` |
| an index: only what was added is read | `only_what_was_added_is_read` `an_index_of_go_is_gone_on_from` `a_damaged_index_is_no_index` |

## `watch`

| Feature | Tests |
| :--- | :--- |
| it begins with the state files and follows the hooks | `a_watch_begins_with_the_state_files_and_follows_the_socket` `what_is_no_record_is_refused` |
| a line for each change; a blocked session notifies once | `a_change_is_printed_and_a_blocked_session_notifies_once` `a_session_notifies_again_after_thirty_seconds_or_once_it_was_gone` |
| one watch at a time, on a socket for its owner | `a_second_watch_leaves_the_first_alone` `a_socket_is_for_its_owner_and_goes_with_its_listener` `the_socket_goes_however_the_watch_ends` |
