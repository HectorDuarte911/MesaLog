:- module(statistics_demo, [
    demo/0,
    demo_matches/0,
    demo_history/0,
    demo_aggregates/0,
    demo_clear/0
]).

:- use_module('../src/engine').
:- use_module('../src/game').
:- use_module('../src/statistics').
:- use_module('../src/ai').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Runnable statistics demo for MesaLog (Phase 6, Subphases 3-4).
%
% It closes the phase by exercising the history and statistics stack:
% - three complete engine matches (Nim, Tic-Tac-Toe, Connect Four);
% - one scripted Tic-Tac-Toe draw recorded move by move;
% - move/event inspection for a recorded match;
% - per-game, per-player, and per-controller aggregate reports;
% - history clearing and the resulting empty reports.
%
% Run with:
%   swipl -q -g "consult('examples/statistics_demo.pl'), demo, halt."

:- multifile engine:choose_move/5.

% Demo-only controller: takes the last legal move. It is a distinct term from
% first_legal, so the controller statistics can compare two deterministic
% configurations without depending on search cost.
engine:choose_move(last_legal, Game, State, _Player, Move) :-
    game:legal_moves(Game, State, Moves),
    last(Moves, Move).

demo :-
    statistics:clear_history,
    demo_matches,
    demo_history,
    demo_aggregates,
    demo_clear.

demo_matches :-
    format('Recorded matches~n', []),
    play_recorded_match(nim,
                        [player1-first_legal, player2-ai(alpha_beta, 2)]),
    play_recorded_match(tic_tac_toe,
                        [x-first_legal, o-first_legal]),
    play_recorded_match(connect_four,
                        [red-last_legal, yellow-first_legal]),
    record_scripted_draw.

% play_recorded_match(+Game, +Controllers)
% Plays and records a complete match, then prints its generated identifier and
% terminal result. play_match/3 keeps engine:step_match/3 pure by recording
% around each step.
play_recorded_match(Game, Controllers) :-
    engine:init_match(Game, Controllers, Match),
    statistics:play_match(Match, Id, Final),
    engine:match_status(Final, Result),
    format('  ~w (~w): ~w~n', [Game, Id, Result]).

% record_scripted_draw/0
% Records a deterministic Tic-Tac-Toe draw by driving the engine with a
% fixed(Move) controller for each scripted move. The engine still validates
% every move through the arbiter, and the history keeps the original
% controllers as match metadata.
record_scripted_draw :-
    Game = tic_tac_toe,
    Controllers = [x-first_legal, o-first_legal],
    Moves = [place(1,1), place(2,2), place(3,3),
             place(1,3), place(3,1), place(2,1),
             place(1,2), place(3,2), place(2,3)],
    game:initial_state(Game, InitialState),
    statistics:record_match(match(Game, InitialState, Controllers), Id),
    play_scripted(Game, InitialState, Moves, Controllers, Id, FinalState),
    game:terminal_state(Game, FinalState, Result),
    statistics:finish_history(Id, Result),
    format('  scripted ~w draw (~w): ~w~n', [Game, Id, Result]).

% play_scripted(+Game, +State, +Moves, +Controllers, +Id, -FinalState)
play_scripted(_Game, State, [], _Controllers, _Id, State).
play_scripted(Game, State, [Move|Rest], Controllers, Id, FinalState) :-
    game:current_player(Game, State, Player),
    engine:step_match(match(Game, State, [Player-fixed(Move)|Controllers]),
                      Move, StepMatch),
    engine:match_state(StepMatch, NextState),
    statistics:record_step(Id, Move, match(Game, NextState, Controllers)),
    play_scripted(Game, NextState, Rest, Controllers, Id, FinalState).

demo_history :-
    format('Move history for the Nim match~n', []),
    (   statistics:history_match(Id, nim, _, _)
    ->  statistics:move_count(Id, Count),
        format('  ~w plies~n', [Count]),
        forall(statistics:move_history(Id, Moves),
               forall(member(move(Step, Player, Move), Moves),
                      format('    ~w. ~w plays ~w~n', [Step, Player, Move]))),
        statistics:last_event(Id, Event, _Detail),
        format('  last event: ~w~n', [Event])
    ;   format('  no Nim history~n', [])
    ).

demo_aggregates :-
    format('Aggregate statistics~n', []),
    statistics:match_count(Matches),
    statistics:completed_match_count(Completed),
    statistics:draw_count(Draws),
    format('  matches: ~w, completed: ~w, draws: ~w~n',
           [Matches, Completed, Draws]),
    format('  per game (matches, wins, draws, moves)~n', []),
    forall(statistics:matches_by_game(Game, Count), (
        statistics:wins_by_game(Game, Wins),
        statistics:draws_by_game(Game, GameDraws),
        statistics:move_count_by_game(Game, Moves),
        format('    ~w: ~w, ~w, ~w, ~w~n',
               [Game, Count, Wins, GameDraws, Moves])
    )),
    format('  outcomes~n', []),
    forall(statistics:outcomes_by_game(Game, Outcome, Count),
           format('    ~w: ~w -> ~w~n', [Game, Outcome, Count])),
    format('  players~n', []),
    forall(statistics:player_statistics(Player, Summary),
           format('    ~w: ~w~n', [Player, Summary])),
    format('  controllers~n', []),
    forall(statistics:controller_statistics(Controller, Summary),
           format('    ~w: ~w~n', [Controller, Summary])).

demo_clear :-
    statistics:match_count(Before),
    statistics:clear_history,
    statistics:match_count(After),
    format('Cleared history: ~w -> ~w matches~n', [Before, After]).
