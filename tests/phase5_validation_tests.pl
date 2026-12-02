:- module(phase5_validation_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/game').
:- use_module('../src/ai').
:- use_module('../src/heuristics', []).
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').
:- use_module('../examples/heuristics_demo').

:- multifile heuristics:profile/2.

% Phase 5, Subphase 5: end-to-end validation and demos.
%
% The suite closes the phase by combining profiles with real search, checking
% known game-theory results, profile/weighted equivalence, score bounds,
% configuration edge cases, and the runnable heuristic demo.

shipped_profiles([balanced, solid, default, aggressive, tactical,
                  nim_control, nim_endgame]).

profile_game(balanced, nim).
profile_game(balanced, tic_tac_toe).
profile_game(balanced, connect_four).
profile_game(solid, nim).
profile_game(solid, tic_tac_toe).
profile_game(solid, connect_four).
profile_game(default, nim).
profile_game(default, tic_tac_toe).
profile_game(default, connect_four).
profile_game(aggressive, tic_tac_toe).
profile_game(aggressive, connect_four).
profile_game(tactical, tic_tac_toe).
profile_game(tactical, connect_four).
profile_game(nim_control, nim).
profile_game(nim_endgame, nim).

sample_state(nim, nim_state([1,2,3], player1)).
sample_state(tic_tac_toe, ttt_state([[x,x,e],[o,o,x],[o,e,o]], x)).
sample_state(connect_four,
             c4_state([[e,e,e,e,e,e,e],
                       [e,e,e,e,e,e,e],
                       [e,e,e,e,e,e,e],
                       [e,e,e,e,e,e,e],
                       [e,red,e,e,e,e,e],
                       [yellow,red,yellow,e,e,e,e]], yellow)).

player_for(nim, player1).
player_for(tic_tac_toe, x).
player_for(connect_four, yellow).

search_position(tic_tac_toe, ttt_state([[x,e,e],[e,o,e],[e,e,x]], x), x, 2).
search_position(tic_tac_toe, ttt_state([[x,o,e],[e,x,e],[e,e,o]], x), x, 2).
search_position(tic_tac_toe, ttt_state([[x,x,e],[o,o,x],[o,e,o]], x), x, 2).
search_position(nim, nim_state([1,2], player1), player1, 4).
search_position(nim, nim_state([1,2,3], player1), player1, 4).

balanced_weights(weighted([material-2, center-1, mobility-2])).

:- begin_tests(phase5_validation).

test(all_shipped_profiles_evaluate_within_bounds) :-
    heuristics:load_profiles,
    forall((shipped_profiles(Profile),
            profile_game(Profile, Game),
            sample_state(Game, State),
            player_for(Game, Perspective)),
           (   heuristics:evaluate(profile(Profile), Game, State,
                                   Perspective, Score),
               assertion(number(Score)),
               assertion(Score >= -1),
               assertion(Score =< 1)
           )).

test(profile_evaluation_matches_equivalent_weighted_heuristic) :-
    heuristics:load_profiles,
    balanced_weights(Weights),
    forall((profile_game(balanced, Game),
            sample_state(Game, State),
            player_for(Game, Perspective)),
           (   heuristics:evaluate(profile(balanced), Game, State,
                                   Perspective, ProfileScore),
               heuristics:evaluate(Weights, Game, State, Perspective,
                                   WeightedScore),
               assertion(ProfileScore == WeightedScore)
           )).

test(profile_and_weighted_search_agree) :-
    heuristics:load_profiles,
    balanced_weights(Weights),
    forall(search_position(Game, State, Perspective, Depth), (
        ai:choose_best_move_alpha_beta(Game, State, Perspective, Depth,
                                       profile(balanced), ProfileMove,
                                       ProfileScore),
        ai:choose_best_move_alpha_beta(Game, State, Perspective, Depth,
                                       Weights, WeightedMove, WeightedScore),
        assertion(ProfileMove == WeightedMove),
        assertion(ProfileScore == WeightedScore)
    )).

test(nim_winning_position_keeps_its_best_move) :-
    heuristics:load_profiles,
    ai:choose_best_move(nim, nim_state([1,2], player1), player1, 6,
                        profile(nim_endgame), Move, Score),
    assertion(Move == remove(2,1)),
    assertion(Score == 1).

test(nim_zero_position_stays_losing) :-
    heuristics:load_profiles,
    State = nim_state([1,2,3], player1),
    ai:alpha_beta(nim, State, player1, unlimited, profile(nim_control), Score),
    assertion(Score == -1).

test(tic_tac_toe_takes_an_immediate_win_with_a_profile) :-
    heuristics:load_profiles,
    State = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
    ai:choose_best_move_alpha_beta(tic_tac_toe, State, x, 2,
                                   profile(balanced), Move, Score),
    assertion(Move == place(1,3)),
    assertion(Score == 1).

test(heuristic_search_matches_unheuristic_results) :-
    heuristics:load_profiles,
    ai:choose_best_move(nim, nim_state([1,2], player1), player1, 6,
                        none, PlainMove, PlainScore),
    ai:choose_best_move(nim, nim_state([1,2], player1), player1, 6,
                        profile(nim_control), HeuristicMove, HeuristicScore),
    assertion(PlainMove == HeuristicMove),
    assertion(PlainScore == HeuristicScore).

test(negative_weights_stay_within_score_bounds) :-
    State = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
    heuristics:evaluate(weighted([material- -100, center- -100]),
                        tic_tac_toe, State, x, Score),
    assertion(Score >= -1),
    assertion(Score =< 1).

test(unknown_feature_is_rejected) :-
    State = nim_state([1,2], player1),
    catch(ai:minimax(nim, State, player1, 1, weighted([bogus-1]), _),
          error(domain_error(feature, bogus), _),
          true).

test(empty_weights_are_rejected) :-
    State = nim_state([1,2], player1),
    catch(ai:minimax(nim, State, player1, 1, weighted([]), _),
          error(domain_error(non_empty_weights, []), _),
          true).

test(unknown_builtin_is_rejected) :-
    State = nim_state([1,2], player1),
    catch(ai:minimax(nim, State, player1, 1, builtin(no_such_builtin), _),
          error(domain_error(builtin_heuristic, no_such_builtin), _),
          true).

test(unknown_profile_is_rejected) :-
    State = nim_state([1,2], player1),
    catch(ai:minimax(nim, State, player1, 1, profile(no_such_profile), _),
          error(domain_error(heuristic_profile, no_such_profile), _),
          true).

test(malformed_weighted_term_is_rejected) :-
    State = nim_state([1,2], player1),
    catch(ai:minimax(nim, State, player1, 1, weighted([not_a_pair]), _),
          error(type_error(weighted_term, not_a_pair), _),
          true).

test(profile_cycle_is_rejected) :-
    catch(heuristics:heuristic_terms(nim, profile(phase5_cycle_a), _),
          error(domain_error(profile_cycle, phase5_cycle_a), _),
          true).

test(heuristics_demo_runs_successfully) :-
    with_output_to(atom(Output), heuristics_demo:demo),
    assertion(sub_atom(Output, _, _, _, 'Available heuristic profiles')),
    assertion(sub_atom(Output, _, _, _, 'Heuristic evaluation')),
    assertion(sub_atom(Output, _, _, _, 'Alpha-beta depth 2')),
    assertion(sub_atom(Output, _, _, _, 'per-agent heuristics')),
    assertion(sub_atom(Output, _, _, _, 'finished after')).

:- end_tests(phase5_validation).

% Test-only cycle used to exercise the phase 5.5 error path through the public
% heuristic compiler.
heuristics:profile(phase5_cycle_a, profile(phase5_cycle_b)).
heuristics:profile(phase5_cycle_b, profile(phase5_cycle_a)).
