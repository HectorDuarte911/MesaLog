:- module(web, [
    start/1,
    stop/0,
    serve/1,
    create_match/3,
    create_match/4,
    match_view/2,
    apply_move/3,
    apply_ai_move/2,
    game_catalog/1,
    game_name/2,
    game_players/2,
    state_payload/3,
    status_view/3,
    move_view/2,
    move_from_json/2,
    controller_view/2,
    replay_view/2,
    statistics_view/1,
    history_view/1,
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
:- use_module(library(error)).
:- use_module(game).
:- use_module(engine).
:- use_module(mesalog).
:- use_module(explanation, []).
:- use_module(ai, []).
:- use_module(heuristics, []).
:- use_module(statistics, []).

% Visual web layer for MesaLog (Phase 8).
%
% This module is a *presentation* layer. It never re-implements game rules:
% - match creation delegates to engine:init_match/3;
% - human moves are validated and applied through mesalog:try_move/3, which
%   routes them through the arbiter;
% - AI moves use the same search selectors that engine:choose_move/5 installs,
%   then pass the selected move through mesalog:try_move/3 as well;
% - board, status, and replay data are read from immutable states through the
%   game contract.
%
% The layer keeps a registry of live matches in the dynamic database so the
% browser can create several matches and keep playing after a page reload.
% Access to that registry is serialized with with_mutex/2 because the HTTP
% server handles requests in worker threads.
%
% JSON boundary:
% - Incoming moves are dicts such as {type: place, row: 1, col: 2}.
% - Incoming match options are dicts such as
%   {game: connect_four,
%    controllers: {red: {type: human},
%                  yellow: {type: ai, algorithm: alpha_beta, depth: 4,
%                           heuristic: balanced}}}.
% - Outgoing views are dicts with the game state, status, controllers, legal
%   moves, move log, latest explanation, replay frames, and statistics.
%
% History/statistics boundary:
% - Every live match is also recorded in src/statistics.pl under its UUID, so
%   the same state snapshots power the replay view and aggregate reports.
%   Recording failures do not block a move: the game remains playable and the
%   missing history simply does not appear in statistics.

:- dynamic web_match/5.
:- dynamic profiles_loaded/0.

% web_match(+Id, +Game, +Match, +History, +Meta)
% History is stored newest-first as step(Player, Move) terms.
% Meta is a dict carrying presentation metadata, currently the latest AI
% explanation.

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
    create_match(Game, [], Id, View).

% create_match(+Game, +Controllers, -Id, -View)
% Creates a match with explicit Player-Controller pairs. An empty list keeps
% the human-vs-human default. Missing players are filled with human controllers,
% so callers can override only the side they want to automate.
create_match(Game, Controllers0, Id, View) :-
    must_be(atom, Game),
    (   game_name(Game, _)
    ->  true
    ;   throw(error(unknown_game(Game), create_match/4))
    ),
    ensure_game_loaded(Game),
    ensure_profiles_loaded,
    game_players(Game, Players),
    resolve_controllers(Game, Players, Controllers0, Controllers),
    validate_controllers(Game, Controllers),
    engine:init_match(Game, Controllers, Match),
    uuid(Id),
    initial_meta(Meta),
    with_mutex(web_matches, (
        record_new_history(Match, Id),
        assertz(web_match(Id, Game, Match, [], Meta)),
        match_view_unlocked(Id, View)
    )).

% match_view(+Id, -View)
% Returns the JSON-ready view of a stored match.
match_view(Id, View) :-
    with_mutex(web_matches, match_view_unlocked(Id, View)).

% clear_matches/0
% Removes every live match. Recorded histories are intentionally kept so the
% statistics and replay views survive starting a new match. Tests that need a
% clean statistics database call statistics:clear_history/0 explicitly.
clear_matches :-
    with_mutex(web_matches, retractall(web_match(_, _, _, _, _))).

% ensure_game_loaded(+Game)
% Loads the game module lazily through mesalog:load_game/1 when it is not
% already in the process.
ensure_game_loaded(Game) :-
    (   module_property(Game, file(_))
    ->  true
    ;   mesalog:load_game(Game)
    ).

% ensure_profiles_loaded/0
% Loads named heuristic profiles once. A missing configuration directory does
% not prevent play: built-in heuristics still work.
ensure_profiles_loaded :-
    (   profiles_loaded
    ->  true
    ;   catch(heuristics:load_profiles, _, true),
        assertz(profiles_loaded)
    ).

initial_meta(_{last_explanation: none}).

% resolve_controllers(+Game, +Players, +Supplied, -Controllers)
% Normalizes the caller's list into one Player-Controller pair per game player,
% preserving the game's player order and defaulting unspecified players to
% human.
resolve_controllers(_Game, Players, [], Controllers) :-
    !,
    findall(Player-human, member(Player, Players), Controllers).
resolve_controllers(Game, Players, Supplied, Controllers) :-
    forall(member(Player-_, Supplied),
           (   memberchk(Player, Players)
           ;   throw(error(unknown_player(Game, Player), resolve_controllers/4))
           )),
    findall(Player-Controller,
            (   member(Player, Players),
                (   memberchk(Player-Controller, Supplied)
                ->  true
                ;   Controller = human
                )
            ),
            Controllers).

% validate_controllers(+Game, +Controllers)
% Rejects unsupported controller terms and invalid AI configurations before a
% match is created, so a bad heuristic never surfaces in the middle of a game.
validate_controllers(Game, Controllers) :-
    forall(member(Player-Controller, Controllers),
           validate_controller(Game, Player, Controller)).

validate_controller(_Game, _Player, human) :-
    !.
validate_controller(Game, _Player, ai(Algorithm)) :-
    !,
    validate_ai(Game, Algorithm, unlimited, none).
validate_controller(Game, _Player, ai(Algorithm, Depth)) :-
    !,
    validate_ai(Game, Algorithm, Depth, none).
validate_controller(Game, _Player, ai(Algorithm, Depth, Heuristic)) :-
    !,
    validate_ai(Game, Algorithm, Depth, Heuristic).
validate_controller(_Game, Player, Controller) :-
    throw(error(unsupported_controller(Player, Controller),
                validate_controller/3)).

validate_ai(Game, Algorithm, Depth, Heuristic) :-
    (   memberchk(Algorithm, [minimax, alpha_beta])
    ->  true
    ;   throw(error(invalid_algorithm(Algorithm), validate_ai/4))
    ),
    validate_depth(Depth),
    validate_heuristic(Game, Heuristic).

validate_depth(unlimited) :-
    !.
validate_depth(Depth) :-
    (   integer(Depth), Depth >= 0
    ->  true
    ;   throw(error(invalid_depth(Depth), validate_depth/1))
    ).

validate_heuristic(_Game, none) :-
    !.
validate_heuristic(Game, Heuristic) :-
    (   catch(heuristics:heuristic_terms(Game, Heuristic, _), _, fail)
    ->  true
    ;   throw(error(invalid_heuristic(Game, Heuristic), validate_heuristic/2))
    ).

% ---------------------------------------------------------------------------
% Applying moves
% ---------------------------------------------------------------------------

% apply_move(+Id, +MoveJson, -Result)
% Applies a browser move only when the current player is human. The whole
% read-modify-write cycle runs under a mutex so two requests cannot advance the
% same match concurrently.
apply_move(Id, MoveJson, Result) :-
    catch(with_mutex(web_matches,
                     apply_move_locked(Id, MoveJson, Result)),
          Error,
          Result = error(Error)).

apply_move_locked(Id, MoveJson, Result) :-
    (   web_match(Id, Game, Match, History, Meta)
    ->  move_from_json(MoveJson, Move),
        (   engine:match_status(Match, finished(Finished))
        ->  Result = error(game_finished(Finished))
        ;   engine:match_status(Match, ongoing(Player)),
            engine:match_controllers(Match, Controllers),
            (   engine:select_controller(Controllers, Player, Controller)
            ->  (   controller_type(Controller, human)
                ->  engine:match_state(Match, State),
                    human_explanation(Game, State, Move, Explanation),
                    mesalog:try_move(Match, Move, Outcome),
                    apply_outcome(Id, Game, Match, History, Meta, Player, Move,
                                  Outcome, Explanation, Result0),
                    (   Result0 = ok(View, _Explanation)
                    ->  Result = ok(View)
                    ;   Result = Result0
                    )
                ;   Result = error(not_human_turn(Player, Controller))
                )
            ;   Result = error(missing_controller(Player))
            )
        )
    ;   Result = error(unknown_match(Id))
    ).

% apply_ai_move(+Id, -Result)
% Advances one AI-controlled turn. Result is ok(View, ExplanationView) or
% error(Reason). The selected move is validated by the arbiter exactly like a
% human move.
apply_ai_move(Id, Result) :-
    catch(with_mutex(web_matches, apply_ai_move_locked(Id, Result)),
          Error,
          Result = error(Error)).

apply_ai_move_locked(Id, Result) :-
    (   web_match(Id, Game, Match, History, Meta)
    ->  (   engine:match_status(Match, finished(Finished))
        ->  Result = error(game_finished(Finished))
        ;   engine:match_status(Match, ongoing(Player))
        ->  engine:match_controllers(Match, Controllers),
            (   engine:select_controller(Controllers, Player, Controller)
            ->  (   controller_type(Controller, ai)
                ->  engine:match_state(Match, State),
                    (   ai_selection(Game, State, Controller, Player, Move,
                                     Explanation)
                    ->  mesalog:try_move(Match, Move, Outcome),
                        apply_outcome(Id, Game, Match, History, Meta, Player,
                                      Move, Outcome, Explanation, Result)
                    ;   Result = error(no_ai_move(Player))
                    )
                ;   Result = error(not_ai_turn(Player, Controller))
                )
            ;   Result = error(missing_controller(Player))
            )
        ;   Result = error(match_not_ongoing(Id))
        )
    ;   Result = error(unknown_match(Id))
    ).

% ai_selection(+Game, +State, +Controller, +Player, -Move, -Explanation)
% Runs the same selectors used by the AI engine controllers and returns the
% selected move together with its explanation in a single search.
ai_selection(Game, State, Controller, Player, Move, Explanation) :-
    ai_search_context(Controller, Algorithm, Depth, Heuristic),
    explanation:explain_selected_move(
        Game, State,
        ai_search(Algorithm, Player, Depth, Heuristic),
        Move, _Score, Explanation).

ai_search_context(ai(Algorithm), Algorithm, unlimited, none).
ai_search_context(ai(Algorithm, Depth), Algorithm, Depth, none).
ai_search_context(ai(Algorithm, Depth, Heuristic), Algorithm, Depth, Heuristic).

% human_explanation(+Game, +State, +Move, -Explanation)
% Explains why a browser move was accepted. The arbiter decides validity; this
% helper only reuses the existing explanation surface, so human and AI turns
% share the same insight panel without duplicating any rule.
human_explanation(Game, State, Move, Explanation) :-
    (   catch(explanation:explain_move(Game, State, Move, _Verdict, Raw),
              _, fail)
    ->  put_dict(kind, Raw, accepted, Explanation)
    ;   Explanation = none
    ).

controller_type(human, human) :-
    !.
controller_type(ai(_), ai) :-
    !.
controller_type(ai(_, _), ai) :-
    !.
controller_type(ai(_, _, _), ai) :-
    !.
controller_type(_Controller, unknown).

apply_outcome(Id, Game, Match, History, Meta, Player, Move, Outcome,
              Explanation, Result) :-
    (   Outcome = ok(NextMatch)
    ->  NewHistory = [step(Player, Move)|History],
        record_history_step(Id, Move, NextMatch, Explanation),
        put_dict(last_explanation, Meta, Explanation, NewMeta),
        retract(web_match(Id, Game, Match, History, Meta)),
        assertz(web_match(Id, Game, NextMatch, NewHistory, NewMeta)),
        match_view_unlocked(Id, View),
        explanation_view(Explanation, ExplanationView),
        Result = ok(View, ExplanationView)
    ;   Outcome = error(Reason)
    ->  Result = error(Reason)
    ;   Result = error(unexpected_outcome(Outcome))
    ).

% record_new_history(+Match, +Id)
% Statistics recording is best-effort: a presentation failure must never make a
% legal match unplayable.
record_new_history(Match, Id) :-
    catch(statistics:record_match(Match, Id), _, true).

record_history_step(Id, Move, NextMatch, _Explanation) :-
    catch(statistics:record_step(Id, Move, NextMatch), _, true),
    (   engine:match_status(NextMatch, finished(Result))
    ->  catch(statistics:finish_history(Id, Result), _, true)
    ;   true
    ).

% ---------------------------------------------------------------------------
% Views (Prolog state -> JSON-ready dicts)
% ---------------------------------------------------------------------------

match_view_unlocked(Id, View) :-
    (   web_match(Id, Game, Match, History, Meta)
    ->  true
    ;   throw(error(unknown_match(Id), match_view/2))
    ),
    engine:match_game(Match, Game),
    engine:match_state(Match, State),
    engine:match_controllers(Match, Controllers),
    status_view(Game, State, Status),
    state_payload(Game, State, Payload),
    legal_move_views(Game, State, LegalMoves),
    reverse(History, Chronological),
    maplist(history_entry_view, Chronological, MoveViews),
    length(Chronological, MoveCount),
    game_players(Game, Players),
    game_name(Game, Name),
    controllers_view(Game, Controllers, ControllerViews),
    turn_view(Game, State, Controllers, Turn),
    explanation_from_meta(Meta, ExplanationView),
    View = _{
        id: Id,
        game: Game,
        name: Name,
        players: Players,
        controllers: ControllerViews,
        turn: Turn,
        state: Payload,
        status: Status,
        legal_moves: LegalMoves,
        moves: MoveViews,
        move_count: MoveCount,
        explanation: ExplanationView
    }.

% status_view(+Game, +State, -Status)
% Terminal status wins over turn status: a finished board can still carry a
% current_player field, but it must not be presented as "to move".
status_view(Game, State, _{type: finished, result: ResultText}) :-
    game:terminal_state(Game, State, Result),
    !,
    result_text(Result, ResultText).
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
    ;   throw(error(invalid_move_atom(Value), json_atom/2))
    ).

json_text(Value, Atom) :-
    (   atom(Value)
    ->  Atom = Value
    ;   string(Value)
    ->  atom_string(Atom, Value)
    ;   throw(error(invalid_text(Value), json_text/2))
    ).

json_int_field(Key, Dict, Value) :-
    (   get_dict(Key, Dict, Raw)
    ->  json_int(Raw, Value)
    ;   throw(error(missing_move_field(Key), move_from_json/2))
    ).

json_int(Raw, Value) :-
    (   integer(Raw)
    ->  Value = Raw
    ;   ( atom(Raw) ; string(Raw) )
    ->  (   catch(text_number(Raw, Parsed), _, fail),
            integer(Parsed)
        ->  Value = Parsed
        ;   throw(error(invalid_move_integer(Raw), move_from_json/2))
        )
    ;   throw(error(invalid_move_integer(Raw), move_from_json/2))
    ).

% text_number(+Text, -Number)
% JSON strings arrive as Prolog strings while HTML form values are normalized to
% atoms first, so parse both shapes. number_string/2 only accepts strings and
% would reject an atom-backed depth such as '2'.
text_number(Text, Number) :-
    (   string(Text)
    ->  number_string(Number, Text)
    ;   atom_number(Text, Number)
    ).

% ---------------------------------------------------------------------------
% Controllers and explanations (JSON views)
% ---------------------------------------------------------------------------

controller_view(human, _{type: human, label: "Human"}) :-
    !.
controller_view(ai(Algorithm, Depth, Heuristic), View) :-
    !,
    heuristic_name(Heuristic, HeuristicName),
    heuristic_label(Heuristic, HeuristicLabel),
    format(string(Label), 'AI / ~w / depth ~w / ~w',
           [Algorithm, Depth, HeuristicLabel]),
    View = _{type: ai, label: Label, algorithm: Algorithm, depth: Depth,
             heuristic: HeuristicName, heuristic_label: HeuristicLabel}.
controller_view(ai(Algorithm, Depth), View) :-
    !,
    controller_view(ai(Algorithm, Depth, none), View).
controller_view(ai(Algorithm), View) :-
    !,
    controller_view(ai(Algorithm, unlimited, none), View).
controller_view(Controller, View) :-
    format(string(Label), '~w', [Controller]),
    View = _{type: unknown, label: Label}.

heuristic_name(none, none) :-
    !.
heuristic_name(builtin(Name), Name) :-
    !.
heuristic_name(profile(Name), Name) :-
    !.
heuristic_name(weighted(_), custom) :-
    !.
heuristic_name(Other, Other).

heuristic_label(none, "No heuristic") :-
    !.
heuristic_label(builtin(Name), Label) :-
    !,
    format(string(Label), '~w', [Name]).
heuristic_label(profile(Name), Label) :-
    !,
    format(string(Label), '~w profile', [Name]).
heuristic_label(weighted(_), "custom weights") :-
    !.
heuristic_label(Other, Label) :-
    format(string(Label), '~w', [Other]).

% controllers_view(+Game, +Controllers, -Views)
% Flattens the controller metadata so the browser can render the setup form and
% so statistics can label AI configurations.
controllers_view(Game, Controllers, Views) :-
    game_players(Game, Players),
    findall(View,
            (   member(Player, Players),
                (   memberchk(Player-Controller, Controllers)
                ->  true
                ;   Controller = human
                ),
                player_controller_view(Player, Controller, View)
            ),
            Views).

player_controller_view(Player, Controller, View) :-
    controller_view(Controller, ControlView),
    get_dict(type, ControlView, Type),
    get_dict(label, ControlView, Label),
    (   get_dict(algorithm, ControlView, Algorithm)
    ->  true
    ;   Algorithm = none
    ),
    (   get_dict(depth, ControlView, Depth)
    ->  true
    ;   Depth = none
    ),
    (   get_dict(heuristic, ControlView, Heuristic)
    ->  true
    ;   Heuristic = none
    ),
    (   get_dict(heuristic_label, ControlView, HeuristicLabel)
    ->  true
    ;   HeuristicLabel = ""
    ),
    View = _{player: Player, type: Type, label: Label,
             algorithm: Algorithm, depth: Depth,
             heuristic: Heuristic, heuristic_label: HeuristicLabel}.

turn_view(Game, State, Controllers, Turn) :-
    (   game:terminal_state(Game, State, _Result)
    ->  Turn = _{player: none, type: finished, label: "Match over"}
    ;   game:current_player(Game, State, Player)
    ->  (   engine:select_controller(Controllers, Player, Controller)
        ->  controller_view(Controller, ControlView),
            get_dict(type, ControlView, Type),
            get_dict(label, ControlView, Label),
            Turn = _{player: Player, type: Type, label: Label}
        ;   Turn = _{player: Player, type: unknown, label: "No controller"}
        )
    ;   Turn = _{player: none, type: unknown, label: "Unknown"}
    ).

explanation_from_meta(Meta, View) :-
    (   get_dict(last_explanation, Meta, Explanation)
    ->  true
    ;   Explanation = none
    ),
    explanation_view(Explanation, View).

explanation_view(none, View) :-
    !,
    View = _{type: none, message: "", move: none, score: none,
             algorithm: none, depth: none, heuristic: none,
             heuristic_label: ""}.
explanation_view(Explanation, View) :-
    (   get_dict(message, Explanation, Message)
    ->  true
    ;   Message = ""
    ),
    (   get_dict(kind, Explanation, Kind)
    ->  true
    ;   Kind = accepted
    ),
    (   get_dict(move, Explanation, Move)
    ->  move_view(Move, MoveView)
    ;   MoveView = none
    ),
    (   get_dict(score, Explanation, Score)
    ->  true
    ;   Score = none
    ),
    (   get_dict(algorithm, Explanation, Algorithm)
    ->  true
    ;   Algorithm = none
    ),
    (   get_dict(depth, Explanation, Depth)
    ->  true
    ;   Depth = none
    ),
    (   get_dict(heuristic, Explanation, Heuristic)
    ->  heuristic_name(Heuristic, HeuristicName),
        heuristic_label(Heuristic, HeuristicLabel)
    ;   HeuristicName = none,
        HeuristicLabel = ""
    ),
    View = _{type: Kind, message: Message, move: MoveView, score: Score,
             algorithm: Algorithm, depth: Depth, heuristic: HeuristicName,
             heuristic_label: HeuristicLabel}.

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
% board before a match exists. The ai field advertises the algorithms, depth
% choices, and heuristics that are valid for each game.
game_catalog(Games) :-
    ensure_profiles_loaded,
    findall(View, catalog_entry(View), Games).

catalog_entry(_{id: nim, name: "Nim", kind: heaps,
                players: [player1, player2], move_type: remove, ai: AI}) :-
    game_ai(nim, AI).
catalog_entry(_{id: tic_tac_toe, name: "Tic-Tac-Toe", kind: grid,
                rows: 3, cols: 3, players: [x, o], move_type: place,
                ai: AI}) :-
    game_ai(tic_tac_toe, AI).
catalog_entry(_{id: connect_four, name: "Connect Four", kind: grid,
                rows: 6, cols: 7, players: [red, yellow], move_type: drop,
                ai: AI}) :-
    game_ai(connect_four, AI).

game_ai(Game, _{algorithms: [minimax, alpha_beta],
                default_algorithm: alpha_beta,
                depths: Depths,
                default_depth: DefaultDepth,
                default_heuristic: DefaultHeuristic,
                heuristics: Heuristics}) :-
    ensure_game_loaded(Game),
    ai_depths(Game, Depths, DefaultDepth),
    game_default_heuristic(Game, DefaultHeuristicTerm),
    heuristic_name(DefaultHeuristicTerm, DefaultHeuristic),
    heuristic_options(Game, Heuristics).

ai_depths(nim, [unlimited, 2, 3, 4, 5, 6], unlimited).
ai_depths(tic_tac_toe, [unlimited, 2, 3, 4, 5, 6], unlimited).
ai_depths(connect_four, [2, 3, 4, 5, 6], 4).

game_default_algorithm(_Game, alpha_beta).

game_default_depth(Game, Depth) :-
    ai_depths(Game, _, Depth).

game_default_heuristic(nim, profile(nim_control)).
game_default_heuristic(tic_tac_toe, profile(balanced)).
game_default_heuristic(connect_four, profile(balanced)).

heuristic_options(Game, Options) :-
    findall(Option, heuristic_option(Game, Option), Options).

heuristic_option(Game, _{id: none, kind: builtin, label: "No heuristic"}) :-
    valid_heuristic(Game, none).
heuristic_option(Game, _{id: Name, kind: builtin, label: Label}) :-
    heuristics:builtin_heuristic(Name, _),
    valid_heuristic(Game, builtin(Name)),
    format(string(Label), '~w', [Name]).
heuristic_option(Game, _{id: Name, kind: profile, label: Label}) :-
    heuristics:available_profiles(Names),
    member(Name, Names),
    valid_heuristic(Game, profile(Name)),
    format(string(Label), '~w profile', [Name]).

valid_heuristic(_Game, none) :-
    !.
valid_heuristic(Game, Heuristic) :-
    catch(heuristics:heuristic_terms(Game, Heuristic, _), _, fail).

% ---------------------------------------------------------------------------
% Replay, history, and statistics views
% ---------------------------------------------------------------------------

replay_view(Id, Replay) :-
    with_mutex(web_matches, replay_view_unlocked(Id, Replay)).

replay_view_unlocked(Id, Replay) :-
    (   statistics:match_history(Id, Game, Controllers, _InitialState, Result)
    ->  ensure_game_loaded(Game),
        game_name(Game, Name),
        game_players(Game, Players),
        findall(Step-State,
                statistics:history_state(Id, Step, State),
                RawFrames),
        keysort(RawFrames, SortedFrames),
        maplist(replay_frame(Id, Game), SortedFrames, Frames),
        controllers_view(Game, Controllers, ControllerViews),
        result_text(Result, ResultText),
        Replay = _{id: Id, game: Game, name: Name, players: Players,
                   result: ResultText, controllers: ControllerViews,
                   frames: Frames}
    ;   throw(error(unknown_match(Id), replay_view/2))
    ).

% replay_frame(+Id, +Game, +Step-State, -Frame)
% Each frame is self-contained: the browser can render it with the same board
% renderer used for the live match.
replay_frame(Id, Game, Step-State, Frame) :-
    state_payload(Game, State, Payload),
    status_view(Game, State, Status),
    (   Step =:= 0
    ->  Player = none,
        MoveView = none,
        format(string(Label), 'Initial position', [])
    ;   statistics:history_move(Id, Step, Player, Move)
    ->  move_view(Move, MoveView),
        get_dict(label, MoveView, Label)
    ;   Player = none,
        MoveView = none,
        Label = "Unknown move"
    ),
    Frame = _{step: Step, player: Player, move: MoveView, label: Label,
              state: Payload, status: Status}.

history_view(Rows) :-
    with_mutex(web_matches, history_view_unlocked(Rows)).

history_view_unlocked(Rows) :-
    findall(Row, history_row(Row), All),
    reverse(All, Rows).

history_row(_{id: Id, game: Game, name: Name, controllers: ControllerViews,
              result: ResultText, status: Status, move_count: MoveCount}) :-
    statistics:history_match(Id, Game, Controllers, Result),
    statistics:move_count(Id, MoveCount),
    game_name(Game, Name),
    controllers_view(Game, Controllers, ControllerViews),
    result_text(Result, ResultText),
    (   Result == ongoing
    ->  Status = ongoing
    ;   Status = finished
    ).

statistics_view(Stats) :-
    with_mutex(web_matches, statistics_view_unlocked(Stats)).

statistics_view_unlocked(Stats) :-
    statistics:match_count(Matches),
    statistics:completed_match_count(Completed),
    statistics:draw_count(Draws),
    findall(Moves, statistics:move_count_by_game(_, Moves), MoveCounts),
    sum_list(MoveCounts, TotalMoves),
    findall(Row, game_stat_row(Row), GameRows),
    findall(Row, player_stat_row(Row), PlayerRows),
    findall(Row, controller_stat_row(Row), ControllerRows),
    Stats = _{totals: _{matches: Matches, completed: Completed,
                        draws: Draws, moves: TotalMoves},
              games: GameRows,
              players: PlayerRows,
              controllers: ControllerRows}.

game_stat_row(_{game: Game, name: Name, matches: Matches, completed: Completed,
                wins: Wins, draws: Draws, moves: Moves}) :-
    statistics:matches_by_game(Game, Matches),
    statistics:wins_by_game(Game, Wins),
    statistics:draws_by_game(Game, Draws),
    statistics:move_count_by_game(Game, Moves),
    count_solutions(statistics:completed_match(_, Game, _, _), Completed),
    game_name(Game, Name).

player_stat_row(_{player: Player, games: Games, wins: Wins, losses: Losses,
                  draws: Draws}) :-
    statistics:player_statistics(Player, summary(Games, Wins, Losses, Draws)).

controller_stat_row(_{type: Type, label: Label, algorithm: Algorithm,
                      depth: Depth, heuristic: Heuristic,
                      games: Games, wins: Wins, losses: Losses,
                      draws: Draws}) :-
    statistics:controller_statistics(Controller, summary(Games, Wins, Losses, Draws)),
    controller_view(Controller, ControlView),
    get_dict(type, ControlView, Type),
    get_dict(label, ControlView, Label),
    (   get_dict(algorithm, ControlView, Algorithm)
    ->  true
    ;   Algorithm = none
    ),
    (   get_dict(depth, ControlView, Depth)
    ->  true
    ;   Depth = none
    ),
    (   get_dict(heuristic, ControlView, Heuristic)
    ->  true
    ;   Heuristic = none
    ).

count_solutions(Goal, Count) :-
    findall(x, Goal, Solutions),
    length(Solutions, Count).

result_text(Result, Text) :-
    format(string(Text), '~w', [Result]).

% ---------------------------------------------------------------------------
% HTTP handlers
% ---------------------------------------------------------------------------

:- http_handler(root(api/games), api_games, [methods([get])]).
:- http_handler(root(api/match), api_create_match, [methods([post])]).
:- http_handler(root(api/match/Id), api_get_match(Id), [methods([get])]).
:- http_handler(root(api/match/Id/move), api_post_move(Id), [methods([post])]).
:- http_handler(root(api/match/Id/ai), api_post_ai(Id), [methods([post])]).
:- http_handler(root(api/match/Id/replay), api_get_replay(Id), [methods([get])]).
:- http_handler(root(api/statistics), api_statistics, [methods([get])]).
:- http_handler(root(api/history), api_history, [methods([get])]).
:- http_handler(root(.), serve_static, [prefix]).

api_games(_Request) :-
    game_catalog(Games),
    reply_json_dict(_{ok: true, games: Games}).

api_create_match(Request) :-
    read_json_body(Request, Body),
    body_game(Body, Game),
    (   catch(create_match_from_body(Game, Body, Id, View), Error, true)
    ->  (   var(Error)
        ->  reply_json_dict(_{ok: true, id: Id, match: View}, [status(201)])
        ;   reply_error(Error)
        )
    ;   reply_error(unknown_game(Game))
    ).

create_match_from_body(Game, Body, Id, View) :-
    body_controllers(Game, Body, Controllers),
    create_match(Game, Controllers, Id, View).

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

api_post_ai(Id, _Request) :-
    apply_ai_move(Id, Result),
    (   Result = ok(View, Explanation)
    ->  reply_json_dict(_{ok: true, match: View, explanation: Explanation})
    ;   Result = error(Reason)
    ->  reply_error(Reason)
    ;   reply_error(unexpected_result(Result))
    ).

api_get_replay(Id, _Request) :-
    (   catch(replay_view(Id, Replay), Error, true)
    ->  (   var(Error)
        ->  reply_json_dict(_{ok: true, replay: Replay})
        ;   reply_error(Error)
        )
    ;   reply_error(unknown_match(Id))
    ).

api_statistics(_Request) :-
    statistics_view(Stats),
    reply_json_dict(_{ok: true, statistics: Stats}).

api_history(_Request) :-
    history_view(Rows),
    reply_json_dict(_{ok: true, matches: Rows}).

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
    ->  json_text(Raw, Game)
    ;   Game = tic_tac_toe
    ).

body_controllers(Game, Body, Controllers) :-
    (   is_dict(Body), get_dict(controllers, Body, Specs), is_dict(Specs)
    ->  game_players(Game, Players),
        findall(Player-Controller,
                (   member(Player, Players),
                    controller_from_body(Specs, Player, Game, Controller)
                ),
                Controllers)
    ;   Controllers = []
    ).

controller_from_body(Specs, Player, Game, Controller) :-
    (   get_dict(Player, Specs, Spec)
    ->  true
    ;   Spec = _{type: human}
    ),
    controller_from_spec(Spec, Player, Game, Controller).

controller_from_spec(Spec, Player, Game, Controller) :-
    (   is_dict(Spec)
    ->  true
    ;   throw(error(invalid_controller_spec(Player, Spec),
                  controller_from_spec/4))
    ),
    (   get_dict(type, Spec, RawType)
    ->  json_text(RawType, Type)
    ;   Type = human
    ),
    (   Type == human
    ->  Controller = human
    ;   Type == ai
    ->  ai_controller_from_spec(Spec, Game, Controller)
    ;   throw(error(unknown_controller_type(Type), controller_from_spec/4))
    ).

ai_controller_from_spec(Spec, Game, ai(Algorithm, Depth, Heuristic)) :-
    (   get_dict(algorithm, Spec, RawAlgorithm)
    ->  json_text(RawAlgorithm, Algorithm)
    ;   game_default_algorithm(Game, Algorithm)
    ),
    (   get_dict(depth, Spec, RawDepth)
    ->  json_depth(RawDepth, Depth)
    ;   game_default_depth(Game, Depth)
    ),
    (   get_dict(heuristic, Spec, RawHeuristic)
    ->  json_heuristic(RawHeuristic, Heuristic)
    ;   game_default_heuristic(Game, Heuristic)
    ),
    validate_ai(Game, Algorithm, Depth, Heuristic).

json_depth(Raw, Depth) :-
    (   integer(Raw)
    ->  Depth = Raw
    ;   ( atom(Raw) ; string(Raw) )
    ->  json_text(Raw, Text),
        (   Text == unlimited
        ->  Depth = unlimited
        ;   catch(text_number(Text, Parsed), _, fail),
            integer(Parsed)
        ->  Depth = Parsed
        ;   throw(error(invalid_depth(Raw), json_depth/2))
        )
    ;   throw(error(invalid_depth(Raw), json_depth/2))
    ).

json_heuristic(Raw, Heuristic) :-
    json_text(Raw, Name),
    (   Name == none
    ->  Heuristic = none
    ;   heuristics:builtin_heuristic(Name, _)
    ->  Heuristic = builtin(Name)
    ;   Heuristic = profile(Name)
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
error_status(unknown_match(_), 404) :-
    !.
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
error_message(unknown_player(Game, Player), Message) :-
    !,
    format(string(Message), '~w has no player named ~w.', [Game, Player]).
error_message(unsupported_controller(Player, Controller), Message) :-
    !,
    format(string(Message), 'Player ~w has an unsupported controller: ~w.',
           [Player, Controller]).
error_message(invalid_controller_spec(Player, Spec), Message) :-
    !,
    format(string(Message), 'Invalid controller for ~w: ~w.', [Player, Spec]).
error_message(unknown_controller_type(Type), Message) :-
    !,
    format(string(Message), 'Unknown controller type: ~w.', [Type]).
error_message(invalid_algorithm(Algorithm), Message) :-
    !,
    format(string(Message), 'Unknown AI algorithm: ~w.', [Algorithm]).
error_message(invalid_depth(Depth), Message) :-
    !,
    format(string(Message), 'Invalid search depth: ~w.', [Depth]).
error_message(invalid_heuristic(Game, Heuristic), Message) :-
    !,
    format(string(Message), 'Heuristic ~w is not available for ~w.',
           [Heuristic, Game]).
error_message(not_human_turn(Player, Controller), Message) :-
    !,
    format(string(Message),
           'It is ~w''s turn, controlled by ~w, not by the browser.',
           [Player, Controller]).
error_message(not_ai_turn(Player, Controller), Message) :-
    !,
    format(string(Message),
           'It is ~w''s turn, controlled by ~w, not by the AI.',
           [Player, Controller]).
error_message(missing_controller(Player), Message) :-
    !,
    format(string(Message), 'No controller is registered for ~w.', [Player]).
error_message(no_ai_move(Player), Message) :-
    !,
    format(string(Message), 'The AI found no move for ~w.', [Player]).
error_message(match_not_ongoing(Id), Message) :-
    !,
    format(string(Message), 'Match ~w is not in an ongoing state.', [Id]).
error_message(game_finished(Result), Message) :-
    !,
    format(string(Message), 'The match is already finished: ~w.', [Result]).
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
error_message(invalid_text(Value), Message) :-
    !,
    format(string(Message), 'Expected a text value, got: ~w', [Value]).
error_message(invalid_move_payload(Payload), Message) :-
    !,
    format(string(Message), 'Invalid move payload: ~w', [Payload]).
error_message(Reason, Message) :-
    format(string(Message), '~w', [Reason]).
