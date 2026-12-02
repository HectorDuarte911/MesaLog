:- module(phase5_heuristic_framework_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/game').
:- use_module('../src/heuristics').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 5, Subphase 1: heuristic framework.
%
% Tests cover the common evaluation API, the built-in catalog, weighted custom
% heuristics, game-contributed features, perspective conventions, validation,
% and immutability of states during evaluation.

tic_tac_toe_position(ttt_state([[x,x,e],[o,o,x],[o,e,o]], x)).
nim_zero_position(nim_state([1,2,3], player1)).
nim_live_position(nim_state([3,4,5], player1)).

close_to(A, B) :-
    Difference is abs(A - B),
    Difference < 0.0000001.

:- begin_tests(phase5_heuristic_framework).

test(features_are_contributed_by_each_game) :-
    heuristics:available_features(nim, NimFeatures),
    heuristics:available_features(tic_tac_toe, TttFeatures),
    heuristics:available_features(connect_four, C4Features),
    assertion(NimFeatures == [center, endgame, material, mobility, threats]),
    assertion(TttFeatures == [center, material, mobility, open_threats, pressure]),
    assertion(C4Features == [center, material, mobility, open_threats, pressure]).

test(builtin_catalog_maps_to_weighted_features) :-
    heuristics:builtin_heuristic(material, Material),
    heuristics:builtin_heuristic(positional, Positional),
    heuristics:builtin_heuristic(mobility, Mobility),
    assertion(Material == weighted([material-1])),
    assertion(Positional == weighted([center-1])),
    assertion(Mobility == weighted([mobility-1])).

test(builtins_compile_through_the_same_weighted_path) :-
    heuristics:heuristic_terms(tic_tac_toe, builtin(material), Terms),
    assertion(Terms == [material-1]),
    heuristics:heuristic_terms(tic_tac_toe, builtin(positional), CenterTerms),
    assertion(CenterTerms == [center-1]).

test(tuple_notation_is_accepted_for_custom_weights) :-
    heuristics:heuristic_terms(tic_tac_toe,
                               weighted([(center, 3), (mobility, 1)]), Terms),
    assertion(Terms == [center-3, mobility-1]).

test(material_feature_is_perspective_relative) :-
    tic_tac_toe_position(State),
    ExpectedX is -1/9,
    ExpectedO is 1/9,
    heuristics:evaluate(builtin(material), tic_tac_toe, State, x, ForX),
    heuristics:evaluate(builtin(material), tic_tac_toe, State, o, ForO),
    assertion(close_to(ForX, ExpectedX)),
    assertion(close_to(ForO, ExpectedO)),
    assertion(close_to(ForX, -ForO)).

test(center_feature_rewards_the_perspective_player) :-
    tic_tac_toe_position(State),
    heuristics:evaluate(builtin(positional), tic_tac_toe, State, x, ForX),
    heuristics:evaluate(builtin(positional), tic_tac_toe, State, o, ForO),
    assertion(ForX =:= -1),
    assertion(ForO =:= 1).

test(mobility_feature_uses_perspective_counts) :-
    tic_tac_toe_position(State),
    heuristics:evaluate(builtin(mobility), tic_tac_toe, State, x, ForX),
    heuristics:evaluate(builtin(mobility), tic_tac_toe, State, o, ForO),
    assertion(close_to(ForX, -0.125)),
    assertion(close_to(ForO, 0.125)).

test(weighted_custom_heuristic_uses_normalized_average) :-
    tic_tac_toe_position(State),
    heuristics:evaluate(weighted([center-3, mobility-1]), tic_tac_toe, State,
                        x, Score),
    assertion(close_to(Score, -0.78125)).

test(negative_weights_invert_a_feature) :-
    tic_tac_toe_position(State),
    Expected is 1/9,
    heuristics:evaluate(weighted([material-(-1)]), tic_tac_toe, State, x, Score),
    assertion(close_to(Score, Expected)).

test(scores_are_clamped_to_the_conventional_interval) :-
    tic_tac_toe_position(State),
    heuristics:evaluate(weighted([center-1000000, mobility-1]), tic_tac_toe,
                        State, x, Score),
    assertion(Score >= -1),
    assertion(Score =< 1).

test(nim_mobility_is_relative_to_the_player_to_move) :-
    nim_zero_position(State),
    heuristics:evaluate(builtin(mobility), nim, State, player1, ForP1),
    heuristics:evaluate(builtin(mobility), nim, State, player2, ForP2),
    assertion(ForP1 =:= 1),
    assertion(ForP2 =:= -1).

test(nim_threats_reward_the_player_who_created_a_zero_nim_sum) :-
    nim_zero_position(ZeroState),
    nim_live_position(LiveState),
    heuristics:evaluate(weighted([threats-1]), nim, ZeroState, player1, ForP1),
    heuristics:evaluate(weighted([threats-1]), nim, ZeroState, player2, ForP2),
    heuristics:evaluate(weighted([threats-1]), nim, LiveState, player1, Live),
    assertion(ForP1 =:= -1),
    assertion(ForP2 =:= 1),
    assertion(Live =:= 0).

test(nim_neutral_features_keep_every_builtin_selectable) :-
    nim_live_position(State),
    heuristics:evaluate(builtin(material), nim, State, player1, Material),
    heuristics:evaluate(builtin(positional), nim, State, player1, Positional),
    assertion(Material =:= 0),
    assertion(Positional =:= 0).

test(connect_four_features_are_perspective_relative) :-
    game:initial_state(connect_four, Initial),
    game:apply_move(connect_four, Initial, drop(4), State),
    ExpectedMaterial is 1/42,
    ExpectedCenter is 1/6,
    heuristics:evaluate(builtin(material), connect_four, State, red, Material),
    heuristics:evaluate(builtin(positional), connect_four, State, red, Center),
    heuristics:evaluate(builtin(mobility), connect_four, State, red, Mobility),
    assertion(close_to(Material, ExpectedMaterial)),
    assertion(close_to(Center, ExpectedCenter)),
    assertion(Mobility > 0).

test(perspective_sign_encodes_side_relation) :-
    heuristics:perspective_sign(player1, player1, Sign1),
    heuristics:perspective_sign(player2, player1, Sign2),
    assertion(Sign1 =:= 1),
    assertion(Sign2 =:= -1).

test(evaluation_does_not_mutate_state) :-
    State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], o),
    Copy = State,
    heuristics:evaluate(builtin(material), tic_tac_toe, State, o, _),
    assertion(State == Copy).

test(unknown_feature_is_rejected) :-
    catch(heuristics:heuristic_terms(tic_tac_toe,
                                     weighted([open_threats-5]), _),
          Error, true),
    assertion(Error = error(domain_error(feature, open_threats), _)).

test(empty_weight_list_is_rejected) :-
    catch(heuristics:heuristic_terms(tic_tac_toe, weighted([]), _),
          Error, true),
    assertion(Error = error(domain_error(non_empty_weights, []), _)).

test(unknown_builtin_is_rejected) :-
    catch(heuristics:heuristic_terms(tic_tac_toe, builtin(luck), _),
          Error, true),
    assertion(Error = error(domain_error(builtin_heuristic, luck), _)).

test(unknown_heuristic_term_is_rejected) :-
    catch(heuristics:heuristic_terms(tic_tac_toe, magic, _), Error, true),
    assertion(Error = error(type_error(heuristic, magic), _)).

test(malformed_weight_pair_is_rejected) :-
    catch(heuristics:heuristic_terms(tic_tac_toe, weighted([material]), _),
          Error, true),
    assertion(Error = error(type_error(weighted_term, material), _)).

test(non_atom_feature_is_rejected) :-
    catch(heuristics:heuristic_terms(tic_tac_toe, weighted([42-1]), _),
          Error, true),
    assertion(Error = error(type_error(atom, 42), _)).

test(non_numeric_weight_is_rejected) :-
    catch(heuristics:heuristic_terms(tic_tac_toe, weighted([material-heavy]), _),
          Error, true),
    assertion(Error = error(type_error(number, heavy), _)).

test(evaluation_validates_before_searching_features) :-
    tic_tac_toe_position(State),
    catch(heuristics:evaluate(weighted([unknown_feature-1]), tic_tac_toe,
                              State, x, _),
          Error, true),
    assertion(Error = error(_, _)).

:- end_tests(phase5_heuristic_framework).
