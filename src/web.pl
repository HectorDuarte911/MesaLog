:- module(web, [
    start/1,
    stop/0,
    serve/1,
    create_match/3,
    match_view/2,
    apply_move/3,
    game_catalog/1,
    game_name/2,
    game_players/2,
    state_payload/3,
    status_view/3,
    move_view/2,
    move_from_json/2,
    clear_matches/0
]).

:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).
:- use_module(library(http/http_files)).
:- use_module(library(http/http_error)).
:- use_module(library(uuid)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(game).
:- use_module(engine).
:- use_module(mesalog).

% Visual web layer for MesaLog (extra phase after Phase 7).
%
% This module is a *presentation* layer. It never re-implements game rules:
% - match creation delegates to engine:init_match/3;
% - human moves are validated and applied through mesalog:try_move/3, which
%   routes them through the arbiter;
% - board data is read from the immutable state through the game contract.
%
% The layer keeps a registry of live matches in the dynamic database so the
% browser can create several matches and keep playing after a page reload.
% Access to that registry is serialized with with_mutex/2 because the HTTP
% server handles requests in worker threads.
%
% JSON boundary:
% - Incoming moves are dicts such as {type: place, row: 1, col: 2}.
% - Outgoing views are dicts with the game state, status, legal moves, and
%   the move log, so the browser does not need to know Prolog terms.

:- dynamic web_match/4.

% web_match(+Id, +Game, +Match, +History)
% History is stored newest-first as step(Player, Move) terms.

% ---------------------------------------------------------------------------
% Server lifecycle
% ---------------------------------------------------------------------------

% start(+Port)
% Starts the HTTP server on Port. A variable Port asks the operating system
% for a free port and binds Port to the selected value.
start(Port) :-
    (   nonvar(Port), \+ integer(Port)
    ->  throw(error(type_error(port, Port), start/1))
    ;   true
    ),
    (   http_current_server(http_dispatch, Existing)
    ->  (   ( var(Port) ; Port == Existing )
        ->  Port = Existing
        ;   throw(error(server_already_running(Existing), start/1))
        )
    ;   http_server(http_dispatch, [port(Port)])
    ).

% stop/0
% Stops the dispatch server if one is running.
stop :-
    (   http_current_server(http_dispatch, Port)
    ->  http_stop_server(Port, [])
    ;   true
    ).

% serve(+Port)
% Starts the server, prints the URL, and blocks the calling thread so the
% process stays alive when launched from the command line.
serve(Port) :-
    start(Port),
    (   http_current_server(http_dispatch, Actual)
    ->  format('MesaLog web UI running at http://localhost:~w/~n', [Actual]),
        format('Open that URL in a browser. Press Ctrl+C to stop.~n', [])
    ;   true
    ),
    thread_get_message(_).

% ---------------------------------------------------------------------------
% Match registry
% ---------------------------------------------------------------------------

% create_match(+Game, -Id, -View)
% Creates a human-vs-human match for Game, stores it, and returns its view.
create_match(Game, Id, View) :-
    must_be(atom, Game),
    (   game_name(Game, _)
    ->  true
    ;   throw(error(unknown_game(Game), create_match/3))
    ),
    ensure_game_loaded(Game),
    game_players(Game, Players),
    findall(Player-human, member(Player, Players), Controllers),
    engine:init_match(Game, Controllers, Match),
    uuid(Id),
    with_mutex(web_matches, (
        assertz(web_match(Id, Game, Match, [])),
        match_view_unlocked(Id, View)
    )).

% match_view(+Id, -View)
% Returns the JSON-ready view of a stored match.
match_view(Id, View) :-
    with_mutex(web_matches, match_view_unlocked(Id, View)).

% clear_matches/0
% Removes every stored match. Intended for tests and for a clean restart.
clear_matches :-
    with_mutex(web_matches, retractall(web_match(_, _, _, _))).

% ensure_game_loaded(+Game)
% Loads the game module lazily through mesalog:load_game/1 when it is not
% already in the process.
ensure_game_loaded(Game) :-
    (   module_property(Game, file(_))
    ->  true
    ;   mesalog:load_game(Game)
    ).

% ---------------------------------------------------------------------------
% Applying moves
% ---------------------------------------------------------------------------

% apply_move(+Id, +MoveJson, -Result)
% Validates/applies a JSON move and returns ok(View) or error(Reason).
% The whole read-modify-write cycle runs under a mutex so two browser
% requests cannot advance the same match concurrently.
apply_move(Id, MoveJson, Result) :-
    catch(with_mutex(web_matches,
                     apply_move_locked(Id, MoveJson, Result)),
          Error,
          Result = error(Error)).

apply_move_locked(Id, MoveJson, Result) :-
    (   web_match(Id, Game, Match, History)
    ->  move_from_json(MoveJson, Move),
        (   engine:match_status(Match, finished(Finished))
        ->  Result = error(game_finished(Finished))
        ;   engine:match_status(Match, ongoing(Player)),
            mesalog:try_move(Match, Move, Outcome),
            apply_outcome(Id, Game, Match, History, Player, Move,
                          Outcome, Result)
        )
    ;   Result = error(unknown_match(Id))
    ).

apply_outcome(Id, Game, Match, History, Player, Move, Outcome, Result) :-
    (   Outcome = ok(NextMatch)
    ->  NewHistory = [step(Player, Move)|History],
        retract(web_match(Id, Game, Match, History)),
        assertz(web_match(Id, Game, NextMatch, NewHistory)),
        match_view_unlocked(Id, View),
        Result = ok(View)
    ;   Outcome = error(Reason)
    ->  Result = error(Reason)
    ;   Result = error(unexpected_outcome(Outcome))
    ).

% ---------------------------------------------------------------------------
% Views (Prolog state -> JSON-ready dicts)
% ---------------------------------------------------------------------------

match_view_unlocked(Id, View) :-
    (   web_match(Id, Game, Match, History)
    ->  true
    ;   throw(error(unknown_match(Id), match_view/2))
    ),
    engine:match_game(Match, Game),
    engine:match_state(Match, State),
    status_view(Game, State, Status),
    state_payload(Game, State, Payload),
    legal_move_views(Game, State, LegalMoves),
    reverse(History, Chronological),
    maplist(history_entry_view, Chronological, MoveViews),
    length(Chronological, MoveCount),
    game_players(Game, Players),
    game_name(Game, Name),
    View = _{
        id: Id,
        game: Game,
        name: Name,
        players: Players,
        state: Payload,
        status: Status,
        legal_moves: LegalMoves,
        moves: MoveViews,
        move_count: MoveCount
    }.

% status_view(+Game, +State, -Status)
% Terminal status wins over turn status: a finished board can still carry a
% current_player field, but it must not be presented as "to move".
status_view(Game, State, _{type: finished, result: ResultText}) :-
    game:terminal_state(Game, State, Result),
    !,
    format(string(ResultText), '~w', [Result]).
status_view(Game, State, _{type: ongoing, player: Player}) :-
    game:current_player(Game, State, Player),
    !.
status_view(_Game, _State, _{type: unknown}).

% state_payload(+Game, +State, -Payload)
% Converts the immutable game state into the shape the browser renders.
state_payload(nim, nim_state(Heaps, Player),
              _{kind: heaps, heaps: Heaps, total: Total,
                current_player: Player}) :-
    sum_list(Heaps, Total).
state_payload(tic_tac_toe, ttt_state(Board, Player),
              _{kind: grid, rows: 3, cols: 3, board: Board,
                current_player: Player}).
state_payload(connect_four, c4_state(Board, Player),
              _{kind: grid, rows: 6, cols: 7, board: Board,
                current_player: Player}).

legal_move_views(Game, State, Views) :-
    (   game:terminal_state(Game, State, _Result)
    ->  Views = []
    ;   (   game:legal_moves(Game, State, Moves)
        ->  maplist(move_view, Moves, Views)
        ;   Views = []
        )
    ).

% history_entry_view(+Step, -Dict)
history_entry_view(step(Player, Move), _{player: Player, move: MoveView}) :-
    move_view(Move, MoveView).

% move_view(+Move, -Dict)
% Adds the structured fields the browser needs plus a compact label for the
% move log. The label is presentation-only; the structured fields are what
% are sent back when the user clicks.
move_view(place(Row, Col),
          _{type: place, row: Row, col: Col, label: Label}) :-
    format(string(Label), 'place(~w,~w)', [Row, Col]).
move_view(drop(Col),
          _{type: drop, col: Col, label: Label}) :-
    format(string(Label), 'drop(~w)', [Col]).
move_view(remove(Heap, Amount),
          _{type: remove, heap: Heap, amount: Amount, label: Label}) :-
    format(string(Label), 'take ~w from heap ~w', [Amount, Heap]).

% move_from_json(+Dict, -Move)
% Converts a browser move payload into the game's internal move term.
% JSON strings arrive as Prolog strings, so atoms are normalized explicitly.
move_from_json(Dict, Move) :-
    (   is_dict(Dict)
    ->  true
    ;   throw(error(invalid_move_payload(Dict), move_from_json/2))
    ),
    (   get_dict(type, Dict, RawType)
    ->  json_atom(RawType, Type)
    ;   throw(error(missing_move_type(Dict), move_from_json/2))
    ),
    move_from_typed_json(Type, Dict, Move).

move_from_typed_json(place, Dict, place(Row, Col)) :-
    !,
    json_int_field(row, Dict, Row),
    json_int_field(col, Dict, Col).
move_from_typed_json(drop, Dict, drop(Col)) :-
    !,
    json_int_field(col, Dict, Col).
move_from_typed_json(remove, Dict, remove(Heap, Amount)) :-
    !,
    json_int_field(heap, Dict, Heap),
    json_int_field(amount, Dict, Amount).
move_from_typed_json(Type, Dict, _Move) :-
    throw(error(unsupported_move_type(Type, Dict), move_from_json/2)).

json_atom(Value, Atom) :-
    (   atom(Value)
    ->  Atom = Value
    ;   string(Value)
    ->  atom_string(Atom, Value)
    ;   throw(error(invalid_move_atom(Value), move_from_json/2))
    ).

json_int_field(Key, Dict, Value) :-
    (   get_dict(Key, Dict, Raw)
    ->  json_int(Raw, Value)
    ;   throw(error(missing_move_field(Key), move_from_json/2))
    ).

json_int(Raw, Value) :-
    (   integer(Raw)
    ->  Value = Raw
    ;   string(Raw)
    ->  (   catch(number_string(Value, Raw), _, fail)
        ->  true
        ;   throw(error(invalid_move_integer(Raw), move_from_json/2))
        )
    ;   throw(error(invalid_move_integer(Raw), move_from_json/2))
    ).

% ---------------------------------------------------------------------------
% Game metadata
% ---------------------------------------------------------------------------

game_name(nim, "Nim").
game_name(tic_tac_toe, "Tic-Tac-Toe").
game_name(connect_four, "Connect Four").

game_players(nim, [player1, player2]).
game_players(tic_tac_toe, [x, o]).
game_players(connect_four, [red, yellow]).

% game_catalog(-Games)
% Static metadata used by the browser to draw the game picker and the empty
% board before a match exists.
game_catalog([
    _{id: nim, name: "Nim", kind: heaps, players: [player1, player2],
      move_type: remove},
    _{id: tic_tac_toe, name: "Tic-Tac-Toe", kind: grid, rows: 3, cols: 3,
      players: [x, o], move_type: place},
    _{id: connect_four, name: "Connect Four", kind: grid, rows: 6, cols: 7,
      players: [red, yellow], move_type: drop}
]).

% ---------------------------------------------------------------------------
% HTTP handlers
% ---------------------------------------------------------------------------

:- http_handler(root(api/games), api_games, [methods([get])]).
:- http_handler(root(api/match), api_create_match, [methods([post])]).
:- http_handler(root(api/match/Id), api_get_match(Id), [methods([get])]).
:- http_handler(root(api/match/Id/move), api_post_move(Id), [methods([post])]).
:- http_handler(root(.), serve_static, [prefix]).

api_games(_Request) :-
    game_catalog(Games),
    reply_json_dict(_{ok: true, games: Games}).

api_create_match(Request) :-
    read_json_body(Request, Body),
    body_game(Body, Game),
    (   catch(create_match(Game, Id, View), Error, true)
    ->  (   var(Error)
        ->  reply_json_dict(_{ok: true, id: Id, match: View}, [status(201)])
        ;   reply_error(Error)
        )
    ;   reply_error(unknown_game(Game))
    ).

api_get_match(Id, _Request) :-
    (   catch(match_view(Id, View), Error, true)
    ->  (   var(Error)
        ->  reply_json_dict(_{ok: true, match: View})
        ;   reply_error(Error)
        )
    ;   reply_error(unknown_match(Id))
    ).

api_post_move(Id, Request) :-
    read_json_body(Request, Body),
    apply_move(Id, Body, Result),
    (   Result = ok(View)
    ->  reply_json_dict(_{ok: true, match: View})
    ;   Result = error(Reason)
    ->  reply_error(Reason)
    ;   reply_error(unexpected_result(Result))
    ).

% serve_static(+Request)
% Serves the app shell and assets. This is registered as a prefix handler, so
% it also handles subpaths; API handlers win because dispatch prefers the
% longest matching path.
serve_static(Request) :-
    web_directory(Dir),
    http_reply_from_files(Dir, [indexes(['index.html'])], Request).

web_directory(Dir) :-
    module_property(web, file(SourceFile)),
    file_directory_name(SourceFile, SourceDir),
    file_directory_name(SourceDir, ProjectRoot),
    directory_file_path(ProjectRoot, web, Dir).

read_json_body(Request, Body) :-
    (   catch(http_read_json_dict(Request, Dict), _, fail)
    ->  Body = Dict
    ;   Body = _{}
    ).

body_game(Body, Game) :-
    (   is_dict(Body), get_dict(game, Body, Raw)
    ->  json_atom(Raw, Game)
    ;   Game = tic_tac_toe
    ).

% reply_error(+Error)
% Sends a JSON error with a stable, human-readable message and status code.
reply_error(Error) :-
    error_message(Error, Message),
    error_status(Error, Status),
    reply_json_dict(_{ok: false, error: Message}, [status(Status)]).

error_status(error(Formal, _), Status) :-
    !,
    error_status(Formal, Status).
error_status(unknown_match(_), 404) :- !.
error_status(_, 400).

error_message(error(Formal, _), Message) :-
    !,
    error_message(Formal, Message).
error_message(unknown_match(Id), Message) :-
    !,
    format(string(Message), 'Unknown match: ~w', [Id]).
error_message(unknown_game(Game), Message) :-
    !,
    format(string(Message), 'Unknown game: ~w', [Game]).
error_message(missing_move_type(_), Message) :-
    !,
    Message = "The move payload needs a type field.".
error_message(unsupported_move_type(Type, _), Message) :-
    !,
    format(string(Message), 'Unsupported move type: ~w', [Type]).
error_message(missing_move_field(Field), Message) :-
    !,
    format(string(Message), 'Missing move field: ~w', [Field]).
error_message(invalid_move_integer(Value), Message) :-
    !,
    format(string(Message), 'Expected an integer, got: ~w', [Value]).
error_message(invalid_move_atom(Value), Message) :-
    !,
    format(string(Message), 'Expected a text value, got: ~w', [Value]).
error_message(invalid_move_payload(Payload), Message) :-
    !,
    format(string(Message), 'Invalid move payload: ~w', [Payload]).
error_message(Reason, Message) :-
    format(string(Message), '~w', [Reason]).
