:- module(phase7_validation_tests, []).

:- use_module(library(plunit)).
:- use_module(library(lists)).
:- use_module('../src/game').
:- use_module('../src/engine').
:- use_module('../src/mesalog').
:- use_module('../src/ai').
:- use_module('../src/ai_stats').
:- use_module('../src/heuristics', []).
:- use_module('../src/statistics').
:- use_module('../src/human', []).
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').
:- use_module('../examples/integration_demo', []).
:- use_module('../examples/statistics_demo', []).

% Phase 7, Subphase 2: expanded validation and representative demos.
%
% The suite turns the integration checks into runnable, repeatable scenarios:
% complete matches on every shipped game with known results, AI-vs-AI play with
% different algorithms and heuristic profiles, human-vs-AI play driven by DSL
% text, profile comparison on a fixed position, and the history/statistics
% queries that summarise the recorded scenarios. It also runs the runnable
% integration demo to make sure the documented walkthrough stays current.

% play_collecting(+Game, +Match, -Moves, -Final)
% Plays to completion and collects the played moves in order.
play_collecting(_Game, Match, [], Match) :-
    engine:match_status(Match, finished(_)),
    !.
play_collecting(Game, Match, [Move|Rest], Final) :-
    engine:step_match(Match, Move, Next),
    play_collecting(Game, Next, Rest, Final).

% play_checked(+Game, +Match, -Moves, -Final)
% Plays to completion while asserting that every selected move was legal in the
% state where it was applied. This catches controllers that bypass the arbiter.
play_checked(_Game, Match, [], Match) :-
    engine:match_status(Match, finished(_)),
    !.
play_checked(Game, Match, [Move|Rest], Final) :-
    engine:match_state(Match, State),
    engine:step_match(Match, Move, Next),
    game:legal_moves(Game, State, LegalMoves),
    assertion(memberchk(Move, LegalMoves)),
    play_checked(Game, Next, Rest, Final).

% known_match(+Game, +Controllers, +Result, +Plies)
% Deterministic full-match scenarios with first_legal controllers. These are the
% same reference results used by the earlier phases, now checked end to end.
known_match(nim, [player1-first_legal, player2-first_legal], win(player2), 12).
known_match(tic_tac_toe, [x-first_legal, o-first_legal], win(x), 7).
known_match(connect_four, [red-first_legal, yellow-first_legal], win(red), 19).

:- begin_tests(phase7_validation,
               [setup(statistics:clear_history),
                cleanup(statistics:clear_history)]).

test(known_matches_reach_reference_results) :-
    statistics:clear_history,
    forall(known_match(Game, Controllers, Result, Plies), (
        engine:init_match(Game, Controllers, Start),
        play_collecting(Game, Start, Moves, Final),
        engine:match_status(Final, Status),
        length(Moves, Count),
        assertion(Status == finished(Result)),
        assertion(Count =:= Plies)
    )).

test(ai_vs_ai_with_mixed_algorithms_and_profiles) :-
    heuristics:load_profiles,
    Controllers = [x-ai(alpha_beta, 2, profile(balanced)),
                   o-ai(minimax, 2, profile(aggressive))],
    engine:init_match(tic_tac_toe, Controllers, Start),
    play_checked(tic_tac_toe, Start, Moves, Final),
    engine:match_status(Final, Status),
    length(Moves, Plies),
    assertion(Status == finished(draw)),
    assertion(Plies =:= 9).

test(profile_choice_changes_the_selected_move) :-
    heuristics:load_profiles,
    State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
    ai:choose_best_move_alpha_beta(tic_tac_toe, State, x, 2,
                                   profile(balanced), BalancedMove, _),
    ai:choose_best_move_alpha_beta(tic_tac_toe, State, x, 2,
                                   profile(aggressive), AggressiveMove, _),
    assertion(BalancedMove == place(1, 2)),
    assertion(AggressiveMove == place(1, 3)),
    assertion(BalancedMove \== AggressiveMove).

test(human_vs_ai_scenario_finishes_legally) :-
    heuristics:load_profiles,
    Script = "place x at (2,2).\nplace x at (1,1).\nplace x at (1,3).\nplace x at (3,1).\nplace x at (3,3).\nplace x at (2,1).\nplace x at (1,2).\nplace x at (3,2).\nplace x at (2,3).\n",
    setup_call_cleanup(
        open_string(Script, Stream),
        with_output_to(atom(Output),
            (   engine:init_match(tic_tac_toe,
                                  [x-human(Stream), o-ai(alpha_beta, 2)],
                                  Start),
                play_checked(tic_tac_toe, Start, Moves, Final)
            )),
        close(Stream)),
    engine:match_status(Final, finished(_Result)),
    length(Moves, Plies),
    assertion(Plies > 0),
    assertion(Plies =< 9),
    assertion(sub_atom(Output, _, _, _, 'x to move')).

test(history_and_statistics_match_the_played_scenario) :-
    statistics:clear_history,
    heuristics:load_profiles,
    Controllers = [x-ai(alpha_beta, 2, profile(balanced)),
                   o-ai(minimax, 2, profile(aggressive))],
    engine:init_match(tic_tac_toe, Controllers, Start),
    statistics:play_match(Start, Id, Final),
    engine:match_status(Final, finished(Result)),
    statistics:history_match(Id, tic_tac_toe, Controllers, StoredResult),
    statistics:move_count(Id, Plies),
    statistics:history_move(Id, 1, FirstPlayer, FirstMove),
    statistics:controller_statistics(ai(alpha_beta, 2, profile(balanced)),
                                     Summary1),
    statistics:controller_statistics(ai(minimax, 2, profile(aggressive)),
                                     Summary2),
    statistics:player_statistics(x, PlayerSummary1),
    statistics:player_statistics(o, PlayerSummary2),
    statistics:outcomes_by_game(tic_tac_toe, draw, DrawCount),
    assertion(Result == draw),
    assertion(StoredResult == Result),
    assertion(Plies =:= 9),
    assertion(FirstPlayer == x),
    assertion(FirstMove == place(2, 2)),
    assertion(Summary1 == summary(1, 0, 0, 1)),
    assertion(Summary2 == summary(1, 0, 0, 1)),
    assertion(PlayerSummary1 == summary(1, 0, 0, 1)),
    assertion(PlayerSummary2 == summary(1, 0, 0, 1)),
    assertion(DrawCount =:= 1).

test(aggregate_queries_cover_multiple_scenarios) :-
    statistics:clear_history,
    heuristics:load_profiles,
    forall(known_match(Game, Controllers, _Result, _Plies), (
        engine:init_match(Game, Controllers, Start),
        statistics:play_match(Start, _, _)
    )),
    engine:init_match(tic_tac_toe,
                      [x-ai(alpha_beta, 2, profile(balanced)),
                       o-ai(minimax, 2, profile(aggressive))],
                      AiStart),
    statistics:play_match(AiStart, _, _),
    statistics:match_count(Matches),
    statistics:completed_match_count(Completed),
    statistics:draw_count(Draws),
    statistics:matches_by_game(tic_tac_toe, TttMatches),
    statistics:matches_by_game(nim, NimMatches),
    statistics:matches_by_game(connect_four, C4Matches),
    assertion(Matches =:= 4),
    assertion(Completed =:= 4),
    assertion(Draws =:= 1),
    assertion(TttMatches =:= 2),
    assertion(NimMatches =:= 1),
    assertion(C4Matches =:= 1),
    statistics:clear_history.

test(integration_demo_runs_successfully) :-
    with_output_to(atom(Output), integration_demo:demo),
    assertion(sub_atom(Output, _, _, _, 'Human vs AI')),
    assertion(sub_atom(Output, _, _, _, 'AI vs AI')),
    assertion(sub_atom(Output, _, _, _, 'Different heuristics')),
    assertion(sub_atom(Output, _, _, _, 'History and statistics')),
    assertion(sub_atom(Output, _, _, _, 'History cleared')).

test(statistics_demo_still_runs) :-
    with_output_to(atom(Output), statistics_demo:demo),
    assertion(sub_atom(Output, _, _, _, 'Recorded matches')),
    assertion(sub_atom(Output, _, _, _, 'Aggregate statistics')),
    assertion(sub_atom(Output, _, _, _, 'Cleared history')).

:- end_tests(phase7_validation).
