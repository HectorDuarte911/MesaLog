:- module(ai, [
    minimax/4,
    minimax/5,
    minimax/6,
    choose_best_move/5,
    choose_best_move/6,
    choose_best_move/7,
    alpha_beta/4,
    alpha_beta/5,
    alpha_beta/6,
    choose_best_move_alpha_beta/5,
    choose_best_move_alpha_beta/6,
    choose_best_move_alpha_beta/7,
    evaluate/4,
    evaluate/5
]).

:- use_module(game).
:- use_module(engine, []).
:- use_module(heuristics, []).
:- use_module(explanation, []).
:- use_module(library(lists)).
:- use_module(library(error)).

:- discontiguous best_alpha_beta_move/9.
:- discontiguous best_alpha_beta_move/10.

% AI search module for MesaLog (Phase 4, Subphases 1-3; Phase 5.4).
%
% This module implements plain minimax and fail-soft alpha-beta pruning over
% the generic game contract. It does not depend on any concrete game. Both
% algorithms share terminal evaluation, depth control, and move selection, so
% their results are directly comparable.
%
% Score convention:
% - +1 when Perspective wins the game.
% - -1 when the opponent of Perspective wins.
% -  0 for a draw.
%
% Scores are always relative to the fixed Perspective player, independently of
% whose turn it is. A state where Perspective is to move is maximizing; a state
% where the opponent is to move is minimizing.
%
% Search uses immutable state transitions only: every child state is produced by
% game:apply_move/4 and the original State is never modified. The contract's
% legal-move list is treated as deterministic; once/1 commits to its first answer.
%
% Depth control (Phase 4.3):
% - The atom unlimited keeps the original unbounded behavior.
% - A non-negative integer N limits search to N plies. At a non-terminal node
%   reached with depth 0, evaluate/4 provides the fallback score.
% - Terminal states are always evaluated, even when the depth is exhausted.
%
% Engine integration (Phase 4.3):
% - ai(minimax) and ai(alpha_beta) are unbounded engine controllers.
% - ai(minimax, Depth) and ai(alpha_beta, Depth) are depth-limited controllers.
% - They are installed as clauses of the multifile engine:choose_move/5 hook.
%
% Heuristic integration (Phase 5.4):
% - evaluate/4 keeps the Phase 4 cut-off behavior (evaluation_hook/4 or 0).
% - evaluate/5 adds an explicit Heuristic argument. The sentinel none selects
%   the Phase 4 behavior; any builtin/weighted/profile term is evaluated through
%   heuristics:evaluate/5.
% - minimax/6, alpha_beta/6, choose_best_move/7, and
%   choose_best_move_alpha_beta/7 thread the heuristic through the whole search,
%   so every cut-off node uses the same configuration.
% - Engine controllers accept ai(Algorithm), ai(Algorithm, Depth), and
%   ai(Algorithm, Depth, Heuristic). The three-argument form carries a heuristic
%   alongside the depth budget, using unlimited for an unbounded search. Each
%   Player-Controller pair can therefore use a different heuristic.


% Evaluation hook for non-terminal cut-off nodes. Components such as the
% heuristic system can add clauses as ai:evaluation_hook/4 in later phases.
:- multifile evaluation_hook/4.

% Engine move-source hook, extended with AI controllers.
:- multifile engine:choose_move/5.

% Explanation hooks (declared in explanation.pl) extended with AI clauses.
% AI explanations only answer contexts that explicitly ask for an AI evaluation
% or search, so they never interfere with other explanation components.
:- multifile explanation:explain_evaluation/5.
:- multifile explanation:explain_selected_move/6.

% ---------------------------------------------------------------------------
% Depth control and cut-off evaluation
% ---------------------------------------------------------------------------

% check_depth(+Depth)
% Accepts the unlimited sentinel or a non-negative integer. A bad depth is a
% caller error rather than a silent failure.
check_depth(unlimited) :-
    !.
check_depth(Depth) :-
    must_be(nonneg, Depth).

% depth_cutoff(+Depth)
% True when a non-terminal node must be evaluated by the fallback instead of
% being expanded further.
depth_cutoff(unlimited) :-
    !,
    fail.
depth_cutoff(Depth) :-
    Depth =< 0.

% next_depth(+Depth, -NextDepth)
% Unlimited stays unlimited; a numeric budget decreases by one ply.
next_depth(unlimited, unlimited) :-
    !.
next_depth(Depth, NextDepth) :-
    NextDepth is Depth - 1.

%% evaluate(+Game, +State, +Perspective, -Score)
% Fallback evaluation for a non-terminal node where search stops. A concrete
% evaluation component may supply ai:evaluation_hook/4 clauses; otherwise the
% neutral score 0 is used.
evaluate(Game, State, Perspective, Score) :-
    (   evaluation_hook(Game, State, Perspective, HookScore)
    ->  Score = HookScore
    ;   Score = 0
    ).

%% evaluate(+Game, +State, +Perspective, +Heuristic, -Score)
% Heuristic-aware fallback. The sentinel none preserves the Phase 4 behavior,
% while builtin/weighted/profile terms delegate to the heuristic framework.
% Keeping none separate means existing evaluation_hook/4 clauses stay valid.
evaluate(Game, State, Perspective, none, Score) :-
    !,
    evaluate(Game, State, Perspective, Score).
evaluate(Game, State, Perspective, Heuristic, Score) :-
    heuristics:evaluate(Heuristic, Game, State, Perspective, Score).

% check_heuristic(+Game, +Heuristic)
% Validates a heuristic configuration once, before the tree is explored. This
% turns an unknown feature/profile or an empty weight list into an immediate
% typed error instead of a failure deep inside a cut-off node.
check_heuristic(_Game, none) :-
    !.
check_heuristic(Game, Heuristic) :-
    heuristics:heuristic_terms(Game, Heuristic, _).

% ---------------------------------------------------------------------------
% Plain minimax
% ---------------------------------------------------------------------------

%% minimax(+Game, +State, +Perspective, -Score)
% Unbounded minimax value of State from Perspective's point of view.
minimax(Game, State, Perspective, Score) :-
    minimax(Game, State, Perspective, unlimited, Score),
    !.

%% minimax(+Game, +State, +Perspective, +Depth, -Score)
% Depth-limited minimax. Depth is either unlimited or a non-negative integer.
minimax(Game, State, Perspective, Depth, Score) :-
    minimax(Game, State, Perspective, Depth, none, Score),
    !.

%% minimax(+Game, +State, +Perspective, +Depth, +Heuristic, -Score)
% Depth-limited heuristic minimax. none keeps the Phase 4 fallback; any other
% term is resolved and validated once, then evaluated at every cut-off node.
minimax(Game, State, Perspective, Depth, Heuristic, Score) :-
    check_depth(Depth),
    check_heuristic(Game, Heuristic),
    minimax_search(Game, State, Perspective, Depth, Heuristic, Score),
    !.

% minimax_search(+Game, +State, +Perspective, +Depth, +Heuristic, -Score)
% Terminal states are evaluated first, then the depth budget is checked, then
% successors are explored. This order guarantees a real terminal result is never
% replaced by the heuristic fallback.
minimax_search(Game, State, Perspective, Depth, Heuristic, Score) :-
    (   game:terminal_state(Game, State, Result)
    ->  terminal_score(Result, Perspective, Score)
    ;   depth_cutoff(Depth)
    ->  evaluate(Game, State, Perspective, Heuristic, Score)
    ;   next_depth(Depth, NextDepth),
        game:current_player(Game, State, Player),
        once(game:legal_moves(Game, State, Moves)),
        child_scores(Game, State, Perspective, NextDepth, Heuristic, Moves,
                     Scores),
        (   Scores == []
        ->  Score = 0
        ;   Player == Perspective
        ->  max_list(Scores, Score)
        ;   min_list(Scores, Score)
        )
    ).

% child_scores(+Game, +State, +Perspective, +Depth, +Heuristic, +Moves,
%              -Scores)
% Collects the value of every successor at the same remaining depth.
% findall/3 performs the exploration by backtracking over Moves and applying
% each move immutably.
child_scores(Game, State, Perspective, Depth, Heuristic, Moves, Scores) :-
    findall(ChildScore,
            (   member(Move, Moves),
                game:apply_move(Game, State, Move, NextState),
                minimax_search(Game, NextState, Perspective, Depth, Heuristic,
                               ChildScore)
            ),
            Scores).

% terminal_score(+Result, +Perspective, -Score)
% Evaluates a terminal result relative to Perspective.
terminal_score(win(Perspective), Perspective, 1) :-
    !.
terminal_score(win(_Winner), _Perspective, -1) :-
    !.
terminal_score(draw, _Perspective, 0) :-
    !.
terminal_score(_Result, _Perspective, 0).

%% choose_best_move(+Game, +State, +Perspective, -Move, -Score)
% Unbounded move selection for Perspective. Ties keep the first legal move.
choose_best_move(Game, State, Perspective, Move, Score) :-
    choose_best_move(Game, State, Perspective, unlimited, Move, Score),
    !.

%% choose_best_move(+Game, +State, +Perspective, +Depth, -Move, -Score)
% Depth-limited move selection for Perspective.
choose_best_move(Game, State, Perspective, Depth, Move, Score) :-
    choose_best_move(Game, State, Perspective, Depth, none, Move, Score),
    !.

%% choose_best_move(+Game, +State, +Perspective, +Depth, +Heuristic, -Move,
%%                  -Score)
% Depth-limited heuristic move selection. The heuristic is validated once and
% then used for every cut-off node reached while scoring the root moves.
choose_best_move(Game, State, Perspective, Depth, Heuristic, Move, Score) :-
    check_depth(Depth),
    check_heuristic(Game, Heuristic),
    game:current_player(Game, State, Perspective),
    once(game:legal_moves(Game, State, Moves)),
    Moves \== [],
    next_depth(Depth, NextDepth),
    findall(ChildScore-SelectedMove,
            (   member(SelectedMove, Moves),
                game:apply_move(Game, State, SelectedMove, NextState),
                minimax_search(Game, NextState, Perspective, NextDepth,
                               Heuristic, ChildScore)
            ),
            ScoredMoves),
    ScoredMoves \== [],
    best_scored_move(ScoredMoves, Score-Move),
    !.

% best_scored_move(+ScoredMoves, -Best)
% Selects the highest score, keeping the first candidate on ties.
best_scored_move([First|Rest], Best) :-
    best_scored_move(Rest, First, Best).

best_scored_move([], Best, Best).
best_scored_move([Score-Move|Rest], CurrentScore-CurrentMove, Best) :-
    (   Score > CurrentScore
    ->  best_scored_move(Rest, Score-Move, Best)
    ;   best_scored_move(Rest, CurrentScore-CurrentMove, Best)
    ).

% ---------------------------------------------------------------------------
% Alpha-beta pruning
% ---------------------------------------------------------------------------

% Search windows are numeric because scores are numeric. The bounds only need
% to be wider than any score the game/evaluation hook can produce; terminal
% scores are -1, 0, 1, so these sentinels are far outside that range.
lower_bound(-1000000).
upper_bound(1000000).

%% alpha_beta(+Game, +State, +Perspective, -Score)
% Unbounded alpha-beta value, equivalent to minimax/4.
alpha_beta(Game, State, Perspective, Score) :-
    alpha_beta(Game, State, Perspective, unlimited, Score),
    !.

%% alpha_beta(+Game, +State, +Perspective, +Depth, -Score)
% Depth-limited alpha-beta value, equivalent to minimax/5 at the same depth.
alpha_beta(Game, State, Perspective, Depth, Score) :-
    alpha_beta(Game, State, Perspective, Depth, none, Score),
    !.

%% alpha_beta(+Game, +State, +Perspective, +Depth, +Heuristic, -Score)
% Depth-limited heuristic alpha-beta value. none keeps the Phase 4 fallback;
% any other term is resolved and validated once, then evaluated at every cut-off
% node. Pruning behavior does not depend on the heuristic.
alpha_beta(Game, State, Perspective, Depth, Heuristic, Score) :-
    check_depth(Depth),
    check_heuristic(Game, Heuristic),
    lower_bound(Lower),
    upper_bound(Upper),
    alpha_beta_search(Game, State, Perspective, Depth, Heuristic, Lower, Upper,
                      Score),
    !.

% alpha_beta_search(+Game, +State, +Perspective, +Depth, +Heuristic, +Alpha,
%                   +Beta, -Score)
% Fail-soft alpha-beta: on a cutoff the tightened bound is returned instead of
% the unconditional bound. This keeps the value as informative as possible
% without changing the decision at the root.
alpha_beta_search(Game, State, Perspective, Depth, Heuristic, Alpha, Beta,
                  Score) :-
    (   game:terminal_state(Game, State, Result)
    ->  terminal_score(Result, Perspective, Score)
    ;   depth_cutoff(Depth)
    ->  evaluate(Game, State, Perspective, Heuristic, Score)
    ;   next_depth(Depth, NextDepth),
        game:current_player(Game, State, Player),
        once(game:legal_moves(Game, State, Moves)),
        (   Moves == []
        ->  Score = 0
        ;   Player == Perspective
        ->  alpha_beta_max(Game, State, Perspective, NextDepth, Heuristic,
                           Moves, Alpha, Beta, Score)
        ;   alpha_beta_min(Game, State, Perspective, NextDepth, Heuristic,
                           Moves, Alpha, Beta, Score)
        )
    ).

% alpha_beta_max(+Game, +State, +Perspective, +Depth, +Heuristic, +Moves,
%                +Alpha, +Beta, -Score)
% Maximizing node. Alpha is the best value found so far by an ancestor; once it
% reaches Beta, the opponent can force a position no better than an already
% available alternative, so the remaining moves are skipped.
alpha_beta_max(_Game, _State, _Perspective, _Depth, _Heuristic, [], Alpha,
               _Beta, Alpha).
alpha_beta_max(Game, State, Perspective, Depth, Heuristic, [Move|Rest], Alpha,
               Beta, Score) :-
    game:apply_move(Game, State, Move, NextState),
    alpha_beta_search(Game, NextState, Perspective, Depth, Heuristic, Alpha,
                      Beta, ChildScore),
    Alpha1 is max(Alpha, ChildScore),
    (   Alpha1 >= Beta
    ->  Score = Alpha1
    ;   alpha_beta_max(Game, State, Perspective, Depth, Heuristic, Rest,
                       Alpha1, Beta, Score)
    ).

% alpha_beta_min(+Game, +State, +Perspective, +Depth, +Heuristic, +Moves,
%                +Alpha, +Beta, -Score)
% Minimizing node, symmetric to alpha_beta_max/9.
alpha_beta_min(_Game, _State, _Perspective, _Depth, _Heuristic, [], _Alpha,
               Beta, Beta).
alpha_beta_min(Game, State, Perspective, Depth, Heuristic, [Move|Rest], Alpha,
               Beta, Score) :-
    game:apply_move(Game, State, Move, NextState),
    alpha_beta_search(Game, NextState, Perspective, Depth, Heuristic, Alpha,
                      Beta, ChildScore),
    Beta1 is min(Beta, ChildScore),
    (   Beta1 =< Alpha
    ->  Score = Beta1
    ;   alpha_beta_min(Game, State, Perspective, Depth, Heuristic, Rest,
                       Alpha, Beta1, Score)
    ).

%% choose_best_move_alpha_beta(+Game, +State, +Perspective, -Move, -Score)
% Unbounded root-level move selection using alpha-beta.
choose_best_move_alpha_beta(Game, State, Perspective, Move, Score) :-
    choose_best_move_alpha_beta(Game, State, Perspective, unlimited, Move,
                                Score),
    !.

%% choose_best_move_alpha_beta(+Game, +State, +Perspective, +Depth, -Move,
%%                             -Score)
% Depth-limited root-level move selection using alpha-beta.
choose_best_move_alpha_beta(Game, State, Perspective, Depth, Move, Score) :-
    choose_best_move_alpha_beta(Game, State, Perspective, Depth, none, Move,
                                Score),
    !.

%% choose_best_move_alpha_beta(+Game, +State, +Perspective, +Depth,
%%                             +Heuristic, -Move, -Score)
% Root-level heuristic move selection using alpha-beta. The heuristic is
% validated once and then shared by every cut-off node visited under the root.
choose_best_move_alpha_beta(Game, State, Perspective, Depth, Heuristic, Move,
                            Score) :-
    check_depth(Depth),
    check_heuristic(Game, Heuristic),
    game:current_player(Game, State, Perspective),
    once(game:legal_moves(Game, State, Moves)),
    Moves \== [],
    next_depth(Depth, NextDepth),
    lower_bound(Lower),
    upper_bound(Upper),
    best_alpha_beta_move(Game, State, Perspective, NextDepth, Heuristic, Moves,
                         Lower, Upper, Score-Move),
    !.

% best_alpha_beta_move(+Game, +State, +Perspective, +Depth, +Heuristic, +Moves,
%                      +Alpha, +Beta, -Best)
% Walks the root moves, narrowing Alpha after each child search and carrying the
% best candidate found so far. A root cutoff can only happen if a score reaches
% the upper bound; in that case the current candidate is already best.
best_alpha_beta_move(Game, State, Perspective, Depth, Heuristic, [Move|Rest],
                     Alpha, Beta, Best) :-
    game:apply_move(Game, State, Move, NextState),
    alpha_beta_search(Game, NextState, Perspective, Depth, Heuristic, Alpha,
                      Beta, ChildScore),
    Alpha1 is max(Alpha, ChildScore),
    (   Alpha1 >= Beta
    ->  Best = ChildScore-Move
    ;   best_alpha_beta_move(Game, State, Perspective, Depth, Heuristic, Rest,
                             Alpha1, Beta, ChildScore-Move, Best)
    ).

best_alpha_beta_move(_Game, _State, _Perspective, _Depth, _Heuristic, [],
                     _Alpha, _Beta, Best, Best).

best_alpha_beta_move(Game, State, Perspective, Depth, Heuristic, [Move|Rest],
                     Alpha, Beta, Current, Best) :-
    game:apply_move(Game, State, Move, NextState),
    alpha_beta_search(Game, NextState, Perspective, Depth, Heuristic, Alpha,
                      Beta, ChildScore),
    Alpha1 is max(Alpha, ChildScore),
    (   Alpha1 >= Beta
    ->  Best = ChildScore-Move
    ;   better_scored_move(Current, ChildScore-Move, Next),
        best_alpha_beta_move(Game, State, Perspective, Depth, Heuristic, Rest,
                             Alpha1, Beta, Next, Best)
    ).

% better_scored_move(+Earlier, +Later, -Best)
% Keeps Earlier on ties so alpha-beta matches the minimax tie rule.
better_scored_move(Score-Move, OtherScore-OtherMove, Best) :-
    (   Score >= OtherScore
    ->  Best = Score-Move
    ;   Best = OtherScore-OtherMove
    ).

% ---------------------------------------------------------------------------
% Engine controllers
% ---------------------------------------------------------------------------

% engine:choose_move/5 is multifile, so the AI module installs its own move
% sources without making the engine depend on search internals. The engine still
% validates every selected move through arbiter:check_move/4 in step_match/3.
engine:choose_move(ai(minimax), Game, State, Player, Move) :-
    choose_best_move(Game, State, Player, Move, _).
engine:choose_move(ai(alpha_beta), Game, State, Player, Move) :-
    choose_best_move_alpha_beta(Game, State, Player, Move, _).
engine:choose_move(ai(minimax, Depth), Game, State, Player, Move) :-
    choose_best_move(Game, State, Player, Depth, Move, _).
engine:choose_move(ai(alpha_beta, Depth), Game, State, Player, Move) :-
    choose_best_move_alpha_beta(Game, State, Player, Depth, Move, _).
engine:choose_move(ai(minimax, Depth, Heuristic), Game, State, Player, Move) :-
    choose_best_move(Game, State, Player, Depth, Heuristic, Move, _).
engine:choose_move(ai(alpha_beta, Depth, Heuristic), Game, State, Player,
                   Move) :-
    choose_best_move_alpha_beta(Game, State, Player, Depth, Heuristic, Move,
                                _).

% ---------------------------------------------------------------------------
% Explanation integration (Phase 7, Subphase 1)
%
% Phase 3 declared explain_evaluation/5 and explain_selected_move/6 as
% multifile hooks but left them without AI clauses. These clauses complete the
% hook and make AI decisions traceable through the same explanation surface
% used for validation and outcomes.
%
% Public contexts:
% - ai_evaluation(Perspective, Depth, Heuristic)
%   Explains and computes a cut-off evaluation score.
% - ai_search(Algorithm, Perspective, Depth, Heuristic)
%   Explains and computes a full move-selection result.
%
% The clauses deliberately match only those context terms. A generic context
% such as context(depth(4)) still belongs to whichever component defines it,
% so other explanation extensions remain independent.
% ---------------------------------------------------------------------------

%% explanation:explain_evaluation(+Game, +State, +EvalContext, -Score,
%%                               -Explanation)
% Computes the heuristic evaluation that the search would use at a cut-off node
% and describes it. Heuristic none selects the Phase 4 fallback exactly as in
% evaluate/5.
explanation:explain_evaluation(Game, State,
        ai_evaluation(Perspective, Depth, Heuristic), Score,
        explanation{
            game: Game,
            kind: evaluation,
            perspective: Perspective,
            depth: Depth,
            heuristic: Heuristic,
            score: Score,
            reason: evaluated(Perspective, Heuristic),
            message: Message
        }) :-
    must_be(atom, Game),
    check_depth(Depth),
    check_heuristic(Game, Heuristic),
    evaluate(Game, State, Perspective, Heuristic, Score),
    heuristic_label(Heuristic, Label),
    format(atom(Message),
           'Evaluation for ~w at depth ~w with ~w is ~w.',
           [Perspective, Depth, Label, Score]).

%% explanation:explain_selected_move(+Game, +State, +SearchContext, -Move,
%%                                   -Score, -Explanation)
% Runs the requested algorithm on the position and describes the selected move
% together with the search context that produced it.
explanation:explain_selected_move(Game, State,
        ai_search(Algorithm, Perspective, Depth, Heuristic), Move, Score,
        explanation{
            game: Game,
            kind: selected_move,
            algorithm: Algorithm,
            perspective: Perspective,
            depth: Depth,
            heuristic: Heuristic,
            move: Move,
            score: Score,
            reason: selected(Algorithm, Move),
            message: Message
        }) :-
    must_be(oneof([minimax, alpha_beta]), Algorithm),
    must_be(atom, Game),
    check_depth(Depth),
    check_heuristic(Game, Heuristic),
    choose_with_algorithm(Algorithm, Game, State, Perspective, Depth,
                          Heuristic, Move, Score),
    heuristic_label(Heuristic, Label),
    format(atom(Message),
           '~w selected ~w for ~w at depth ~w with ~w (score ~w).',
           [Algorithm, Move, Perspective, Depth, Label, Score]).

% choose_with_algorithm(+Algorithm, +Game, +State, +Perspective, +Depth,
%                       +Heuristic, -Move, -Score)
% Dispatches to the same public selectors used by the engine controllers, so
% explanations cannot drift from the moves the engine would actually play.
choose_with_algorithm(minimax, Game, State, Perspective, Depth, Heuristic,
                      Move, Score) :-
    choose_best_move(Game, State, Perspective, Depth, Heuristic, Move, Score).
choose_with_algorithm(alpha_beta, Game, State, Perspective, Depth, Heuristic,
                      Move, Score) :-
    choose_best_move_alpha_beta(Game, State, Perspective, Depth, Heuristic,
                                Move, Score).

% heuristic_label(+Heuristic, -Label)
% Short human-readable name used in explanation messages.
heuristic_label(none, 'no heuristic') :-
    !.
heuristic_label(builtin(Name), Label) :-
    !,
    format(atom(Label), 'builtin(~w)', [Name]).
heuristic_label(weighted(_Weights), 'a weighted heuristic') :-
    !.
heuristic_label(profile(Name), Label) :-
    !,
    format(atom(Label), 'profile(~w)', [Name]).
heuristic_label(Other, Label) :-
    format(atom(Label), '~w', [Other]).
