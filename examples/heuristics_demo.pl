:- module(heuristics_demo, [
    demo/0,
    demo_profiles/0,
    demo_evaluation/0,
    demo_search/0,
    demo_match/0
]).

:- use_module('../src/ai',
              [choose_best_move/7,
               choose_best_move_alpha_beta/7]).
:- use_module('../src/engine').
:- use_module('../src/game').
:- use_module('../src/heuristics',
              [available_profiles/1,
               evaluate/5,
               load_profiles/0]).
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Runnable heuristic demo for MesaLog (Phase 5, Subphases 4-5).
%
% It closes the phase by exercising the full stack:
% - profile discovery from config/;
% - builtin, weighted, and profile evaluation on the same position;
% - depth-limited search where different profiles pick different moves;
% - a complete match with one heuristic per agent.
%
% Run with:
%   swipl -q -g "consult('examples/heuristics_demo.pl'), demo, halt."

demo :-
    demo_profiles,
    demo_evaluation,
    demo_search,
    demo_match.

demo_profiles :-
    format('Available heuristic profiles~n', []),
    load_profiles,
    available_profiles(Profiles),
    format('  ~w~n', [Profiles]).

demo_evaluation :-
    format('Heuristic evaluation on a Tic-Tac-Toe position~n', []),
    load_profiles,
    State = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
    Configurations = [builtin(material),
                      weighted([open_threats-4, pressure-2, mobility-1]),
                      profile(balanced),
                      profile(aggressive)],
    forall(member(Heuristic, Configurations), (
        evaluate(Heuristic, tic_tac_toe, State, x, Score),
        format('  ~w -> ~w~n', [Heuristic, Score])
    )).

demo_search :-
    format('Alpha-beta depth 2 with different profiles~n', []),
    load_profiles,
    State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
    Profiles = [profile(balanced), profile(solid),
                profile(aggressive), profile(tactical)],
    forall(member(Profile, Profiles), (
        choose_best_move_alpha_beta(tic_tac_toe, State, x, 2, Profile,
                                    Move, Score),
        format('  ~w: ~w (score ~w)~n', [Profile, Move, Score])
    )).

demo_match :-
    format('Nim match with per-agent heuristics~n', []),
    load_profiles,
    engine:init_match(nim,
                      [player1-ai(alpha_beta, 2, profile(nim_endgame)),
                       player2-ai(minimax, 2, profile(balanced))],
                      Match),
    play_match(Match, 0).

play_match(Match, Plies) :-
    (   engine:match_status(Match, finished(Result))
    ->  format('  finished after ~w plies: ~w~n', [Plies, Result])
    ;   Plies >= 12
    ->  format('  stopped after ~w plies~n', [Plies])
    ;   engine:current_player_turn(Match, Player),
        engine:step_match(Match, Move, NextMatch),
        format('  ~w plays ~w~n', [Player, Move]),
        NextPlies is Plies + 1,
        play_match(NextMatch, NextPlies)
    ).
