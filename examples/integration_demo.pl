:- module(integration_demo, [
    demo/0,
    demo_human_vs_ai/0,
    demo_ai_vs_ai/0,
    demo_heuristic_comparison/0,
    demo_display/0,
    demo_statistics/0,
    demo_clear/0
]).

:- use_module('../src/engine').
:- use_module('../src/game').
:- use_module('../src/mesalog').
:- use_module('../src/ai').
:- use_module('../src/heuristics', [load_profiles/0]).
:- use_module('../src/statistics').
:- use_module('../src/human').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Runnable integration demo for MesaLog (Phase 7, Subphases 1-2).
%
% It exercises the complete stack in representative scenarios:
% - human vs AI: a scripted human stream uses DSL text, the engine validates
%   every move through the arbiter, and the AI answers with alpha-beta;
% - AI vs AI: two agents use different heuristic profiles, and the whole match
%   is recorded in the statistics layer;
% - different heuristics: the same position is explained for several profiles,
%   showing that AI selection is configurable and traceable;
% - match display: the shared display shows the board plus turn or result;
% - history/statistics: move history, outcomes, and per-controller summaries;
% - clearing: every report resets when the history is removed.
%
% Run with:
%   swipl -q -g "consult('examples/integration_demo.pl'), demo, halt."

demo :-
    statistics:clear_history,
    load_profiles,
    demo_human_vs_ai,
    demo_ai_vs_ai,
    demo_heuristic_comparison,
    demo_display,
    demo_statistics,
    demo_clear.

demo_human_vs_ai :-
    format('Human vs AI: Tic-Tac-Toe~n', []),
    format('  The human side reads DSL text from a scripted stream.~n', []),
    Script = "place x at (2,2).\nplace x at (1,1).\nplace x at (1,3).\nplace x at (3,1).\nplace x at (3,3).\nplace x at (2,1).\nplace x at (1,2).\nplace x at (3,2).\nplace x at (2,3).\n",
    setup_call_cleanup(
        open_string(Script, Stream),
        play_human_vs_ai(Stream),
        close(Stream)).

% play_human_vs_ai(+Stream)
% The human controller parses text with the DSL and validates through mesalog.
% Illegal or occupied cells are reported and skipped, so the script acts like a
% patient human player.
play_human_vs_ai(Stream) :-
    engine:init_match(tic_tac_toe,
                      [x-human(Stream), o-ai(alpha_beta, 2)],
                      Match),
    play_loop(Match, 0).

demo_ai_vs_ai :-
    format('~nAI vs AI: Tic-Tac-Toe with per-agent heuristics~n', []),
    format('  x: alpha_beta, profile(balanced)~n', []),
    format('  o: minimax,    profile(aggressive)~n', []),
    Controllers = [x-ai(alpha_beta, 2, profile(balanced)),
                   o-ai(minimax, 2, profile(aggressive))],
    engine:init_match(tic_tac_toe, Controllers, Start),
    statistics:play_match(Start, Id, Final),
    engine:match_status(Final, Result),
    statistics:move_count(Id, Plies),
    format('  recorded match ~w finished after ~w plies: ~w~n',
           [Id, Plies, Result]).

demo_heuristic_comparison :-
    format('~nDifferent heuristics on the same position~n', []),
    State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
    forall(member(Name, [balanced, solid, aggressive, tactical]), (
        mesalog:explain_selected_move(
            tic_tac_toe, State,
            ai_search(alpha_beta, x, 2, profile(Name)),
            _Move, _Score, Explanation),
        mesalog:explanation_message(Explanation, Message),
        format('  ~w~n', [Message])
    )).

demo_display :-
    format('~nShared match display~n', []),
    format('  Ongoing Connect Four match after one move~n', []),
    engine:init_match(connect_four,
                      [red-first_legal, yellow-first_legal], Start),
    engine:step_match(Start, _Move, Next),
    engine:display_match(Next),
    format('  Finished Tic-Tac-Toe position~n', []),
    Finished = match(tic_tac_toe,
                     ttt_state([[x,x,x],[o,o,e],[e,e,e]], o), []),
    engine:display_match(Finished).

demo_statistics :-
    format('~nHistory and statistics for the recorded AI match~n', []),
    (   statistics:history_match(Id, tic_tac_toe, _Controllers, Result)
    ->  statistics:move_count(Id, Plies),
        format('  match ~w: ~w plies, result ~w~n', [Id, Plies, Result]),
        forall(statistics:move_history(Id, Moves),
               forall(member(move(Step, Player, Move), Moves),
                      format('    ~w. ~w plays ~w~n',
                             [Step, Player, Move]))),
        statistics:match_count(Matches),
        statistics:completed_match_count(Completed),
        format('  matches ~w, completed ~w~n', [Matches, Completed]),
        format('  outcomes~n', []),
        forall(statistics:outcomes_by_game(Game, Outcome, Count),
               format('    ~w: ~w -> ~w~n', [Game, Outcome, Count])),
        format('  controllers~n', []),
        forall(statistics:controller_statistics(Controller, Summary),
               format('    ~w: ~w~n', [Controller, Summary]))
    ;   format('  no recorded match~n', [])
    ).

demo_clear :-
    statistics:clear_history,
    statistics:match_count(Matches),
    format('~nHistory cleared: ~w matches remain.~n', [Matches]).

% play_loop(+Match, +Plies)
% Advances one controller-selected move at a time and prints the trace. The
% engine still validates every move; this is the same path used by the demos in
% previous phases.
play_loop(Match, Plies) :-
    (   engine:match_status(Match, finished(Result))
    ->  format('  finished after ~w plies: ~w~n', [Plies, Result])
    ;   engine:current_player_turn(Match, Player),
        engine:step_match(Match, Move, Next),
        format('  ~w plays ~w~n', [Player, Move]),
        NextPlies is Plies + 1,
        play_loop(Next, NextPlies)
    ).
