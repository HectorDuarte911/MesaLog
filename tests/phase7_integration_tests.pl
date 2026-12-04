:- module(phase7_integration_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/game').
:- use_module('../src/engine').
:- use_module('../src/mesalog').
:- use_module('../src/arbiter').
:- use_module('../src/explanation', []).
:- use_module('../src/ai').
:- use_module('../src/ai_stats').
:- use_module('../src/heuristics', []).
:- use_module('../src/dsl').
:- use_module('../src/statistics').
:- use_module('../src/human').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 7, Subphase 1: end-to-end integration.
%
% The suite checks the seams between components rather than re-testing each
% component in isolation: DSL text through engine validation into recorded
% history, AI explanations that agree with direct search/evaluation, the human
% move source, explanation/arbiter message consistency, and statistics recorded
% from matches driven by heuristic AI controllers.

% play_checking(+Game, +Match, -Moves, -FinalMatch)
% Plays a match to completion while checking that every engine-selected move was
% legal in the state where it was applied.
play_checking(Game, Match, Moves, Final) :-
    (   engine:match_status(Match, finished(_Result))
    ->  Moves = [],
        Final = Match
    ;   engine:match_state(Match, State),
        engine:step_match(Match, Move, Next),
        game:legal_moves(Game, State, LegalMoves),
        assertion(memberchk(Move, LegalMoves)),
        Moves = [Move|Rest],
        play_checking(Game, Next, Rest, Final)
    ).

:- begin_tests(phase7_integration).

test(dsl_to_engine_to_history_pipeline) :-
    statistics:clear_history,
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Start),
    statistics:record_match(Start, Id),
    engine:match_state(Start, Before),
    mesalog:explain_move(tic_tac_toe, Before, place(2, 2), Verdict,
                         MoveExplanation),
    dsl:try_text(Start, 'place x at (2,2)', Outcome),
    Outcome = ok(Next),
    statistics:record_step(Id, place(2, 2), Next),
    statistics:history_move(Id, 1, Player, Recorded),
    statistics:history_state(Id, 1, After),
    engine:match_state(Next, ExpectedAfter),
    mesalog:explanation_message(MoveExplanation, Message),
    assertion(Verdict == valid),
    assertion(Player == x),
    assertion(Recorded == place(2, 2)),
    assertion(After == ExpectedAfter),
    assertion(sub_atom(Message, _, _, _, 'legal')).

test(ai_evaluation_explanation_matches_direct_evaluation) :-
    heuristics:load_profiles,
    State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
    mesalog:explain_evaluation(
        tic_tac_toe, State,
        ai_evaluation(x, 2, profile(balanced)), Score, Explanation),
    ai:evaluate(tic_tac_toe, State, x, profile(balanced), DirectScore),
    mesalog:explanation_message(Explanation, Message),
    assertion(Score == DirectScore),
    assertion(Explanation.kind == evaluation),
    assertion(Explanation.perspective == x),
    assertion(Explanation.depth == 2),
    assertion(sub_atom(Message, _, _, _, 'profile(balanced)')).

test(ai_selected_move_explanation_matches_direct_search) :-
    heuristics:load_profiles,
    State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
    mesalog:explain_selected_move(
        tic_tac_toe, State,
        ai_search(alpha_beta, x, 2, profile(balanced)),
        Move, Score, Explanation),
    ai:choose_best_move_alpha_beta(tic_tac_toe, State, x, 2,
                                   profile(balanced), DirectMove, DirectScore),
    mesalog:explanation_message(Explanation, Message),
    assertion(Move == DirectMove),
    assertion(Score == DirectScore),
    assertion(Explanation.kind == selected_move),
    assertion(Explanation.algorithm == alpha_beta),
    assertion(sub_atom(Message, _, _, _, 'alpha_beta selected')).

test(ai_explanation_context_is_namespaced) :-
    heuristics:load_profiles,
    State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
    assertion(\+ mesalog:explain_evaluation(tic_tac_toe, State,
                                            context(depth(2)), _, _)),
    assertion(\+ mesalog:explain_selected_move(tic_tac_toe, State,
                                               context(depth(2)), _, _, _)).

test(human_controller_accepts_legal_dsl_text) :-
    setup_call_cleanup(
        open_string("place x at (1,1).\n", Stream),
        (   engine:init_match(tic_tac_toe,
                              [x-human(Stream), o-first_legal], Match),
            with_output_to(atom(_),
                           engine:step_match(Match, Move, Next)),
            engine:match_state(Next, State)
        ),
        close(Stream)),
    assertion(Move == place(1, 1)),
    assertion(State == ttt_state([[x,e,e],[e,e,e],[e,e,e]], o)).

test(human_controller_reprompts_after_illegal_move) :-
    setup_call_cleanup(
        open_string("place x at (9,9).\nplace x at (1,1).\n", Stream),
        (   engine:init_match(tic_tac_toe,
                              [x-human(Stream), o-first_legal], Match),
            with_output_to(atom(Output),
                           engine:step_match(Match, Move, _Next))
        ),
        close(Stream)),
    assertion(Move == place(1, 1)),
    assertion(sub_atom(Output, _, _, _, 'out of bounds')).

test(human_controller_rejects_wrong_mark) :-
    setup_call_cleanup(
        open_string("place o at (1,1).\nplace x at (1,1).\n", Stream),
        (   engine:init_match(tic_tac_toe,
                              [x-human(Stream), o-first_legal], Match),
            with_output_to(atom(Output),
                           engine:step_match(Match, Move, _Next))
        ),
        close(Stream)),
    assertion(Move == place(1, 1)),
    assertion(sub_atom(Output, _, _, _, 'not the mark')).

test(human_end_of_input_is_reported) :-
    setup_call_cleanup(
        open_string("", Stream),
        (   engine:init_match(tic_tac_toe,
                              [x-human(Stream), o-first_legal], Match),
            catch(with_output_to(atom(_),
                                 engine:step_match(Match, _, _)),
                  Error,
                  true)
        ),
        close(Stream)),
    assertion(Error = error(end_of_file, _)).

test(ai_vs_ai_engine_steps_are_legal) :-
    heuristics:load_profiles,
    Controllers = [x-ai(alpha_beta, 2, profile(balanced)),
                   o-ai(minimax, 2, profile(aggressive))],
    engine:init_match(tic_tac_toe, Controllers, Start),
    play_checking(tic_tac_toe, Start, Moves, Final),
    engine:match_status(Final, Status),
    length(Moves, Plies),
    assertion(Plies =< 9),
    assertion(Status == finished(draw)).

test(ai_stats_comparison_stays_equivalent) :-
    State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
    ai_stats:compare_search(
        tic_tac_toe, State, x, 2,
        comparison(report(MinimaxScore, MinimaxNodes),
                   report(AlphaBetaScore, AlphaBetaNodes),
                   SavedNodes, Equivalent)),
    assertion(MinimaxScore == AlphaBetaScore),
    assertion(Equivalent == true),
    assertion(MinimaxNodes >= 0),
    assertion(AlphaBetaNodes >= 0),
    assertion(SavedNodes =:= MinimaxNodes - AlphaBetaNodes).

test(explanation_messages_match_arbiter_reasons) :-
    State = ttt_state([[x,e,e],[e,e,e],[e,e,e]], o),
    mesalog:try_move(match(tic_tac_toe, State, []), place(1, 1), Outcome),
    Outcome = error(Reason),
    mesalog:outcome_message(Outcome, Message),
    arbiter:reason_message(Reason, ExpectedMessage),
    assertion(Reason == cell_occupied(row_col(1, 1), x)),
    assertion(Message == ExpectedMessage).

test(status_explanations_match_engine_for_all_games) :-
    forall(member(Game, [nim, tic_tac_toe, connect_four]), (
        game:initial_state(Game, State),
        engine:match_status(match(Game, State, []), Status),
        mesalog:explain_status(Game, State, ExplainedStatus, Explanation),
        mesalog:explanation_message(Explanation, Message),
        assertion(ExplainedStatus == Status),
        assertion(atom(Message))
    )).

test(recorded_ai_match_statistics_are_consistent) :-
    statistics:clear_history,
    heuristics:load_profiles,
    Controllers = [x-ai(alpha_beta, 2, profile(balanced)),
                   o-ai(minimax, 2, profile(aggressive))],
    engine:init_match(tic_tac_toe, Controllers, Start),
    statistics:play_match(Start, Id, Final),
    engine:match_status(Final, finished(Result)),
    statistics:history_match(Id, tic_tac_toe, Controllers, StoredResult),
    statistics:controller_statistics(ai(alpha_beta, 2, profile(balanced)),
                                     summary(Games1, Wins1, Losses1, Draws1)),
    statistics:controller_statistics(ai(minimax, 2, profile(aggressive)),
                                     summary(Games2, Wins2, Losses2, Draws2)),
    statistics:match_count(Matches),
    statistics:completed_match_count(Completed),
    assertion(StoredResult == Result),
    assertion(Matches == 1),
    assertion(Completed == 1),
    assertion(Games1 == 1),
    assertion(Games2 == 1),
    assertion(Wins1 + Losses1 + Draws1 =:= Games1),
    assertion(Wins2 + Losses2 + Draws2 =:= Games2),
    statistics:clear_history.

:- end_tests(phase7_integration).
