:- module(phase6_statistics_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/engine').
:- use_module('../src/game').
:- use_module('../src/statistics').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').

% Phase 6, Subphase 2: match history.
%
% The suite checks metadata, generated and explicit identifiers, state/move/event
% recording, result finalization, full recorded matches, clearing, and the
% guarantee that recording does not alter the original match terms.

nim_match(Match) :-
    engine:init_match(nim, [player1-first_legal, player2-first_legal], Match).

ttt_match(Match) :-
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Match).

terminal_nim_match(Match) :-
    Match = match(nim, nim_state([0, 0, 0], player1),
                  [player1-first_legal, player2-first_legal]).

last_event(Id, Event, Detail) :-
    history_event(Id, Sequence, Event, Detail),
    \+ ( history_event(Id, Later, _Event, _Detail),
         Later > Sequence
       ).

:- begin_tests(phase6_statistics).

test(records_initial_match_metadata) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, history1),
    statistics:match_history(history1, nim, Controllers, Initial, ongoing),
    assertion(Controllers == [player1-first_legal, player2-first_legal]),
    engine:match_state(Match, InitialState),
    assertion(Initial == InitialState),
    statistics:history_event(history1, 1, start, Initial).

test(generates_unique_incrementing_ids) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, FirstId),
    statistics:record_match(Match, SecondId),
    assertion(integer(FirstId)),
    assertion(integer(SecondId)),
    assertion(SecondId =:= FirstId + 1).

test(accepts_explicit_atom_and_integer_ids) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, named_history),
    statistics:record_match(Match, 42),
    statistics:history_match(named_history, nim, _, ongoing),
    statistics:history_match(42, nim, _, ongoing).

test(rejects_duplicate_explicit_id) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, duplicate),
    assertion(\+ statistics:record_match(Match, duplicate)).

test(rejects_invalid_history_id) :-
    statistics:clear_history,
    nim_match(Match),
    catch(( statistics:record_match(Match, 1.5),
            fail
          ),
          error(type_error(history_id, 1.5), _),
          true).

test(records_a_single_step) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, history1),
    engine:step_match(Match, Move, NextMatch),
    statistics:record_step(history1, Move, NextMatch),
    statistics:history_move(history1, 1, player1, RecordedMove),
    assertion(RecordedMove == Move),
    statistics:history_state(history1, 0, InitialState),
    engine:match_state(Match, ExpectedInitial),
    assertion(InitialState == ExpectedInitial),
    statistics:history_state(history1, 1, AfterState),
    engine:match_state(NextMatch, ExpectedAfter),
    assertion(AfterState == ExpectedAfter),
    statistics:move_count(history1, 1),
    statistics:history_event(history1, 2, move(1, player1, Move), AfterState).

test(records_multiple_steps_and_turns) :-
    statistics:clear_history,
    nim_match(Start),
    statistics:record_match(Start, history1),
    engine:step_match(Start, FirstMove, AfterFirst),
    statistics:record_step(history1, FirstMove, AfterFirst),
    engine:step_match(AfterFirst, SecondMove, AfterSecond),
    statistics:record_step(history1, SecondMove, AfterSecond),
    statistics:history_move(history1, 1, player1, FirstMove),
    statistics:history_move(history1, 2, player2, SecondMove),
    statistics:move_count(history1, 2),
    findall(Step, statistics:history_state(history1, Step, _), Steps),
    assertion(Steps == [0, 1, 2]).

test(recorded_step_wraps_engine_step) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, history1),
    statistics:recorded_step(history1, Match, Move, NextMatch),
    statistics:history_move(history1, 1, player1, Move),
    engine:match_state(NextMatch, AfterState),
    statistics:history_state(history1, 1, AfterState),
    statistics:move_count(history1, 1).

test(records_custom_events) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, history1),
    statistics:record_event(history1, note(opening), 42),
    statistics:history_event(history1, 2, note(opening), 42).

test(finish_history_stores_result_and_end_event) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, history1),
    statistics:finish_history(history1, win(player1)),
    statistics:history_match(history1, nim, _, win(player1)),
    statistics:history_event(history1, 2, end(win(player1)), win(player1)),
    last_event(history1, end(win(player1)), win(player1)).

test(play_match_records_full_nim_game) :-
    statistics:clear_history,
    nim_match(Start),
    statistics:play_match(Start, Id, FinalMatch),
    engine:match_status(FinalMatch, finished(win(player2))),
    statistics:match_history(Id, nim, _, InitialState, win(player2)),
    engine:match_state(Start, InitialState),
    statistics:move_count(Id, 12),
    findall(Step, statistics:history_state(Id, Step, _), Steps),
    length(Steps, 13),
    statistics:history_state(Id, 0, InitialState),
    engine:match_state(FinalMatch, FinalState),
    statistics:history_state(Id, 12, FinalState),
    statistics:history_move(Id, 1, player1, _),
    statistics:history_move(Id, 12, player2, _),
    last_event(Id, end(win(player2)), win(player2)).

test(play_match_records_full_tic_tac_toe_game) :-
    statistics:clear_history,
    ttt_match(Start),
    statistics:play_match(Start, Id, FinalMatch),
    engine:match_status(FinalMatch, finished(win(x))),
    statistics:match_history(Id, tic_tac_toe, _, _, win(x)),
    statistics:move_count(Id, 7),
    statistics:history_move(Id, 1, x, _),
    statistics:history_move(Id, 7, x, _),
    engine:match_state(FinalMatch, FinalState),
    statistics:history_state(Id, 7, FinalState),
    last_event(Id, end(win(x)), win(x)).

test(play_match_on_terminal_match_records_no_moves) :-
    statistics:clear_history,
    terminal_nim_match(Start),
    statistics:play_match(Start, Id, FinalMatch),
    assertion(FinalMatch == Start),
    engine:match_status(FinalMatch, finished(win(player2))),
    statistics:history_match(Id, nim, _, win(player2)),
    statistics:move_count(Id, 0),
    findall(Step, statistics:history_state(Id, Step, _), Steps),
    assertion(Steps == [0]),
    statistics:history_event(Id, 2, end(win(player2)), win(player2)).

test(history_snapshots_are_not_overwritten) :-
    statistics:clear_history,
    nim_match(Start),
    statistics:record_match(Start, history1),
    engine:step_match(Start, FirstMove, AfterFirst),
    statistics:record_step(history1, FirstMove, AfterFirst),
    statistics:history_state(history1, 1, FirstSnapshot),
    engine:step_match(AfterFirst, SecondMove, AfterSecond),
    statistics:record_step(history1, SecondMove, AfterSecond),
    statistics:history_state(history1, 1, FirstSnapshot),
    statistics:history_state(history1, 2, SecondSnapshot),
    assertion(FirstSnapshot \== SecondSnapshot).

test(recording_does_not_change_the_starting_match) :-
    statistics:clear_history,
    nim_match(Start),
    engine:match_state(Start, InitialState),
    statistics:play_match(Start, _Id, FinalMatch),
    engine:match_state(Start, StillInitial),
    assertion(StillInitial == InitialState),
    assertion(Start \== FinalMatch).

test(unknown_history_operations_fail) :-
    statistics:clear_history,
    assertion(\+ statistics:record_event(missing, note, x)),
    assertion(\+ statistics:finish_history(missing, draw)).

test(clear_history_removes_every_record) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, first),
    statistics:record_match(Match, second),
    statistics:clear_history,
    findall(Id, statistics:history_match(Id, _, _, _), Ids),
    findall(State, statistics:history_state(_, _, State), States),
    findall(Move, statistics:history_move(_, _, _, Move), Moves),
    findall(Event, statistics:history_event(_, _, Event, _), Events),
    assertion(Ids == []),
    assertion(States == []),
    assertion(Moves == []),
    assertion(Events == []).

test(clear_history_by_id_keeps_other_records) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, first),
    statistics:record_match(Match, second),
    statistics:clear_history(first),
    assertion(\+ statistics:history_match(first, _, _, _)),
    statistics:history_match(second, nim, _, ongoing).

test(clear_history_requires_a_ground_id) :-
    statistics:clear_history,
    catch(( statistics:clear_history(_),
            fail
          ),
          error(instantiation_error, _),
          true).

test(generated_ids_remain_unique_after_clear) :-
    statistics:clear_history,
    nim_match(Match),
    statistics:record_match(Match, FirstId),
    statistics:clear_history,
    statistics:record_match(Match, SecondId),
    assertion(integer(SecondId)),
    assertion(SecondId > FirstId).

:- end_tests(phase6_statistics).
