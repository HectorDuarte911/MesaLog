:- module(phase6_validation_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/engine').
:- use_module('../src/statistics').
:- use_module('../src/dsl').
:- use_module('../src/mesalog').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').
:- use_module('../examples/statistics_demo').

% Phase 6, Subphase 4: end-to-end validation and demos.
%
% The suite closes the phase by combining the move DSL with history recording
% and the aggregate reports: readable text becomes a recorded move, recorded
% moves render back to readable text, full matches keep known results, recording
% does not alter engine behavior, clearing resets every report, and the runnable
% statistics demo covers the whole stack.

play_plain(Match, Final) :-
    (   engine:match_status(Match, finished(_))
    ->  Final = Match
    ;   engine:step_match(Match, _, Next),
        play_plain(Next, Final)
    ).

play_and_check(Game, Controllers, ExpectedResult, ExpectedPlies) :-
    engine:init_match(Game, Controllers, Start),
    statistics:play_match(Start, Id, Final),
    engine:match_status(Final, Status),
    statistics:history_match(Id, Game, Controllers, StoredResult),
    statistics:move_count(Id, Plies),
    assertion(Status == finished(ExpectedResult)),
    assertion(StoredResult == ExpectedResult),
    assertion(Plies == ExpectedPlies).

:- begin_tests(phase6_validation).

test(dsl_move_is_recorded_with_its_state) :-
    statistics:clear_history,
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Start),
    statistics:record_match(Start, Id),
    engine:match_state(Start, Before),
    dsl:read_move('place x at (2,2)', tic_tac_toe, Before, Move),
    mesalog:try_move(Start, Move, ok(Next)),
    statistics:record_step(Id, Move, Next),
    statistics:history_move(Id, 1, x, RecordedMove),
    statistics:history_state(Id, 1, After),
    engine:match_state(Next, ExpectedAfter),
    statistics:move_count(Id, 1),
    assertion(RecordedMove == place(2, 2)),
    assertion(After == ExpectedAfter).

test(illegal_dsl_text_is_not_recorded) :-
    statistics:clear_history,
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Start),
    statistics:record_match(Start, Id),
    dsl:try_text(Start, 'place x at (9,9)', Outcome),
    assertion(Outcome == error(out_of_bounds(row_col(9, 9),
                                             bounds(1, 3, 1, 3)))),
    statistics:move_count(Id, 0),
    findall(Move, statistics:history_move(Id, _, _, Move), Moves),
    assertion(Moves == []).

test(recorded_moves_round_trip_through_dsl) :-
    statistics:clear_history,
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Start),
    statistics:play_match(Start, Id, _Final),
    forall(statistics:history_move(Id, Step, _Player, Move), (
        PreviousStep is Step - 1,
        statistics:history_state(Id, PreviousStep, Before),
        dsl:move_text(tic_tac_toe, Before, Move, Text),
        dsl:read_move(Text, tic_tac_toe, Before, Parsed),
        assertion(Parsed == Move)
    )).

test(full_matches_record_known_results) :-
    statistics:clear_history,
    play_and_check(nim,
                   [player1-first_legal, player2-first_legal],
                   win(player2), 12),
    play_and_check(tic_tac_toe,
                   [x-first_legal, o-first_legal],
                   win(x), 7),
    play_and_check(connect_four,
                   [red-first_legal, yellow-first_legal],
                   win(red), 19),
    statistics:match_count(Matches),
    statistics:completed_match_count(Completed),
    statistics:wins_by_game(nim, NimWins),
    statistics:wins_by_game(tic_tac_toe, TttWins),
    statistics:wins_by_game(connect_four, C4Wins),
    statistics:move_count_by_game(nim, NimMoves),
    statistics:move_count_by_game(tic_tac_toe, TttMoves),
    statistics:move_count_by_game(connect_four, C4Moves),
    assertion(Matches == 3),
    assertion(Completed == 3),
    assertion(NimWins == 1),
    assertion(TttWins == 1),
    assertion(C4Wins == 1),
    assertion(NimMoves == 12),
    assertion(TttMoves == 7),
    assertion(C4Moves == 19).

test(recording_preserves_engine_results) :-
    statistics:clear_history,
    Controllers = [player1-first_legal, player2-first_legal],
    engine:init_match(nim, Controllers, PlainStart),
    play_plain(PlainStart, PlainFinal),
    engine:init_match(nim, Controllers, RecordedStart),
    statistics:play_match(RecordedStart, _Id, RecordedFinal),
    engine:match_state(PlainFinal, PlainState),
    engine:match_state(RecordedFinal, RecordedState),
    engine:match_status(PlainFinal, PlainResult),
    engine:match_status(RecordedFinal, RecordedResult),
    assertion(PlainState == RecordedState),
    assertion(PlainResult == RecordedResult),
    statistics:match_count(1),
    statistics:completed_match_count(1).

test(clearing_history_resets_every_report) :-
    statistics:clear_history,
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Start),
    statistics:play_match(Start, _Id, _Final),
    statistics:match_count(Before),
    statistics:player_statistics(x, BeforeSummary),
    statistics:clear_history,
    statistics:match_count(After),
    statistics:completed_match_count(Completed),
    statistics:draw_count(Draws),
    statistics:clear_history,
    statistics:match_count(StillEmpty),
    assertion(Before == 1),
    assertion(BeforeSummary == summary(1, 1, 0, 0)),
    assertion(After == 0),
    assertion(Completed == 0),
    assertion(Draws == 0),
    assertion(StillEmpty == 0),
    assertion(\+ statistics:move_count_by_game(tic_tac_toe, _)),
    assertion(\+ statistics:player_statistics(x, _)).

test(statistics_demo_runs_successfully) :-
    statistics:clear_history,
    with_output_to(atom(Output), statistics_demo:demo),
    assertion(sub_atom(Output, _, _, _, 'Recorded matches')),
    assertion(sub_atom(Output, _, _, _, 'scripted tic_tac_toe draw')),
    assertion(sub_atom(Output, _, _, _, 'Move history for the Nim match')),
    assertion(sub_atom(Output, _, _, _, 'Aggregate statistics')),
    assertion(sub_atom(Output, _, _, _, 'per game (matches, wins, draws, moves)')),
    assertion(sub_atom(Output, _, _, _, 'outcomes')),
    assertion(sub_atom(Output, _, _, _, 'players')),
    assertion(sub_atom(Output, _, _, _, 'controllers')),
    assertion(sub_atom(Output, _, _, _, 'Cleared history')),
    statistics:match_count(Remaining),
    assertion(Remaining == 0).

:- end_tests(phase6_validation).
