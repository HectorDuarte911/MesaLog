:- module(phase5_ai_integration_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/game').
:- use_module('../src/ai').
:- use_module('../src/engine').
:- use_module('../src/heuristics', []).
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 5, Subphase 4: AI integration.
%
% Heuristics are threaded through minimax and alpha-beta, validated before the
% tree is explored, and installed per player through the engine controller
% hook. A tiny two-move game makes the effect of a heuristic observable at a
% depth cutoff without relying on a real game's position.

:- multifile
    game:initial_state/2,
    game:current_player/3,
    game:legal_moves/3,
    game:valid_move/3,
    game:apply_move/4,
    game:terminal_state/3,
    heuristics:known_feature/2,
    heuristics:feature_value/5.

% The choice game has one root and two non-terminal children. Searching it at
% depth 1 evaluates the children with the heuristic, so the selected move
% depends only on the configured feature weights.
game:initial_state(choice_game, hstate(root, p1)).

game:current_player(choice_game, hstate(_Node, Player), Player).

game:legal_moves(choice_game, hstate(root, _Player), [to_good, to_bad]) :-
    !.
game:legal_moves(choice_game, hstate(_Node, _Player), []).

game:valid_move(choice_game, State, Move) :-
    game:legal_moves(choice_game, State, Moves),
    memberchk(Move, Moves).

game:apply_move(choice_game, hstate(root, _Player), to_good,
                hstate(good, p2)) :-
    !.
game:apply_move(choice_game, hstate(root, _Player), to_bad,
                hstate(bad, p2)).

heuristics:known_feature(choice_game, quality).

heuristics:feature_value(choice_game, hstate(root, _Player), _Perspective,
                         quality, 0).
heuristics:feature_value(choice_game, hstate(good, _Player), _Perspective,
                         quality, 1).
heuristics:feature_value(choice_game, hstate(bad, _Player), _Perspective,
                         quality, -1).

positive_quality(weighted([quality-1])).
negative_quality(weighted([quality- -1])).

% Real-game positions used to compare the heuristic score seen by search with
% the score returned by the heuristic framework itself.
heuristic_position(nim, nim_state([1,2], player1), player1,
                   weighted([threats-3, mobility-1])).
heuristic_position(tic_tac_toe,
                   ttt_state([[x,x,e],[o,o,x],[o,e,o]], x), x,
                   profile(balanced)).
heuristic_position(connect_four,
                   c4_state([[e,e,e,e,e,e,e],
                             [e,e,e,e,e,e,e],
                             [e,e,e,e,e,e,e],
                             [e,e,e,e,e,e,e],
                             [e,e,e,e,e,e,e],
                             [e,e,red,yellow,e,e,e]], red), red,
                   weighted([open_threats-2, pressure-1])).

search_case(nim, nim_state([1,2], player1), player1, 2, profile(nim_control)).
search_case(tic_tac_toe,
            ttt_state([[x,e,o],[e,x,e],[e,e,o]], x), x, 2,
            profile(balanced)).
search_case(connect_four,
            c4_state([[e,e,e,e,e,e,e],
                      [e,e,e,e,e,e,e],
                      [e,e,e,e,e,e,e],
                      [e,e,e,e,e,e,e],
                      [e,e,e,e,e,e,e],
                      [e,e,red,yellow,e,e,e]], red), red, 2,
            weighted([open_threats-3, pressure-1])).

:- begin_tests(phase5_ai_integration).

test(minimax_cutoff_uses_the_heuristic) :-
    positive_quality(Heuristic),
    ai:minimax(choice_game, hstate(root, p1), p1, 1, Heuristic, Score),
    assertion(Score == 1).

test(alpha_beta_cutoff_uses_the_heuristic) :-
    negative_quality(Heuristic),
    ai:alpha_beta(choice_game, hstate(root, p1), p1, 1, Heuristic, Score),
    assertion(Score == 1).

test(heuristic_changes_the_selected_move) :-
    positive_quality(Positive),
    negative_quality(Negative),
    ai:choose_best_move(choice_game, hstate(root, p1), p1, 1, Positive,
                        PositiveMove, PositiveScore),
    ai:choose_best_move_alpha_beta(choice_game, hstate(root, p1), p1, 1,
                                   Positive, PositiveAlphaMove, PositiveScore),
    ai:choose_best_move(choice_game, hstate(root, p1), p1, 1, Negative,
                        NegativeMove, _),
    ai:choose_best_move_alpha_beta(choice_game, hstate(root, p1), p1, 1,
                                   Negative, NegativeAlphaMove, _),
    assertion(PositiveMove == to_good),
    assertion(PositiveAlphaMove == to_good),
    assertion(NegativeMove == to_bad),
    assertion(NegativeAlphaMove == to_bad).

test(none_preserves_the_phase4_fallback) :-
    ai:minimax(choice_game, hstate(root, p1), p1, 1, none, MinimaxScore),
    ai:alpha_beta(choice_game, hstate(root, p1), p1, 1, none, AlphaBetaScore),
    ai:evaluate(choice_game, hstate(good, p2), p1, none, EvaluateScore),
    assertion(MinimaxScore == 0),
    assertion(AlphaBetaScore == 0),
    assertion(EvaluateScore == 0).

test(ai_evaluate_matches_the_heuristic_framework) :-
    heuristics:load_profiles,
    forall(heuristic_position(Game, State, Perspective, Heuristic), (
        ai:evaluate(Game, State, Perspective, Heuristic, AIScore),
        heuristics:evaluate(Heuristic, Game, State, Perspective, FrameworkScore),
        assertion(AIScore == FrameworkScore)
    )).

test(heuristic_minimax_and_alpha_beta_agree) :-
    heuristics:load_profiles,
    forall(search_case(Game, State, Perspective, Depth, Heuristic), (
        ai:minimax(Game, State, Perspective, Depth, Heuristic, MinimaxScore),
        ai:alpha_beta(Game, State, Perspective, Depth, Heuristic,
                      AlphaBetaScore),
        assertion(AlphaBetaScore == MinimaxScore)
    )).

test(heuristic_move_selection_agrees_between_algorithms) :-
    heuristics:load_profiles,
    forall(search_case(Game, State, Perspective, Depth, Heuristic), (
        ai:choose_best_move(Game, State, Perspective, Depth, Heuristic,
                            MinimaxMove, MinimaxScore),
        ai:choose_best_move_alpha_beta(Game, State, Perspective, Depth,
                                       Heuristic, AlphaBetaMove, AlphaBetaScore),
        assertion(AlphaBetaMove == MinimaxMove),
        assertion(AlphaBetaScore == MinimaxScore)
    )).

test(unknown_feature_fails_before_search_starts) :-
    catch(ai:minimax(nim, nim_state([1,2], player1), player1, 1,
                     weighted([unknown_feature-1]), _),
          error(domain_error(feature, unknown_feature), _),
          true).

test(unknown_profile_fails_before_search_starts) :-
    catch(ai:alpha_beta(tic_tac_toe,
                        ttt_state([[x,e,o],[e,x,e],[e,e,o]], x), x, 1,
                        profile(no_such_profile), _),
          error(domain_error(heuristic_profile, no_such_profile), _),
          true).

test(empty_weights_fail_before_search_starts) :-
    catch(ai:choose_best_move(nim, nim_state([1,2], player1), player1, 1,
                              weighted([]), _, _),
          error(domain_error(non_empty_weights, []), _),
          true).

test(engine_controller_applies_a_heuristic) :-
    positive_quality(Positive),
    engine:init_match(choice_game,
                      [p1-ai(minimax, 1, Positive), p2-first_legal], Match),
    engine:step_match(Match, Move, _NextMatch),
    assertion(Move == to_good).

test(engine_controller_applies_a_heuristic_with_alpha_beta) :-
    negative_quality(Negative),
    engine:init_match(choice_game,
                      [p1-ai(alpha_beta, 1, Negative), p2-first_legal], Match),
    engine:step_match(Match, Move, _NextMatch),
    assertion(Move == to_bad).

test(engine_match_supports_per_agent_heuristics) :-
    heuristics:load_profiles,
    Controllers = [player1-ai(alpha_beta, 2, profile(nim_endgame)),
                   player2-ai(minimax, 2, profile(balanced))],
    engine:init_match(nim, Controllers, Match0),
    engine:match_state(Match0, State0),
    engine:step_match(Match0, Move1, Match1),
    engine:match_state(Match1, State1),
    engine:step_match(Match1, Move2, Match2),
    engine:match_state(Match2, State2),
    ai:choose_best_move_alpha_beta(nim, State0, player1, 2,
                                   profile(nim_endgame), ExpectedMove1, _),
    ai:choose_best_move(nim, State1, player2, 2, profile(balanced),
                        ExpectedMove2, _),
    assertion(Move1 == ExpectedMove1),
    assertion(Move2 == ExpectedMove2),
    assertion(game:valid_move(nim, State0, Move1)),
    assertion(game:valid_move(nim, State1, Move2)),
    game:apply_move(nim, State1, Move2, ExpectedState2),
    assertion(State2 == ExpectedState2),
    assertion(Match2 = match(nim, _, _)).

test(heuristic_search_does_not_mutate_the_input_state) :-
    State = hstate(root, p1),
    positive_quality(Heuristic),
    ai:choose_best_move(choice_game, State, p1, 1, Heuristic, _Move, _Score),
    assertion(State == hstate(root, p1)).

:- end_tests(phase5_ai_integration).
