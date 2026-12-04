:- module(phase7_polish_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/game').
:- use_module('../src/engine').
:- use_module('../src/mesalog').
:- use_module('../src/heuristics', []).
:- use_module('../src/human').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 7, Subphase 3: configuration and polish.
%
% These checks cover the usability work added for the final phase: a shared
% match display that shows the board plus turn/result, and a human move source
% that tolerates realistic typed input (blank lines, indentation, and an optional
% trailing period) while still routing every candidate move through validation.

:- begin_tests(phase7_polish).

test(display_match_shows_ongoing_turn) :-
    engine:init_match(nim, [player1-first_legal, player2-first_legal], Match),
    with_output_to(string(Output), engine:display_match(Match)),
    assertion(sub_string(Output, _, _, _, "Nim state")),
    assertion(sub_string(Output, _, _, _, "Current player: player1")),
    assertion(sub_string(Output, _, _, _, "Status: ongoing, player1 to move")).

test(display_match_shows_finished_result) :-
    State = ttt_state([[x,x,x],[o,o,e],[e,e,e]], o),
    with_output_to(string(Output),
                   engine:display_match(match(tic_tac_toe, State, []))),
    assertion(sub_string(Output, _, _, _, "Status: finished (win(x))")).

test(display_match_renders_connect_four) :-
    engine:init_match(connect_four, [red-first_legal, yellow-first_legal], Match),
    with_output_to(string(Output), engine:display_match(Match)),
    assertion(sub_string(Output, _, _, _, "Connect Four state")),
    assertion(sub_string(Output, _, _, _, "Status: ongoing, red to move")).

test(display_match_supports_every_game) :-
    forall(member(Game, [nim, tic_tac_toe, connect_four]), (
        engine:init_match(Game, [], Match),
        with_output_to(string(Output), engine:display_match(Match)),
        assertion(Output \== "")
    )).

test(human_input_ignores_whitespace_and_blank_lines) :-
    State = ttt_state([[e,e,e],[e,e,e],[e,e,e]], x),
    setup_call_cleanup(
        open_string("\n   place x at (2,2)   \n", Stream),
        with_output_to(string(_),
            human:human_move(tic_tac_toe, State, Stream, Move)),
        close(Stream)),
    assertion(Move == place(2, 2)).

test(human_input_accepts_trailing_period) :-
    State = ttt_state([[e,e,e],[e,e,e],[e,e,e]], x),
    setup_call_cleanup(
        open_string("place x at (2,2).\n", Stream),
        with_output_to(string(_),
            human:human_move(tic_tac_toe, State, Stream, Move)),
        close(Stream)),
    assertion(Move == place(2, 2)).

test(human_input_retries_after_illegal_move) :-
    State = ttt_state([[x,e,e],[e,e,e],[e,e,e]], o),
    setup_call_cleanup(
        open_string("place o at (1,1)\nplace o at (2,2)\n", Stream),
        with_output_to(string(Output),
            human:human_move(tic_tac_toe, State, Stream, Move)),
        close(Stream)),
    assertion(Move == place(2, 2)),
    assertion(sub_string(Output, _, _, _, "Move rejected")).

test(human_input_reports_syntax_error_then_retries) :-
    State = ttt_state([[e,e,e],[e,e,e],[e,e,e]], x),
    setup_call_cleanup(
        open_string("place x at (\nplace x at (2,2)\n", Stream),
        with_output_to(string(Output),
            human:human_move(tic_tac_toe, State, Stream, Move)),
        close(Stream)),
    assertion(Move == place(2, 2)),
    assertion(sub_string(Output, _, _, _, "Could not parse the move")).

test(human_input_reports_unknown_move_then_retries) :-
    State = ttt_state([[e,e,e],[e,e,e],[e,e,e]], x),
    setup_call_cleanup(
        open_string("fly\nplace x at (2,2)\n", Stream),
        with_output_to(string(Output),
            human:human_move(tic_tac_toe, State, Stream, Move)),
        close(Stream)),
    assertion(Move == place(2, 2)),
    assertion(sub_string(Output, _, _, _, "does not understand the move")).

test(human_input_end_of_file_throws) :-
    State = ttt_state([[e,e,e],[e,e,e],[e,e,e]], x),
    setup_call_cleanup(
        open_string("", Stream),
        with_output_to(string(_),
            catch(human:human_move(tic_tac_toe, State, Stream, _Move),
                  Error, true)),
        close(Stream)),
    assertion(Error = error(end_of_file, _)).

test(human_input_blank_lines_then_eof_throws) :-
    State = ttt_state([[e,e,e],[e,e,e],[e,e,e]], x),
    setup_call_cleanup(
        open_string("\n   \n", Stream),
        with_output_to(string(Output),
            catch(human:human_move(tic_tac_toe, State, Stream, _Move),
                  Error, true)),
        close(Stream)),
    assertion(Error = error(end_of_file, _)),
    assertion(sub_string(Output, _, _, _, "Please enter a move")).

test(default_profile_still_resolves) :-
    heuristics:load_profiles,
    heuristics:heuristic_terms(tic_tac_toe, profile(default), Terms),
    assertion(Terms == [material-2, center-1, mobility-2]).

:- end_tests(phase7_polish).
