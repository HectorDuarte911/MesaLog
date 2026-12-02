:- module(phase6_dsl_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/game').
:- use_module('../src/engine').
:- use_module('../src/dsl',
              [parse_move/4, read_move/4, move_text/4, install_operators/0,
               install_operators/1, move_translation/4]).
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 6, Subphase 1: readable move DSL.
%
% The suite checks operator declarations, text parsing, translation to internal
% moves, game-aware mark handling, canonical-term passthrough, round trips, and
% the end-to-end path through mesalog validation and engine application.

empty_ttt(ttt_state([[e,e,e],[e,e,e],[e,e,e]], x)).

empty_c4(c4_state([[e,e,e,e,e,e,e],
                   [e,e,e,e,e,e,e],
                   [e,e,e,e,e,e,e],
                   [e,e,e,e,e,e,e],
                   [e,e,e,e,e,e,e],
                   [e,e,e,e,e,e,e]], red)).

sample_nim(nim_state([3,4,5], player1)).

:- begin_tests(phase6_dsl).

test(operators_are_declared) :-
    read_term_from_atom('remove 2 from 1', Nim, [module(dsl)]),
    read_term_from_atom('place x at (2,3)', Ttt, [module(dsl)]),
    read_term_from_atom('drop piece in 4', C4, [module(dsl)]),
    assertion(Nim == remove(from(2, 1))),
    assertion(Ttt == place(at(x, (2, 3)))),
    assertion(C4 == drop(in(piece, 4))).

test(reads_nim_phrase) :-
    sample_nim(State),
    dsl:read_move('remove 2 from 1', nim, State, Move),
    assertion(Move == remove(1, 2)).

test(reads_nim_phrase_with_trailing_period) :-
    sample_nim(State),
    dsl:read_move('remove 2 from 1.', nim, State, Move),
    assertion(Move == remove(1, 2)).

test(reads_nim_canonical_term) :-
    sample_nim(State),
    dsl:parse_move(nim, State, remove(1, 2), Move),
    assertion(Move == remove(1, 2)).

test(rejects_non_integer_nim_amount) :-
    sample_nim(State),
    catch(dsl:read_move('remove two from 1', nim, State, _),
          error(type_error(integer, two), _),
          true).

test(reads_tic_tac_toe_phrase_with_mark) :-
    empty_ttt(State),
    dsl:read_move('place x at (2,3)', tic_tac_toe, State, Move),
    assertion(Move == place(2, 3)).

test(reads_tic_tac_toe_canonical_term) :-
    empty_ttt(State),
    dsl:parse_move(tic_tac_toe, State, place(2, 3), Move),
    assertion(Move == place(2, 3)).

test(tic_tac_toe_mark_must_match_the_player_to_move) :-
    empty_ttt(State),
    catch(dsl:read_move('place o at (1,1)', tic_tac_toe, State, _),
          error(domain_error(current_player(x), o), _),
          true).

test(tic_tac_toe_mark_follows_the_state_after_a_turn) :-
    State = ttt_state([[x,e,e],[e,e,e],[e,e,e]], o),
    dsl:read_move('place o at (1,2)', tic_tac_toe, State, Move),
    assertion(Move == place(1, 2)).

test(reads_connect_four_phrase) :-
    empty_c4(State),
    dsl:read_move('drop piece in 4', connect_four, State, Move),
    assertion(Move == drop(4)).

test(reads_connect_four_canonical_term) :-
    empty_c4(State),
    dsl:parse_move(connect_four, State, drop(4), Move),
    assertion(Move == drop(4)).

test(rejects_non_integer_column) :-
    empty_c4(State),
    catch(dsl:read_move('drop piece in four', connect_four, State, _),
          error(type_error(integer, four), _),
          true).

test(unknown_phrase_is_rejected) :-
    sample_nim(State),
    catch(dsl:parse_move(nim, State, unexpected_phrase, _),
          error(domain_error(dsl_move(nim), unexpected_phrase), _),
          true).

test(unknown_game_is_rejected) :-
    catch(dsl:parse_move(chess, no_state, drop(1), _),
          error(domain_error(dsl_move(chess), drop(1)), _),
          true).

test(nim_move_text_round_trips) :-
    sample_nim(State),
    dsl:move_text(nim, State, remove(1, 2), Text),
    dsl:read_move(Text, nim, State, Move),
    assertion(Move == remove(1, 2)).

test(tic_tac_toe_move_text_round_trips) :-
    empty_ttt(State),
    dsl:move_text(tic_tac_toe, State, place(2, 3), Text),
    dsl:read_move(Text, tic_tac_toe, State, Move),
    assertion(Move == place(2, 3)).

test(connect_four_move_text_round_trips) :-
    empty_c4(State),
    dsl:move_text(connect_four, State, drop(4), Text),
    dsl:read_move(Text, connect_four, State, Move),
    assertion(Move == drop(4)).

test(string_input_is_accepted) :-
    sample_nim(State),
    dsl:read_move("remove 2 from 1", nim, State, Move),
    assertion(Move == remove(1, 2)).

test(syntax_errors_are_reported) :-
    sample_nim(State),
    catch(dsl:read_move('remove 2 from', nim, State, _),
          error(syntax_error(_), _),
          true).

test(install_operators_makes_phrases_readable_in_a_module) :-
    dsl:install_operators(phase6_dsl_tests),
    read_term_from_atom('remove 2 from 1', Term,
                        [module(phase6_dsl_tests)]),
    assertion(Term == remove(from(2, 1))).

test(install_operators_is_idempotent) :-
    dsl:install_operators(phase6_dsl_tests),
    dsl:install_operators(phase6_dsl_tests),
    assertion(current_op(700, fy, remove)).

test(parsing_does_not_check_legality) :-
    empty_ttt(State),
    dsl:parse_move(tic_tac_toe, State, place(9, 9), Move),
    assertion(Move == place(9, 9)).

test(dsl_try_text_applies_a_valid_nim_phrase) :-
    engine:init_match(nim, [player1-first_legal, player2-first_legal], Match),
    engine:match_state(Match, State),
    dsl:try_text(Match, 'remove 2 from 1', ok(NextMatch)),
    engine:match_state(NextMatch, NextState),
    game:apply_move(nim, State, remove(1, 2), ExpectedState),
    assertion(NextState == ExpectedState).

test(dsl_try_text_reports_arbiter_rejections) :-
    engine:init_match(nim, [player1-first_legal, player2-first_legal], Match),
    dsl:try_text(Match, 'remove 99 from 1', Outcome),
    assertion(Outcome == error(invalid_amount(amount(99, 3)))).

test(dsl_try_text_reports_out_of_bounds_from_the_arbiter) :-
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Match),
    dsl:try_text(Match, 'place x at (9,9)', Outcome),
    assertion(Outcome == error(out_of_bounds(row_col(9, 9),
                                             bounds(1, 3, 1, 3)))).

test(dsl_try_text_reports_a_finished_match) :-
    Match = match(nim, nim_state([0,0,0], player1), [player1-first_legal]),
    dsl:try_text(Match, 'remove 1 from 1', Outcome),
    assertion(Outcome == error(game_finished(win(player2)))).

test(dsl_try_text_applies_a_tic_tac_toe_phrase) :-
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Match),
    engine:match_state(Match, State),
    dsl:try_text(Match, 'place x at (1,1)', ok(NextMatch)),
    engine:match_state(NextMatch, NextState),
    game:apply_move(tic_tac_toe, State, place(1, 1), ExpectedState),
    assertion(NextState == ExpectedState).

test(dsl_try_text_applies_a_connect_four_phrase) :-
    engine:init_match(connect_four, [red-first_legal, yellow-first_legal],
                      Match),
    engine:match_state(Match, State),
    dsl:try_text(Match, 'drop piece in 4', ok(NextMatch)),
    engine:match_state(NextMatch, NextState),
    game:apply_move(connect_four, State, drop(4), ExpectedState),
    assertion(NextState == ExpectedState).

test(dsl_try_text_rejects_a_wrong_ttt_mark) :-
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Match),
    catch(dsl:try_text(Match, 'place o at (1,1)', _),
          error(domain_error(current_player(x), o), _),
          true).

:- end_tests(phase6_dsl).
