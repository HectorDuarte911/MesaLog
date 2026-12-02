:- module(phase5_feature_extraction_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/game').
:- use_module('../src/heuristics').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 5, Subphase 2: feature extraction and evaluation.
%
% Tests cover the extended game features contributed in this subphase:
% immediate threats and line pressure for Tic-Tac-Toe and Connect Four, and
% the Nim endgame feature. Every value must stay in [-1, 1] and remain relative
% to the fixed perspective.

close_to(A, B) :-
    Difference is abs(A - B),
    Difference < 0.0000001.

% once/1 keeps direct feature queries deterministic; feature_value/5 is a
% multifile hook and may leave choicepoints for other feature clauses.
feature(Game, State, Perspective, Feature, Value) :-
    once(heuristics:feature_value(Game, State, Perspective, Feature, Value)).

three_red_row([
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [red, red, red, e, e, e, e]
]).

blocked_red_row([
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [red, red, red, yellow, e, e, e]
]).

one_red_row([
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [red, e, e, e, e, e, e]
]).

two_red_row([
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [e, e, e, e, e, e, e],
    [red, red, e, e, e, e, e]
]).

perspective_for_game(tic_tac_toe, x).
perspective_for_game(connect_four, red).
perspective_for_game(nim, player1).

:- begin_tests(phase5_feature_extraction).

test(extended_features_are_registered) :-
    heuristics:available_features(nim, NimFeatures),
    heuristics:available_features(tic_tac_toe, TttFeatures),
    heuristics:available_features(connect_four, C4Features),
    assertion(memberchk(endgame, NimFeatures)),
    assertion(memberchk(open_threats, TttFeatures)),
    assertion(memberchk(pressure, TttFeatures)),
    assertion(memberchk(open_threats, C4Features)),
    assertion(memberchk(pressure, C4Features)).

test(tic_tac_toe_open_threats_counts_immediate_wins) :-
    State = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
    feature(tic_tac_toe, State, x, open_threats, ForX),
    feature(tic_tac_toe, State, o, open_threats, ForO),
    Expected is 1/8,
    assertion(close_to(ForX, -Expected)),
    assertion(close_to(ForO, Expected)).

test(tic_tac_toe_open_threats_detects_the_opponent_threat) :-
    State = ttt_state([[o,o,e],[x,e,e],[e,e,x]], x),
    feature(tic_tac_toe, State, x, open_threats, ForX),
    feature(tic_tac_toe, State, o, open_threats, ForO),
    Expected is 1/8,
    assertion(close_to(ForX, -Expected)),
    assertion(close_to(ForO, Expected)).

test(tic_tac_toe_open_threats_ignores_blocked_lines) :-
    State = ttt_state([[x,x,o],[e,e,e],[e,e,e]], x),
    feature(tic_tac_toe, State, x, open_threats, ForX),
    feature(tic_tac_toe, State, o, open_threats, ForO),
    assertion(ForX =:= 0),
    assertion(ForO =:= 0).

test(tic_tac_toe_pressure_rewards_advanced_open_lines) :-
    State = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
    feature(tic_tac_toe, State, x, pressure, ForX),
    feature(tic_tac_toe, State, o, pressure, ForO),
    Expected is -2/24,
    assertion(close_to(ForX, Expected)),
    assertion(close_to(ForO, -Expected)).

test(tic_tac_toe_pressure_is_neutral_on_symmetric_progress) :-
    State = ttt_state([[o,o,e],[x,e,e],[e,e,x]], x),
    feature(tic_tac_toe, State, x, pressure, ForX),
    feature(tic_tac_toe, State, o, pressure, ForO),
    assertion(ForX =:= 0),
    assertion(ForO =:= 0).

test(tic_tac_toe_extended_features_are_perspective_symmetric) :-
    Positions = [ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
                 ttt_state([[o,o,e],[x,e,e],[e,e,x]], x),
                 ttt_state([[x,e,o],[e,x,e],[o,e,o]], x)],
    forall((member(State, Positions), member(Feature, [open_threats, pressure])),
           (   feature(tic_tac_toe, State, x, Feature, ForX),
               feature(tic_tac_toe, State, o, Feature, ForO),
               Sum is ForX + ForO,
               assertion(close_to(Sum, 0))
           )).

test(connect_four_open_threats_counts_three_in_a_row) :-
    three_red_row(Board),
    State = c4_state(Board, yellow),
    feature(connect_four, State, red, open_threats, ForRed),
    feature(connect_four, State, yellow, open_threats,
                             ForYellow),
    Expected is 1/69,
    assertion(close_to(ForRed, Expected)),
    assertion(close_to(ForYellow, -Expected)).

test(connect_four_open_threats_ignores_blocked_lines) :-
    blocked_red_row(Board),
    State = c4_state(Board, red),
    feature(connect_four, State, red, open_threats, ForRed),
    feature(connect_four, State, yellow, open_threats,
                             ForYellow),
    assertion(ForRed =:= 0),
    assertion(ForYellow =:= 0).

test(connect_four_pressure_rewards_advanced_open_lines) :-
    three_red_row(Board),
    State = c4_state(Board, yellow),
    feature(connect_four, State, red, pressure, ForRed),
    feature(connect_four, State, yellow, pressure, ForYellow),
    Expected is 12/276,
    assertion(close_to(ForRed, Expected)),
    assertion(close_to(ForYellow, -Expected)).

test(connect_four_pressure_grows_with_more_own_pieces) :-
    one_red_row(OneBoard),
    two_red_row(TwoBoard),
    feature(connect_four, c4_state(OneBoard, red),
                             red, pressure, OneValue),
    feature(connect_four, c4_state(TwoBoard, red),
                             red, pressure, TwoValue),
    assertion(OneValue > 0),
    assertion(TwoValue > OneValue).

test(nim_endgame_rewards_the_player_to_move) :-
    OneHeap = nim_state([3], player1),
    OneNonEmpty = nim_state([1,0,0], player1),
    MultipleHeaps = nim_state([1,2], player1),
    feature(nim, OneHeap, player1, endgame, OneHeapP1),
    feature(nim, OneHeap, player2, endgame, OneHeapP2),
    feature(nim, OneNonEmpty, player1, endgame, NonEmptyP1),
    feature(nim, MultipleHeaps, player1, endgame, Multiple),
    assertion(OneHeapP1 =:= 1),
    assertion(OneHeapP2 =:= -1),
    assertion(NonEmptyP1 =:= 1),
    assertion(Multiple =:= 0).

test(nim_endgame_is_neutral_when_the_game_is_over) :-
    State = nim_state([0,0,0], player1),
    feature(nim, State, player1, endgame, Value),
    assertion(Value =:= 0).

test(extended_feature_values_stay_within_the_score_interval) :-
    TttState = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
    three_red_row(Board),
    C4State = c4_state(Board, yellow),
    NimState = nim_state([1,2], player1),
    forall((member(Game-State, [tic_tac_toe-TttState,
                                connect_four-C4State,
                                nim-NimState]),
            perspective_for_game(Game, Perspective),
            heuristics:available_features(Game, Features),
            member(Feature, Features)),
           (   feature(Game, State, Perspective, Feature,
                                        Value),
               assertion(Value >= -1),
               assertion(Value =< 1)
           )).

test(extended_features_combine_in_weighted_heuristics) :-
    State = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
    heuristics:evaluate(weighted([open_threats-3, pressure-1]),
                        tic_tac_toe, State, x, Score),
    Expected is ((3 * -0.125) + (-2/24)) / 4,
    assertion(close_to(Score, Expected)).

test(evaluation_does_not_mutate_extended_state) :-
    three_red_row(Board),
    State = c4_state(Board, yellow),
    Copy = State,
    heuristics:evaluate(weighted([open_threats-2, pressure-1]),
                        connect_four, State, red, _),
    assertion(State == Copy).

:- end_tests(phase5_feature_extraction).
