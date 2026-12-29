# dot-ai-tui feature matrix

Every user-visible feature of the `dot ai` cockpit, the test(s) that pin
it, and the fuzz/benchmark harness that exercises it.
`TestFeatureMatrixComplete` parses this file and fails if any named test
function does not exist; `TestFeatureMatrixCoversEveryFuzzAndBenchmark`
fails if a `Fuzz*` or `Benchmark*` function is missing from the table.
Keep the last column a list of backticked function names.

## Process and environment

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| process | Full-screen cockpit starts (alt-screen) and returns on a headless terminal | `dot-ai-tui` | `TestRunNoTTY` |
| process | Prints its version and exits, without a terminal | `dot-ai-tui --version` | `TestRunVersion` |
| process | Run errors print `dot-ai-tui: <err>` and exit 1 | `main()` via the `exit` seam | `TestMainErrorExit` `BenchmarkMainSnapshot` |
| env | Colours read at 4.5:1 or better on light and dark backgrounds; text keeps the terminal's foreground | always | `TestThemeContrast` |
| env | `DOT_AI_SNAPSHOT=1` prints one frame (`COLUMNS`×`LINES`, default 100×28) with a sample transcript and open palette | CI / previews | `TestRunSnapshot` `TestCoverageGaps3` `BenchmarkRunSnapshot` `BenchmarkRenderSnapshot` |
| env | `DOT_AI_SPLASH=1` previews the empty-state splash instead | with `DOT_AI_SNAPSHOT` | `TestRenderSnapshotSplash` |
| env | `DOT_AI_HOST` / `DOT_AI_PORT` locate the gateway (default `127.0.0.1:3456`) | health check | `TestGatewayBaseReadsTheEnvironment` `TestGatewayURL` `FuzzGatewayURL` `BenchmarkGatewayURL` `BenchmarkGatewayBase` `BenchmarkEnvOr` |
| env | `XDG_DATA_HOME` (else `~/.local/share`) locates `dotfiles-ai.db` | cost + recent runs | `TestDBPath` `BenchmarkDbPath` |
| env | `XDG_STATE_HOME` (else `~/.local/state`) locates the saved session | `/save`, `/resume` | `TestSessionPersistence` `TestSessionPathDefault` `BenchmarkSessionPath` |
| env | `CLAUDE_CONFIG_DIR` / `CODEX_HOME` (else `~/.claude`, `~/.codex`) locate session transcripts | ⁵sessions | `TestNewSessionScannerHonoursConfigDirs` |
| sessions | Claude and Codex transcripts folded into one row each: state, project, branch, model, context, tokens | 2s tick, off the UI goroutine | `TestScanClaudeSessionFoldsMetadataAndTokens` `TestScanClaudeStateFollowsTheTurn` `TestScanCodexSessionTailsAppendedLines` |
| sessions | Files are tailed: partial lines held, truncation re-read, large files tail-read, stale files dropped, directories re-listed every 10s | each scan | `TestScanHoldsAnUnterminatedLineUntilItCompletes` `TestScanRereadsATruncatedFile` `TestScanTailReadsLargeFiles` `TestScanDropsFilesThatLeaveTheWindow` `TestScanListsDirectoriesOnlyEveryRelist` `TestScanSkipsOldFilesSubagentsAndMissingRoots` |
| sessions | ⁵sessions table filtered to the selected agent, fields sanitised | View | `TestRenderSessionRowsFiltersAndSanitises` `TestSessionsMsgStoresAndRearmsTheTick` |

## Agent watch (`dot ai status --watch`)

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| watch | `dot-ai-tui watch` owns `<runtime>/dot/agent-events.sock` (0600, dir 0700): `$XDG_RUNTIME_DIR`, else `$TMPDIR`, as the hook looks | `dot ai status --watch` | `TestRunDispatchesWatch` `TestAgentDirsFollowTheHook` `TestListenAgentsMakesAPrivateSocket` `TestRunWatchWithoutARuntimeDir` |
| watch | One watch at a time; a socket left by a dead one is replaced; a path that cannot be a socket is an error | start | `TestRunWatchWhenOneIsAlreadyRunning` `TestListenAgentsReplacesADeadSocket` `TestListenAgentsErrors` |
| watch | Seeds the table from the hook's state files (last 24 h, gone sessions left out), then folds in each datagram until SIGINT/SIGTERM, removing the socket | start, each event | `TestLoadAgentStatesKeepsLiveRecentSessions` `TestRunWatchSeedsFromStateFilesAndFoldsDatagrams` `TestWatchSignalsCloseTheSocket` `TestAgentTableFoldsRecordsAndDropsGoneSessions` |
| watch | Only agent-event.v1 records with plain ids, a known state and an RFC 3339 time are taken | each datagram | `TestParseAgentEventAcceptsWhatTheHookWrites` `TestParseAgentEventRefusesWhatIsNotARecord` `FuzzParseAgentEvent` |
| watch | A change of state prints one line (time, agent, state, project, session), control characters stripped | each change | `TestHandlePrintsChangesAndNotifiesOnceWhenBlocked` `TestHandleCleansTheProjectName` `BenchmarkWatchHandle` |
| watch | A session becoming blocked posts a desktop notification (permission or question), at most once per session per 30 s, the notifier reaped | into `blocked` | `TestNotifyDueDebouncesEachSession` `TestBlockedReasonNamesAPermissionPrompt` `TestAgentNotifyRunsTheNotifier` |

## Cost (`dot ai cost show`)

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| cost | `dot-ai-tui cost` reports spend per agent, host, day, model or session, or one session by model (id or unique prefix), over `--days N` (`--since N`); `--json` prints `ai/cost-report.v1` | `dot ai cost show` | `TestRunDispatchesCost` `TestCostByAgent` `TestCostByDayHostAndModel` `TestCostOfOneSession` `TestCostJSON` `TestCostJSONGolden` `TestCostBadUsage` `TestCostWithNoTranscripts` |
| cost | Prices are API list prices per model (Claude: cache writes 1.25x/2x, per-model reads, long prompts, fast mode, US-only inference; Codex: cached input, long context); a model with no price is counted apart, not guessed | each request | `TestClaudeCostMatchesClaudesOwnFigure` `TestSonnet55CostMatchesClaudesOwnFigure` `TestClaudeCachePricesPerModel` `TestLongPromptsAndFastModeCostMore` `TestCodexPrices` `TestUnknownModelsAreNotPriced` |
| cost | Claude transcripts are priced per message (a message repeated per content block counts once; subagents join their session); Codex rollouts by what their cumulative totals grew | each transcript line | `TestClaudeTranscriptIsPricedPerDayAndModel` `TestCodexRolloutIsPricedFromItsTotals` |
| cost | Claude Code's own cost-state counts where it reports more than the run's transcripts logged | a `cost-state` entry | `TestCostStateAddsWhatTheTranscriptDidNotLog` `TestCostStateCoveredByTheTranscriptAddsNothing` `TestARepeatedMessageIsStampedOnce` `TestABadCostStateIsIgnored` |
| cost | An index in `$XDG_CACHE_HOME/dot/ai/cost-index.json` (0600) keeps each file's offset, so a run reads only what was appended; a rewritten file is read again, a bad cache rebuilt | each run | `TestIndexReadsOnlyWhatWasAppended` `TestARewrittenTranscriptIsReadAgain` `TestOldAndUnreadableFilesAreLeftOut` |
| cost | The gateway's usage logs (`usage*.jsonl`, set-aside ones included) count at the CLI's own cost per request, else the model's price | each request | `TestGatewayLogIsCounted` |
| cost | Other delegates' runs in the run log (`dotfiles-ai.db`) count, one session each; Claude and Codex runs there are left to their transcripts | each run | `TestRunLogDelegatesAreCounted` `TestNoRunLogIsNoRows` `TestSinceIsDays` |
| cost | Token counts of a billion and more read as `1.5B` | any table | `TestHumanTokCountsBillions` |
| cost | `--tsv` prints `agent/session<TAB>usd` per group, for `dot ai status`'s COST column | `dot ai status` | `TestCostTSV` |
| cost | `--spend AGENT/SESSION` prints today's cost across every session and that session's own, for the policy's `[budget]` | each prompt, with a budget | `TestCostSpend` |

## Data gathering

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| refresh | Installed tools detected on `PATH` | start, `c`/`r`, after shell-outs | `TestRefresh` `TestRefreshReplacesTheSamples` `BenchmarkRefresh` `BenchmarkExecDone` |
| refresh | Gateway health chip (`● host:port` / `○ gateway off`) | `GET /health` contains `healthy` | `TestRefresh` `TestRenderChrome` `TestRenderPaths` |
| agents | Header chip `3 agents · 1 blocked`: the sessions `dot ai status` lists, from the hook's state files (no daemon); red while one is blocked, absent with none | start, every session tick | `TestLoadAgentsCountsTheSessionsDotAiStatusLists` `TestHeaderShowsTheAgentCountAndNamesBlocked` `TestTheSessionTickReloadsTheAgentCount` |
| refresh | Today's spend from sqlite (`$0.00` when absent) | `runs` table | `TestRefresh` `TestRefreshWithoutARunLog` `TestSqlite` `BenchmarkSqliteMissingDB` |
| refresh | Last 8 runs listed for the splash | `runs` table | `TestRefresh` `TestSplash` |
| refresh | sqlite3 output scrubbed of `~/.sqliterc` meta lines | `.timer`, `Run Time:` | `TestSqliteDropsMetaLines` `TestFilterSqliteOutput` `FuzzFilterSqliteOutput` `BenchmarkFilterSqliteOutput` |
| refresh | Recent-run rows from the db are sanitised; the `/health` body is read through a 4 KiB cap | crafted db row, oversized body | `TestRefreshCleansRecentRows` `TestRefreshHealthBodyIsBounded` |
| refresh | Missing DB or invalid SQL yields empty | error paths | `TestSqlite` `TestCoverageGaps2` |

## Roster pane (focus `roster`)

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| roster | Key bindings `up`/`k` and `down`/`j` move the cursor (clamped) | keyboard | `TestCursorBounds` `TestUpdateRoster` `FuzzModelKeys` `BenchmarkUpdateRoster` `BenchmarkModelUpdateKeyRoster` |
| roster | Key binding `enter` opens the tool's native session (`dot ai start <tool>`) | keyboard | `TestRosterHotkeys` `TestEnterRunsTheSelectedEcosystemAction` `BenchmarkDotExec` |
| roster | `x` arms a SIGTERM for the selected tool's own busiest process; a second `x` within 5s sends it after re-checking the PID's start time and program; other keys cancel; never falls back to another tool | keyboard | `TestKillNeedsASecondPressAndTargetsTheSelectedTool` `TestKillNeverFallsBackToAnotherTool` `TestKillIsCancelledByAnyOtherKey` `TestKillArmExpires` `TestKillRefusesAReusedOrVanishedPID` `TestKillReportsSignalErrors` |
| roster | Key binding `tab` jumps to the chat input | keyboard | `TestUpdateMsgs` |
| roster | Key binding `/` opens the input pre-filled with `/`; `p` opens it empty | keyboard | `TestRosterHotkeys` |
| roster | Key binding `r` refreshes (status `refreshing…`); `c` / `v` / `d` jump to corralctl / passmcp / draft | keyboard | `TestRosterHotkeys` |
| roster | Key binding `i` installs the selected tool (`dot ai install <tool>`) | keyboard | `TestRosterHotkeys` |
| roster | Key binding `m` cycles the model override (default → opus → sonnet → haiku) | keyboard | `TestModelPicker` `TestModelCycle` `FuzzModelCycle` `BenchmarkNextModel` `BenchmarkModelLabel` |
| roster | Key binding `s` starts the gateway, or stops it when it is up | keyboard | `TestRosterHotkeys` |
| roster | Key bindings `q`/`esc` quit | keyboard | `TestQuitKeys` |
| roster | Key binding `ctrl+c` quits from any pane | keyboard | `TestUpdateMsgs` |
| roster | Roster grouped by role with install dots, windowed to the panel height | View | `TestRenderChrome` `TestRenderPaths` `TestWindowRows` `FuzzWindowRows` `BenchmarkWindowRows` |

## Chat input (focus `input`)

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| input | Typing edits the prompt (2000-char limit) | keyboard | `TestUpdateInput` `BenchmarkUpdateInput` `BenchmarkModelUpdateKeyInput` |
| input | Key binding `enter` sends the prompt to `dot ai <tool> [--style s]` and streams the reply | keyboard | `TestEnterSendsOnePromptAtATime` `TestStartStreamAndExec` `BenchmarkStartStream` `BenchmarkWaitForChunk` |
| input | Empty prompt is a no-op; sending while a reply is running is ignored | keyboard | `TestEnterSendsOnePromptAtATime` |
| input | Key binding `esc` returns to the roster (closes the palette first) | keyboard | `TestUpdateInput` |
| input | Key binding `tab` returns to the roster, or completes the open palette | keyboard | `TestUpdateMsgs` `TestPaletteKeysMoveTheSelection` |
| input | Streaming: chunks append live, `done` trims and persists the turn | `streamMsg` | `TestUpdateMsgs` `BenchmarkModelUpdateStream` |
| input | Streaming: control characters and bidi overrides in a reply become U+FFFD before highlighting; a rune split across reads stays whole | `streamMsg` | `TestStreamChunkStripsTerminalEscapes` `TestStartStreamStripsTerminalEscapes` `TestPumpChunksKeepsRunesWhole` `TestPumpChunksFlushesTruncatedRune` `TestCleanReplacesControlAndBidi` `FuzzRenderTranscript` |
| input | Streaming: empty reply shows an install/auth hint | `streamMsg` | `TestUpdateMsgs` |
| input | Streaming: a failed turn is surfaced as an `error:` line in the error colour, not highlighted as a reply | `streamMsg` err | `TestUpdateMsgs` `TestErrorLineStyled` |
| input | Streaming: pipe/start failures surface as errors | `startStream` | `TestStartStreamAndExec` `TestStartStreamPipeError` |
| input | Spinner ticks only while a reply is running | `spinner.TickMsg` | `TestUpdateMsgs` `BenchmarkModelUpdateSpinner` |
| input | Desktop notification after a reply that took ≥ 8 s (osascript with the text as arguments / notify-send) | `streamMsg` done | `TestNotifyAndDoneHook` `TestNotifyCmdPlatforms` `BenchmarkNotify` `BenchmarkNotifyCmd` |
| input | Multi-turn context flattened into each one-shot prompt | send | `TestBuildPrompt` `FuzzBuildPrompt` `BenchmarkBuildPrompt` |
| input | Model override exported as `ANTHROPIC_MODEL`; `DOT_AI_RAW=1` suppresses banners | send | `TestStartStreamAndExec` |

## `/` command palette

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| palette | Opens when the input starts with `/`; lists cockpit + tool-specific commands | typing | `TestPalette` `FuzzPalette` `BenchmarkPalette` |
| palette | Prefix filtering; cockpit labels shadow duplicate tool labels | typing | `TestPalette` |
| palette | Key bindings `up`/`ctrl+p` and `down`/`ctrl+n` move the selection | keyboard | `TestPaletteKeysMoveTheSelection` |
| palette | Key binding `tab` completes the selected command | keyboard | `TestPaletteKeysMoveTheSelection` |
| palette | Key binding `enter` runs a cockpit command or opens the tool session for a native one | keyboard | `TestPaletteEnterRunsTheSelectedCommand` |
| palette | Rendered rows (≤ 8) with `→ <tool> session` hints | View | `TestRenderPaths` `TestRenderPaletteMarksTheSelectedRow` `BenchmarkRenderPalette` `BenchmarkModelViewPalette` |

## Slash commands

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| slash | `/help`, `/?` list the commands | chat | `TestHandleSlashAll` `TestSlashCommandEffects` `FuzzHandleSlash` `BenchmarkHandleSlash` |
| slash | `/model` shows the choices; `/model <name>` sets; `/model default` or `off` clears | chat | `TestModelPicker` |
| slash | `/style <name>` sets the steering style; `/style` or `/style off` clears | chat | `TestSlashCommands` `TestHandleSlashAll` `TestSlashCommandEffects` |
| slash | `/tool <name>` selects a roster tool; unknown names are reported | chat | `TestSlashCommands` `TestHandleSlashAll` `TestSlashCommandEffects` |
| slash | `/save` persists the transcript; `/resume` restores it (or reports none) | chat | `TestSaveAndResumeCommands` `TestSlashSettingsChangeTheSession` `BenchmarkSaveSession` `BenchmarkLoadSession` |
| slash | `/clear` empties the transcript | chat | `TestSlashCommands` `TestHandleSlashAll` |
| slash | `/serve` starts the gateway; `/cost` opens the spend report | chat | `TestHandleSlashAll` `TestSlashCommandEffects` |
| slash | `/exit`, `/quit`, `/q` quit | chat | `TestHandleSlashAll` |
| slash | Unknown commands get a `/help` hint | chat | `TestHandleSlashAll` `TestSlashCommandEffects` |

## Rendering

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| view | `loading dot ai…` placeholder before sizing, below 40×12, or with no roster | View | `TestViewNeverPanics` `TestRenderPaths` `BenchmarkModelView` `BenchmarkModelUpdateResize` `BenchmarkModelUpdateRefresh` `BenchmarkNewModel` `BenchmarkModelInit` |
| view | Header: logo, tagline, model/style chips, gateway + cost chips (gap clamps on narrow terminals) | View | `TestRenderChrome` `TestModelPicker` `TestCoverageGaps2` |
| view | Left pane width 18..26, right pane fills the rest | resize | `TestPaneWidths` `BenchmarkLeftWidth` `BenchmarkRightWidth` |
| view | Focused pane gets the violet border | focus | `TestRenderPaths` |
| view | Splash (wordmark, pitch, quick keys) with up to 3 recent runs when the chat is empty | View | `TestSplash` `TestEmptyTranscriptShowsRecentRunsUnderTheSplash` `BenchmarkSplash` `BenchmarkRenderTranscriptSplash` |
| view | Splash survives a panel too short for the recent block | tiny terminal + palette | `TestRenderTranscriptTinyHeightWithRecent` `FuzzRenderTranscript` |
| view | Splash clamps a zero or negative height | tiny terminal | `TestSplashClampsNegativeHeight` |
| view | Transcript returns exactly `max(h,1)` physical rows whatever the author or body contains | any transcript | `TestRenderTranscriptRowContract` `FuzzRenderTranscript` |
| view | A resumed session cannot overflow the terminal it was sized for | `/resume` of an arbitrary session.json | `TestResumedSessionCannotOverflow` |
| view | Transcript pinned to the bottom, exactly `h` lines, wrapped prose | View | `TestCoverageGaps2` `TestCoverageGaps4` `TestCoverageGaps5` `TestCoverageGaps6` `BenchmarkRenderTranscript` |
| view | Fenced code syntax-highlighted with chroma; prose untouched | View | `TestHighlightCode` `TestHighlightFallback` `FuzzHighlight` `BenchmarkHighlight` `BenchmarkHighlightProse` |
| view | Fence language tags validated and memoised (no render stall on hostile tags) | View | `TestResolveLang` `TestHighlightHugeLangTag` `BenchmarkResolveLang` |
| view | Footer keybar switches with focus; status message prefixes it | View | `TestFooterListsTheKeysOfTheFocusedPane` |
| view | `thinking…` spinner replaces the input while a reply streams | View | `TestRenderPaths` |

## Persistence and helpers

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| session | Session JSON round-trips; corrupt files load as empty | `/save`, `/resume` | `TestSessionPersistence` `TestParseSessionMalformed` `FuzzParseSession` `BenchmarkParseSession` |
| session | A resumed session cannot inject terminal escapes or bidi overrides | `/resume` of a crafted session.json | `TestParseSessionStripsTerminalEscapes` `FuzzParseSession` |
| session | Unwritable state dir is a silent no-op | `/save` | `TestSaveSessionUnwritable` |
| session | A failed encode leaves the saved session untouched | `/save` | `TestSaveSessionMarshalFailure` |
| helpers | `clampi`, `windowRows`, `nowUnix`, `execDone` | internal | `TestPureHelpers` `TestWindowRows` `TestCoverageGaps4` `BenchmarkClampi` `BenchmarkNowUnix` |

## Documentation examples

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| docs | Runnable examples for the helper surface | `go test` | `Example_buildPrompt` `Example_highlight` `Example_resolveLang` `Example_windowRows` `Example_nextModel` `Example_filterSqliteOutput` `Example_parseSession` `Example_gatewayURL` `Example_clampi` |

## Ecosystem & btop Telemetry

| Area | Feature | Trigger | Tests |
| :--- | :--- | :--- | :--- |
| telemetry | 2×4 Braille (`U+2800..U+28FF`) sparklines and meter bars from sampled CPU and memory, blank until the first sample | `renderBrailleSparkline`, `renderMeterBar` | `TestBrailleSparkline` `TestMeterBar` `BenchmarkRenderBrailleSparkline` |
| telemetry | Every figure is sampled; energy and carbon (SCI) read `n/a` and are stored as NULL until something measures them | `renderBtopDeck`, `formatBtopBar`, `--log-event` | `TestDeckShowsNoInventedEnergy` `TestCPUFiguresAreTheSampledValues` `TestLogEventCLI` `BenchmarkFormatBtopBar` |
| telemetry | Shannon action-entropy loop circuit-breaker | `computeActionEntropy` | `TestComputeActionEntropy` |
| ecosystem | `corralctl`, `passmcp` 9-phase security posture, and `draft` provenance Control Centres, with green split-stage shown as detected (ollama and draft installed) (`c`, `v`, `d`, `b`, `1-6`, `/eco`, `/top`, `/corral`, `/mcp`, `/draft`) | `sampleEcosystem`, `formatBtopBar`, `renderBtopDeck`, `renderEcosystemControlCentre` | `TestParseCorralState` `TestParsePassMCPReport` `TestParseDraftProvenance` `TestSampleEcosystemAndFormatBtopBar` `TestCorralStateCountsEachRepoOnce` `TestBtopDeckAndControlCentre` `TestActionAndDeckKeys` `TestActionResultFillsTheConsole` `TestAgentActionsLeaveTheConsole` `TestProcessTable` `TestControlCentreFollowsTheSelectedTool` `TestGreenSplitStageIsDetectedNotToggled` `TestActionLabelsMatchTheirCommands` |

