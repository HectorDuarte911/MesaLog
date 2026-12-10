:- module(phase8_web_tests, []).

:- use_module(library(plunit)).
:- use_module(library(http/http_client)).
:- use_module('../src/web').
:- use_module('../src/engine').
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
    assert_games_endpoint(Base),
    assert_match_lifecycle(Base),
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
    format(atom(ScriptURL), '~w/app.js', [Base]),
    http_get(ScriptURL, Script, [status_code(200), value_string_as(string)]),
    sub_string(Script, _, _, _, "postMove").

:- end_tests(phase8_web).
