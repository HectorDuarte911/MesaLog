:- module(phase8_web_tests, []).

:- use_module(library(plunit)).
:- use_module(library(http/http_client)).
:- use_module('../src/web').
:- use_module('../src/engine').
:- use_module('../src/statistics').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 8, Subphase 1 and 2: visual web layer.
%
% The suite covers the two boundaries that matter for the web layer:
% - the pure conversion between Prolog states/moves and JSON-ready dicts;
% - the live HTTP surface, exercised against a real server on a free port.
%
% The HTTP test deliberately avoids fixed ports so it can run next to a manual
% development server without clashing.

ttt_board([[x, e, e], [e, o, e], [e, e, e]]).

c4_board([
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [red, e, e, e, e, e, e]
]).

reset_web_state :-
    web:clear_matches,
    statistics:clear_history.

controller_entry(Player, Controllers, Entry) :-
    once((member(Entry, Controllers), get_dict(player, Entry, Player))).

board_cell(Board, Row, Col, Value) :-
    RowIndex is Row - 1,
    ColIndex is Col - 1,
    nth0(RowIndex, Board, BoardRow),
    nth0(ColIndex, BoardRow, Value).

dict_row(Key, Value, Rows, Row) :-
    once((member(Row, Rows), get_dict(Key, Row, Value))).

play_move(Id, Row, Col) :-
    web:apply_move(Id, _{type: "place", row: Row, col: Col}, ok(_)).

play_scripted_ttt_win(Id) :-
    play_move(Id, 1, 1),
    play_move(Id, 2, 1),
    play_move(Id, 1, 2),
    play_move(Id, 2, 2),
    play_move(Id, 1, 3).

:- begin_tests(phase8_web).

% ---------------------------------------------------------------------------
% State payloads
% ---------------------------------------------------------------------------

test(nim_payload_exposes_heaps_and_total) :-
    web:state_payload(nim, nim_state([3, 4, 5], player1), Payload),
    get_dict(kind, Payload, heaps),
    get_dict(heaps, Payload, [3, 4, 5]),
    get_dict(total, Payload, 12),
    get_dict(current_player, Payload, player1).

test(ttt_payload_exposes_square_grid) :-
    ttt_board(Board),
    web:state_payload(tic_tac_toe, ttt_state(Board, x), Payload),
    get_dict(kind, Payload, grid),
    get_dict(rows, Payload, 3),
    get_dict(cols, Payload, 3),
    get_dict(board, Payload, Board).

test(c4_payload_exposes_gravity_grid) :-
    c4_board(Board),
    web:state_payload(connect_four, c4_state(Board, red), Payload),
    get_dict(kind, Payload, grid),
    get_dict(rows, Payload, 6),
    get_dict(cols, Payload, 7),
    get_dict(board, Payload, Board).

% ---------------------------------------------------------------------------
% Status views
% ---------------------------------------------------------------------------

test(ongoing_status_reports_player_to_move) :-
    ttt_board(Board),
    web:status_view(tic_tac_toe, ttt_state(Board, x), Status),
    get_dict(type, Status, ongoing),
    get_dict(player, Status, x).

test(finished_status_reports_result) :-
    c4_board(Board),
    [_FirstRow|RestRows] = Board,
    WinningBoard = [[red, red, red, red, e, e, e]|RestRows],
    web:status_view(connect_four, c4_state(WinningBoard, yellow), Status),
    get_dict(type, Status, finished),
    get_dict(result, Status, "win(red)").

% ---------------------------------------------------------------------------
% Move conversion
% ---------------------------------------------------------------------------

test(move_view_place_has_label) :-
    web:move_view(place(2, 3), View),
    get_dict(type, View, place),
    get_dict(row, View, 2),
    get_dict(col, View, 3),
    get_dict(label, View, "place(2,3)").

test(move_view_drop_has_label) :-
    web:move_view(drop(4), View),
    get_dict(type, View, drop),
    get_dict(col, View, 4),
    get_dict(label, View, "drop(4)").

test(move_view_remove_has_label) :-
    web:move_view(remove(2, 3), View),
    get_dict(type, View, remove),
    get_dict(heap, View, 2),
    get_dict(amount, View, 3),
    get_dict(label, View, "take 3 from heap 2").

test(move_from_json_accepts_strings_and_numbers) :-
    web:move_from_json(_{type: "place", row: 2, col: 3}, Move),
    assertion(Move == place(2, 3)).

test(move_from_json_parses_numeric_strings) :-
    web:move_from_json(_{type: "remove", heap: "2", amount: "1"}, Move),
    assertion(Move == remove(2, 1)).

test(move_from_json_round_trips_views) :-
    forall(member(Move, [place(2, 3), drop(4), remove(2, 3)]),
           ( web:move_view(Move, View),
             web:move_from_json(View, Back),
             assertion(Back == Move)
           )).

test(move_from_json_rejects_missing_type,
     [throws(error(missing_move_type(_), _))]) :-
    web:move_from_json(_{row: 1, col: 1}, _).

test(move_from_json_rejects_unknown_type,
     [throws(error(unsupported_move_type(hop, _), _))]) :-
    web:move_from_json(_{type: "hop"}, _).

% ---------------------------------------------------------------------------
% Match registry
% ---------------------------------------------------------------------------

test(create_match_returns_stored_view) :-
    web:clear_matches,
    web:create_match(tic_tac_toe, Id, View),
    assertion(atom(Id)),
    get_dict(id, View, Id),
    get_dict(game, View, tic_tac_toe),
    get_dict(move_count, View, 0),
    get_dict(status, View, Status),
    get_dict(type, Status, ongoing),
    get_dict(player, Status, x),
    web:match_view(Id, Again),
    get_dict(id, Again, Id).

test(create_match_seeds_empty_move_log) :-
    web:clear_matches,
    web:create_match(nim, _Id, View),
    get_dict(moves, View, []),
    get_dict(legal_moves, View, Legal),
    assertion(Legal \== []).

test(create_match_rejects_unknown_game,
     [throws(error(unknown_game(chess), _))]) :-
    web:create_match(chess, _Id, _View).

test(apply_move_advances_the_stored_match) :-
    web:clear_matches,
    web:create_match(tic_tac_toe, Id, _),
    web:apply_move(Id, _{type: "place", row: 1, col: 1}, Result),
    Result = ok(View),
    get_dict(move_count, View, 1),
    get_dict(status, View, Status),
    get_dict(player, Status, o),
    get_dict(moves, View, [Entry]),
    get_dict(player, Entry, x),
    get_dict(move, Entry, EntryMove),
    get_dict(label, EntryMove, "place(1,1)").

test(apply_move_rejects_illegal_move) :-
    web:clear_matches,
    web:create_match(tic_tac_toe, Id, _),
    web:apply_move(Id, _{type: "place", row: 1, col: 1}, ok(_)),
    web:apply_move(Id, _{type: "place", row: 1, col: 1}, Result),
    assertion(Result = error(cell_occupied(_, _))),
    web:match_view(Id, View),
    get_dict(move_count, View, 1).

test(apply_move_reports_unknown_match) :-
    web:clear_matches,
    web:apply_move("missing-match", _{type: "drop", col: 1}, Result),
    assertion(Result = error(unknown_match("missing-match"))).

test(game_catalog_lists_all_games) :-
    web:game_catalog(Games),
    length(Games, 3),
    findall(Id, (member(Game, Games), get_dict(id, Game, Id)), Ids),
    assertion(Ids == [nim, tic_tac_toe, connect_four]),
    forall(member(Game, Games),
           ( get_dict(id, Game, _),
             get_dict(name, Game, _),
             get_dict(kind, Game, _),
             get_dict(players, Game, _),
             get_dict(move_type, Game, _)
           )).

test(game_catalog_exposes_ai_options) :-
    reset_web_state,
    web:game_catalog(Games),
    forall(member(Game, Games),
           ( get_dict(ai, Game, AI),
             get_dict(algorithms, AI, Algorithms),
             get_dict(default_algorithm, AI, DefaultAlgorithm),
             memberchk(DefaultAlgorithm, Algorithms),
             get_dict(depths, AI, Depths),
             assertion(Depths \== []),
             get_dict(default_depth, AI, DefaultDepth),
             memberchk(DefaultDepth, Depths),
             get_dict(default_heuristic, AI, DefaultHeuristic),
             get_dict(heuristics, AI, Options),
             memberchk(_{id: DefaultHeuristic, kind: _, label: _}, Options)
           )).

% ---------------------------------------------------------------------------
% AI controllers and explanations
% ---------------------------------------------------------------------------

test(create_match_accepts_ai_controllers) :-
    reset_web_state,
    web:create_match(tic_tac_toe,
        [x-human, o-ai(alpha_beta, 2, profile(balanced))], Id, View),
    assertion(atom(Id)),
    get_dict(controllers, View, Controllers),
    controller_entry(o, Controllers, OEntry),
    get_dict(type, OEntry, ai),
    get_dict(algorithm, OEntry, alpha_beta),
    get_dict(depth, OEntry, 2),
    get_dict(heuristic, OEntry, balanced),
    get_dict(heuristic_label, OEntry, "balanced profile"),
    get_dict(label, OEntry, Label),
    assertion(Label \== "").

test(create_match_fills_missing_players_with_human) :-
    reset_web_state,
    web:create_match(nim, [player1-ai(alpha_beta, 2)], _, View),
    get_dict(controllers, View, Controllers),
    controller_entry(player2, Controllers, Entry),
    get_dict(type, Entry, human).

test(create_match_rejects_ai_heuristic_for_wrong_game,
     [throws(error(invalid_heuristic(connect_four, _), _))]) :-
    reset_web_state,
    web:create_match(connect_four,
        [red-ai(alpha_beta, 2, profile(nim_control)), yellow-human], _, _).

test(create_match_rejects_invalid_algorithm,
     [throws(error(invalid_algorithm(random_search), _))]) :-
    reset_web_state,
    web:create_match(tic_tac_toe, [x-ai(random_search), o-human], _, _).

test(apply_move_returns_accepted_explanation) :-
    reset_web_state,
    web:create_match(tic_tac_toe, Id, _),
    web:apply_move(Id, _{type: "place", row: 1, col: 1}, Result),
    Result = ok(View),
    get_dict(explanation, View, Explanation),
    get_dict(type, Explanation, accepted),
    get_dict(move, Explanation, MoveView),
    get_dict(label, MoveView, "place(1,1)"),
    get_dict(message, Explanation, Message),
    assertion(Message \== "").

test(apply_move_rejects_browser_move_on_ai_turn) :-
    reset_web_state,
    web:create_match(tic_tac_toe,
        [x-ai(alpha_beta, 2, profile(balanced)), o-human], Id, _),
    web:apply_move(Id, _{type: "place", row: 1, col: 1}, Result),
    assertion(Result = error(not_human_turn(x, _))).

test(apply_ai_move_rejects_ai_call_on_human_turn) :-
    reset_web_state,
    web:create_match(tic_tac_toe, Id, _),
    web:apply_ai_move(Id, Result),
    assertion(Result = error(not_ai_turn(x, human))).

test(apply_ai_move_selects_and_explains) :-
    reset_web_state,
    web:create_match(tic_tac_toe,
        [x-human, o-ai(alpha_beta, 2, profile(balanced))], Id, _),
    web:apply_move(Id, _{type: "place", row: 1, col: 1}, ok(_)),
    web:apply_ai_move(Id, Result),
    Result = ok(View, Explanation),
    get_dict(status, View, Status),
    get_dict(type, Status, ongoing),
    get_dict(player, Status, x),
    get_dict(explanation, View, ViewExplanation),
    get_dict(type, ViewExplanation, selected_move),
    get_dict(algorithm, ViewExplanation, alpha_beta),
    get_dict(depth, ViewExplanation, 2),
    get_dict(heuristic, ViewExplanation, balanced),
    get_dict(move, ViewExplanation, MoveView),
    get_dict(type, MoveView, place),
    get_dict(type, Explanation, selected_move),
    get_dict(message, Explanation, Message),
    assertion(Message \== "").

% ---------------------------------------------------------------------------
% Statistics and replay
% ---------------------------------------------------------------------------

test(web_moves_are_recorded_in_replay_frames) :-
    reset_web_state,
    web:create_match(tic_tac_toe, Id, _),
    web:apply_move(Id, _{type: "place", row: 1, col: 1}, ok(_)),
    web:apply_move(Id, _{type: "place", row: 2, col: 2}, ok(_)),
    web:replay_view(Id, Replay),
    get_dict(frames, Replay, [Frame0, Frame1, Frame2]),
    get_dict(step, Frame0, 0),
    get_dict(label, Frame0, "Initial position"),
    get_dict(step, Frame1, 1),
    get_dict(player, Frame1, x),
    get_dict(move, Frame1, Move1),
    get_dict(label, Move1, "place(1,1)"),
    get_dict(step, Frame2, 2),
    get_dict(player, Frame2, o),
    get_dict(state, Frame2, State2),
    get_dict(board, State2, Board2),
    board_cell(Board2, 1, 1, x),
    board_cell(Board2, 2, 2, o).

test(web_history_lists_recorded_matches) :-
    reset_web_state,
    web:create_match(tic_tac_toe, Id, _),
    web:apply_move(Id, _{type: "place", row: 1, col: 1}, ok(_)),
    web:history_view([Row]),
    get_dict(id, Row, Id),
    get_dict(game, Row, tic_tac_toe),
    get_dict(status, Row, ongoing),
    get_dict(result, Row, "ongoing"),
    get_dict(move_count, Row, 1).

test(statistics_summarizes_completed_web_match) :-
    reset_web_state,
    web:create_match(tic_tac_toe, Id, _),
    play_scripted_ttt_win(Id),
    web:match_view(Id, View),
    get_dict(status, View, Finished),
    get_dict(type, Finished, finished),
    get_dict(result, Finished, "win(x)"),
    web:replay_view(Id, Replay),
    get_dict(result, Replay, "win(x)"),
    get_dict(frames, Replay, Frames),
    length(Frames, 6),
    web:statistics_view(Stats),
    get_dict(totals, Stats, Totals),
    get_dict(matches, Totals, 1),
    get_dict(completed, Totals, 1),
    get_dict(draws, Totals, 0),
    get_dict(moves, Totals, 5),
    get_dict(games, Stats, [GameRow]),
    get_dict(game, GameRow, tic_tac_toe),
    get_dict(completed, GameRow, 1),
    get_dict(wins, GameRow, 1),
    get_dict(moves, GameRow, 5),
    get_dict(players, Stats, PlayerRows),
    dict_row(player, x, PlayerRows, XRow),
    get_dict(games, XRow, 1),
    get_dict(wins, XRow, 1),
    get_dict(losses, XRow, 0),
    dict_row(player, o, PlayerRows, ORow),
    get_dict(games, ORow, 1),
    get_dict(wins, ORow, 0),
    get_dict(losses, ORow, 1),
    get_dict(controllers, Stats, ControllerRows),
    dict_row(type, human, ControllerRows, HumanRow),
    get_dict(type, HumanRow, human),
    get_dict(games, HumanRow, 2),
    get_dict(wins, HumanRow, 1),
    get_dict(losses, HumanRow, 1),
    get_dict(draws, HumanRow, 0).

% ---------------------------------------------------------------------------
% HTTP surface
% ---------------------------------------------------------------------------

test(http_api_round_trip) :-
    web:clear_matches,
    web:stop,
    setup_call_cleanup(
        web:start(Port),
        http_exercise(Port),
        web:stop),
    !.

http_exercise(Port) :-
    format(atom(Base), 'http://localhost:~w', [Port]),
    statistics:clear_history,
    web:clear_matches,
    assert_games_endpoint(Base),
    assert_match_lifecycle(Base),
    assert_ai_and_insights(Base),
    assert_static_shell(Base).

assert_games_endpoint(Base) :-
    format(atom(URL), '~w/api/games', [Base]),
    http_get(URL, Body, [json_object(dict), value_string_as(atom), status_code(200)]),
    get_dict(ok, Body, true),
    get_dict(games, Body, Games),
    length(Games, 3).

assert_match_lifecycle(Base) :-
    format(atom(CreateURL), '~w/api/match', [Base]),
    http_post(CreateURL, json(_{game: connect_four}), Created,
              [json_object(dict), value_string_as(atom), status_code(201)]),
    get_dict(id, Created, Id),
    get_dict(match, Created, CreatedView),
    get_dict(move_count, CreatedView, 0),
    format(atom(MoveURL), '~w/api/match/~w/move', [Base, Id]),
    http_post(MoveURL, json(_{type: "drop", col: 4}), Moved,
              [json_object(dict), value_string_as(atom), status_code(200)]),
    get_dict(match, Moved, MovedView),
    get_dict(move_count, MovedView, 1),
    get_dict(status, MovedView, MovedStatus),
    get_dict(player, MovedStatus, yellow),
    format(atom(StateURL), '~w/api/match/~w', [Base, Id]),
    http_get(StateURL, State, [json_object(dict), value_string_as(atom), status_code(200)]),
    get_dict(match, State, StateView),
    get_dict(move_count, StateView, 1),
    http_post(MoveURL, json(_{type: "drop", col: 99}), Rejected,
              [json_object(dict), value_string_as(atom), status_code(400)]),
    get_dict(ok, Rejected, false),
    get_dict(error, Rejected, _),
    format(atom(MissingURL), '~w/api/match/not-a-real-match', [Base]),
    http_get(MissingURL, Missing,
             [json_object(dict), value_string_as(atom), status_code(404)]),
    get_dict(ok, Missing, false).

assert_static_shell(Base) :-
    format(atom(RootURL), '~w/', [Base]),
    http_get(RootURL, Shell, [status_code(200), value_string_as(string)]),
    sub_string(Shell, _, _, _, "MesaLog"),
    sub_string(Shell, _, _, _, "Engine insight"),
    sub_string(Shell, _, _, _, "setup-dialog"),
    format(atom(ScriptURL), '~w/app.js', [Base]),
    http_get(ScriptURL, Script, [status_code(200), value_string_as(string)]),
    sub_string(Script, _, _, _, "postMove"),
    sub_string(Script, _, _, _, "runAiTurn"),
    sub_string(Script, _, _, _, "openInsights"),
    sub_string(Script, _, _, _, "renderReplay").

% assert_ai_and_insights(+Base)
% Exercises the AI turn endpoint, the human/AI turn guards, explanations,
% replay frames, aggregate statistics, and the history list over HTTP.
assert_ai_and_insights(Base) :-
    web:clear_matches,
    statistics:clear_history,
    format(atom(CreateURL), '~w/api/match', [Base]),
    http_post(CreateURL,
              json(_{game: tic_tac_toe,
                     controllers: _{x: _{type: "human"},
                                    o: _{type: "ai",
                                          algorithm: "alpha_beta",
                                          depth: 2,
                                          heuristic: "balanced"}}}),
              Created,
              [json_object(dict), value_string_as(atom), status_code(201)]),
    get_dict(id, Created, Id),
    get_dict(match, Created, CreatedView),
    get_dict(controllers, CreatedView, Controllers),
    controller_entry(o, Controllers, OController),
    get_dict(type, OController, ai),
    get_dict(algorithm, OController, alpha_beta),
    get_dict(depth, OController, 2),
    format(atom(MoveURL), '~w/api/match/~w/move', [Base, Id]),
    http_post(MoveURL, json(_{type: "place", row: 1, col: 1}), HumanMove,
              [json_object(dict), value_string_as(atom), status_code(200)]),
    get_dict(match, HumanMove, HumanView),
    get_dict(explanation, HumanView, HumanExplanation),
    get_dict(type, HumanExplanation, accepted),
    http_post(MoveURL, json(_{type: "place", row: 2, col: 2}), RejectedHuman,
              [json_object(dict), value_string_as(atom), status_code(400)]),
    get_dict(error, RejectedHuman, _),
    format(atom(AiURL), '~w/api/match/~w/ai', [Base, Id]),
    http_post(AiURL, json(_{}), AiMove,
              [json_object(dict), value_string_as(atom), status_code(200)]),
    get_dict(match, AiMove, AiView),
    get_dict(explanation, AiView, AiExplanation),
    get_dict(type, AiExplanation, selected_move),
    get_dict(algorithm, AiExplanation, alpha_beta),
    get_dict(depth, AiExplanation, 2),
    get_dict(heuristic, AiExplanation, balanced),
    get_dict(move, AiExplanation, AiMoveView),
    get_dict(type, AiMoveView, place),
    http_post(AiURL, json(_{}), RejectedAi,
              [json_object(dict), value_string_as(atom), status_code(400)]),
    get_dict(error, RejectedAi, _),
    format(atom(ReplayURL), '~w/api/match/~w/replay', [Base, Id]),
    http_get(ReplayURL, ReplayBody,
             [json_object(dict), value_string_as(atom), status_code(200)]),
    get_dict(replay, ReplayBody, Replay),
    get_dict(frames, Replay, Frames),
    length(Frames, 3),
    format(atom(StatsURL), '~w/api/statistics', [Base]),
    http_get(StatsURL, StatsBody,
             [json_object(dict), value_string_as(atom), status_code(200)]),
    get_dict(statistics, StatsBody, Stats),
    get_dict(totals, Stats, Totals),
    get_dict(matches, Totals, 1),
    get_dict(completed, Totals, 0),
    get_dict(moves, Totals, 2),
    format(atom(HistoryURL), '~w/api/history', [Base]),
    http_get(HistoryURL, HistoryBody,
             [json_object(dict), value_string_as(atom), status_code(200)]),
    get_dict(matches, HistoryBody, [HistoryRow]),
    get_dict(id, HistoryRow, Id),
    get_dict(move_count, HistoryRow, 2),
    % Select values from the setup form are JSON strings; a string depth must
    % normalize to an integer controller option.
    http_post(CreateURL,
              json(_{game: connect_four,
                     controllers: _{red: _{type: "ai",
                                          algorithm: "alpha_beta",
                                          depth: "2",
                                          heuristic: "balanced"},
                                    yellow: _{type: "human"}}}),
              StringDepthCreated,
              [json_object(dict), value_string_as(atom), status_code(201)]),
    get_dict(match, StringDepthCreated, StringDepthView),
    get_dict(controllers, StringDepthView, StringControllers),
    controller_entry(red, StringControllers, RedController),
    get_dict(depth, RedController, 2),
    get_dict(algorithm, RedController, alpha_beta),
    get_dict(heuristic, RedController, balanced).

:- end_tests(phase8_web).
