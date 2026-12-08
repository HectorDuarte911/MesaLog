:- module(dsl, [
    parse_move/4,
    read_move/4,
    move_text/4,
    try_text/3,
    install_operators/0,
    install_operators/1,
    move_translation/4
]).

:- use_module(game, []).
:- use_module(engine, []).
:- use_module(mesalog, []).

% Move DSL for MesaLog (Phase 6, Subphase 1).
%
% The DSL is a thin translation layer between readable move phrases and the
% internal move terms used by the game modules. It does not validate legality:
% parsing only checks the phrase shape and player context, while apply/validation
% stays in mesalog/arbiter. This keeps the grammar independent from the rules.
%
% Supported phrases:
% - Nim:            remove Amount from Heap      -> remove(Heap, Amount)
%                   remove(Heap, Amount)         -> remove(Heap, Amount)
% - Tic-Tac-Toe:    place Mark at (Row, Col)     -> place(Row, Col)
%                   place(Row, Col)              -> place(Row, Col)
% - Connect Four:   drop piece in Column         -> drop(Column)
%                   drop(Column)                 -> drop(Column)
%
% Operators are declared in this module so read_move/4 can parse text with
% module(dsl). install_operators/0,1 copies them into another module when the
% caller wants to write phrases directly in source code or at the toplevel.

:- op(700, fy, remove).
:- op(650, xfx, from).
:- op(700, fy, place).
:- op(650, xfx, at).
:- op(700, fy, drop).
:- op(650, xfx, in).

:- multifile move_translation/4.

% move_operator(+Priority, +Type, +Name)
% Enumerates the operators that make up the readable move grammar. Keeping them
% in one predicate lets install_operators/1 mirror the same table without
% duplicating the directives.
move_operator(700, fy, remove).
move_operator(650, xfx, from).
move_operator(700, fy, place).
move_operator(650, xfx, at).
move_operator(700, fy, drop).
move_operator(650, xfx, in).

%% install_operators/0
% Installs the move grammar in the user module for toplevel/source use.
install_operators :-
    install_operators(user).

%% install_operators(+Module)
% Installs the move grammar in Module. Calling it twice is harmless because
% op/3 simply replaces an existing declaration with the same shape.
install_operators(Module) :-
    must_be(atom, Module),
    forall(move_operator(Priority, Type, Name),
           Module:op(Priority, Type, Name)).

% ---------------------------------------------------------------------------
% Text parsing
% ---------------------------------------------------------------------------

%% read_move(+Text, +Game, +State, -Move)
% Parses Text as a DSL phrase and translates it into the internal Move term for
% Game in State. Text may be an atom or a string. Syntax errors propagate as
% Prolog syntax_error terms; shape/type errors are raised by parse_move/4.
read_move(Text, Game, State, Move) :-
    dsl_text(Text, Atom),
    read_dsl_term(Atom, DslTerm),
    parse_move(Game, State, DslTerm, Move).

% dsl_text(+Input, -Atom)
% Accepts both atom and string spellings so callers can use either literal
% style without converting it themselves.
dsl_text(Text, Atom) :-
    (   atom(Text)
    ->  Atom = Text
    ;   string(Text)
    ->  atom_string(Atom, Text)
    ;   type_error(dsl_text, Text)
    ).

% read_dsl_term(+Atom, -Term)
% Reads one term using the dsl module's operator table. module(dsl) is what makes
% phrases such as "remove 2 from 1" parse even when the caller never installed
% the operators in its own module.
read_dsl_term(Atom, Term) :-
    catch(read_term_from_atom(Atom, Term, [module(dsl)]),
          Error,
          throw(Error)).

% ---------------------------------------------------------------------------
% Translation
% ---------------------------------------------------------------------------

%% parse_move(+Game, +State, +DslTerm, -Move)
% Translates an already parsed DSL term into the internal move representation.
% The state is needed for game-aware checks such as the Tic-Tac-Toe mark, but
% legality (bounds, occupancy, heap size) is deliberately left to the arbiter.
parse_move(Game, State, DslTerm, Move) :-
    must_be(atom, Game),
    (   move_translation(Game, State, DslTerm, Move)
    ->  true
    ;   domain_error(dsl_move(Game), DslTerm)
    ).

% Nim: "remove Amount from Heap" mirrors remove(Heap, Amount).
move_translation(nim, _State, remove(from(Amount, Heap)), remove(Heap, Amount)) :-
    !,
    must_be(integer, Amount),
    must_be(integer, Heap).

% Nim: canonical term is accepted unchanged.
move_translation(nim, _State, remove(Heap, Amount), remove(Heap, Amount)) :-
    !,
    must_be(integer, Heap),
    must_be(integer, Amount).

% Tic-Tac-Toe: the explicit mark must match the player to move.
move_translation(tic_tac_toe, State, place(at(Mark, Position)),
                  place(Row, Col)) :-
    !,
    position_pair(Position, Row, Col),
    must_be(integer, Row),
    must_be(integer, Col),
    expect_mark(State, Mark).

% Tic-Tac-Toe: canonical term is accepted unchanged; the state already knows
% whose move it is.
move_translation(tic_tac_toe, _State, place(Row, Col), place(Row, Col)) :-
    !,
    must_be(integer, Row),
    must_be(integer, Col).

% Connect Four: "drop piece in Column" mirrors drop(Column).
move_translation(connect_four, _State, drop(in(piece, Column)), drop(Column)) :-
    !,
    must_be(integer, Column).

% Connect Four: canonical term is accepted unchanged.
move_translation(connect_four, _State, drop(Column), drop(Column)) :-
    !,
    must_be(integer, Column).

% position_pair(+Term, -Row, -Col)
% Accepts the (Row, Col) tuple used by the DSL and also a Row-Col pair, which is
% convenient when phrases are built programmatically.
position_pair((Row, Col), Row, Col).
position_pair(Row-Col, Row, Col).

% expect_mark(+State, +Mark)
% Rejects a phrase that names a mark other than the player to move. This is a
% DSL-level consistency check, not a rules check, so it fails with a typed
% domain error that names the expected player.
expect_mark(State, Mark) :-
    game:current_player(tic_tac_toe, State, Player),
    (   Mark == Player
    ->  true
    ;   domain_error(current_player(Player), Mark)
    ).

% ---------------------------------------------------------------------------
% Formatting and engine integration
% ---------------------------------------------------------------------------

%% move_text(+Game, +State, +Move, -Text)
% Renders an internal move as a readable DSL phrase. Rendering includes the
% current mark for Tic-Tac-Toe so the result can be read back by read_move/4.
move_text(nim, _State, remove(Heap, Amount), Text) :-
    format(atom(Text), 'remove ~w from ~w', [Amount, Heap]).
move_text(tic_tac_toe, State, place(Row, Col), Text) :-
    game:current_player(tic_tac_toe, State, Mark),
    format(atom(Text), 'place ~w at (~w,~w)', [Mark, Row, Col]).
move_text(connect_four, _State, drop(Column), Text) :-
    format(atom(Text), 'drop piece in ~w', [Column]).

%% try_text(+Match, +Text, -Outcome)
% End-to-end entry point: resolves Game/State from Match, parses Text, then
% routes the internal move through mesalog:try_move/3. Validation, application,
% and structured errors therefore stay in the normal engine pipeline.
try_text(Match, Text, Outcome) :-
    engine:match_game(Match, Game),
    engine:match_state(Match, State),
    read_move(Text, Game, State, Move),
    mesalog:try_move(Match, Move, Outcome).
