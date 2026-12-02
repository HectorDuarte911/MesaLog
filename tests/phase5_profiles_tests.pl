:- module(phase5_profiles_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/game').
:- use_module('../src/heuristics',
              [available_profiles/1,
               config_directory/1,
               evaluate/5,
               heuristic_terms/3,
               load_profile/1,
               load_profiles/0]).
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 5, Subphase 3: named profiles and configuration loading.
%
% Tests cover loading config/profiles.pl, profile composition, game-aware
% validation, cycle detection, missing files, and evaluation through the same
% weighted path used by builtins and custom heuristics.

:- multifile heuristics:profile/2.

% Test-only profiles for validation scenarios. They use the same multifile hook
% as config/profiles.pl, so they exercise the real profile resolution path.
heuristics:profile(test_material, builtin(material)).
heuristics:profile(loop_a, profile(loop_b)).
heuristics:profile(loop_b, profile(loop_a)).
heuristics:profile(empty_profile, weighted([])).
heuristics:profile(unknown_feature_profile, weighted([not_a_feature-1])).

% Tic-Tac-Toe position with a clear material and center imbalance.
ttt_position(ttt_state([[x,x,e],[o,o,x],[o,e,o]], x)).

nim_position(nim_state([1,2], player1)).

close_to(A, B) :-
    Difference is abs(A - B),
    Difference < 0.0000001.

:- begin_tests(phase5_profiles).

test(config_directory_points_to_the_project_configuration) :-
    heuristics:config_directory(Dir),
    directory_file_path(Dir, 'profiles.pl', File),
    assertion(exists_file(File)).

test(load_profiles_exposes_named_configurations) :-
    heuristics:load_profiles,
    heuristics:available_profiles(Profiles),
    assertion(memberchk(balanced, Profiles)),
    assertion(memberchk(aggressive, Profiles)),
    assertion(memberchk(nim_endgame, Profiles)).

test(available_profiles_is_sorted_and_unique) :-
    heuristics:load_profiles,
    heuristics:available_profiles(Profiles),
    sort(Profiles, Sorted),
    assertion(Profiles == Sorted).

test(profile_compiles_to_weighted_terms) :-
    heuristics:load_profiles,
    heuristics:heuristic_terms(tic_tac_toe, profile(balanced), Terms),
    assertion(Terms == [material-2, center-1, mobility-2]).

test(profile_can_compose_another_profile) :-
    heuristics:load_profiles,
    heuristics:heuristic_terms(tic_tac_toe, profile(default), Terms),
    assertion(Terms == [material-2, center-1, mobility-2]).

test(profile_can_wrap_a_builtin) :-
    heuristics:heuristic_terms(tic_tac_toe, profile(test_material), Terms),
    assertion(Terms == [material-1]).

test(profile_evaluation_matches_explicit_weighted_heuristic) :-
    heuristics:load_profiles,
    ttt_position(State),
    heuristics:evaluate(profile(balanced), tic_tac_toe, State, x,
                        ProfileScore),
    heuristics:evaluate(weighted([material-2, center-1, mobility-2]),
                        tic_tac_toe, State, x, DirectScore),
    assertion(close_to(ProfileScore, DirectScore)).

test(balanced_profile_works_across_games) :-
    heuristics:load_profiles,
    ttt_position(TttState),
    nim_position(NimState),
    game:initial_state(connect_four, C4State),
    heuristics:evaluate(profile(balanced), tic_tac_toe, TttState, x,
                        TttScore),
    heuristics:evaluate(profile(balanced), nim, NimState, player1, NimScore),
    heuristics:evaluate(profile(balanced), connect_four, C4State, red,
                        C4Score),
    assertion((TttScore >= -1, TttScore =< 1)),
    assertion((NimScore >= -1, NimScore =< 1)),
    assertion((C4Score >= -1, C4Score =< 1)).

test(aggressive_profile_uses_extended_board_features) :-
    heuristics:load_profiles,
    heuristics:heuristic_terms(tic_tac_toe, profile(aggressive), Terms),
    assertion(Terms == [open_threats-6, pressure-3, mobility-1]),
    ttt_position(State),
    heuristics:evaluate(profile(aggressive), tic_tac_toe, State, x, Score),
    assertion(Score >= -1),
    assertion(Score =< 1).

test(nim_endgame_profile_scores_immediate_win) :-
    heuristics:load_profiles,
    heuristics:heuristic_terms(nim, profile(nim_endgame), Terms),
    assertion(Terms == [endgame-5, threats-2, mobility-1]),
    heuristics:evaluate(profile(nim_endgame), nim, nim_state([3], player1),
                        player1, Score),
    assertion(close_to(Score, 0.75)).

test(profile_validation_is_game_aware) :-
    heuristics:load_profiles,
    catch(heuristics:heuristic_terms(nim, profile(aggressive), _),
          error(E, _),
          true),
    assertion(E == domain_error(feature, open_threats)).

test(unknown_profile_is_rejected) :-
    catch(heuristics:heuristic_terms(nim, profile(no_such_profile), _),
          error(E, _),
          true),
    assertion(E == domain_error(heuristic_profile, no_such_profile)).

test(profile_cycle_is_rejected) :-
    catch(heuristics:heuristic_terms(nim, profile(loop_a), _),
          error(E, _),
          true),
    assertion(E == domain_error(profile_cycle, loop_a)).

test(empty_profile_weights_are_rejected) :-
    catch(heuristics:heuristic_terms(nim, profile(empty_profile), _),
          error(E, _),
          true),
    assertion(E == domain_error(non_empty_weights, [])).

test(unknown_feature_in_profile_is_rejected) :-
    catch(heuristics:heuristic_terms(nim, profile(unknown_feature_profile), _),
          error(E, _),
          true),
    assertion(E == domain_error(feature, not_a_feature)).

test(missing_profile_file_raises_existence_error) :-
    catch(heuristics:load_profile(no_such_profile_file), error(E, _), true),
    assertion(E = existence_error(profile_file, _)).

test(load_profile_loads_the_named_file) :-
    heuristics:load_profile(profiles),
    heuristics:available_profiles(Profiles),
    assertion(memberchk(balanced, Profiles)).

test(loading_profiles_twice_is_idempotent) :-
    heuristics:load_profiles,
    heuristics:available_profiles(First),
    heuristics:load_profiles,
    heuristics:available_profiles(Second),
    assertion(First == Second).

test(profile_evaluation_does_not_mutate_state) :-
    heuristics:load_profiles,
    ttt_position(State),
    Copy = State,
    heuristics:evaluate(profile(aggressive), tic_tac_toe, State, x, _),
    assertion(State == Copy).

:- end_tests(phase5_profiles).
