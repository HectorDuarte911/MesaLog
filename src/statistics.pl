:- module(statistics, [
    record_match/2,
    record_step/3,
    recorded_step/4,
    record_event/3,
    finish_history/2,
    play_match/3,
    history_match/4,
    history_state/3,
    history_move/4,
    history_event/4,
    match_history/5,
    move_count/2,
    completed_match/4,
    match_winner/3,
    draw_match/2,
    move_history/2,
    last_event/3,
    match_count/1,
    completed_match_count/1,
    draw_count/1,
    matches_by_game/2,
    wins_by_game/2,
    draws_by_game/2,
    move_count_by_game/2,
    outcomes_by_game/3,
    wins_by_player/2,
    wins_by_controller/2,
    player_statistics/2,
    controller_statistics/2,
    clear_history/0,
    clear_history/1
]).

:- use_module(engine, []).
:- use_module(game, []).

% Match history and statistics for MesaLog (Phase 6, Subphases 2-3).
%
% This module records match metadata, states, moves, and events in the dynamic
% database, then derives reports from those records on demand. It deliberately
% keeps engine/step_match/3 pure: recording is done by the helpers here or by the
% caller around each step, so history does not change how moves are selected or
% validated.
%
% History model, keyed by a caller-visible history identifier:
% - history_match(Id, Game, Controllers, Result)
%   Match metadata. Result starts as ongoing and becomes the terminal result.
% - history_state(Id, Step, State)
%   State snapshot. Step 0 is the initial state; Step N is the state after N
%   moves. This makes states recordable without storing redundant copies in moves.
% - history_move(Id, Step, Player, Move)
%   Move applied at Step, performed by Player.
% - history_event(Id, Sequence, Event, Detail)
%   Ordered timeline of what happened (start, moves, end, and custom events).
%
% Aggregate predicates (completed_match/4 through controller_statistics/2)
% recompute results with findall/3 and sort/2 instead of storing counters, so
% every report stays consistent with the dynamic records after clearing history.
%
% Identifiers are generated when the caller passes a variable, or accepted when
% the caller supplies an atom/integer. Explicit identifiers must be unused.

:- dynamic history_match/4.
:- dynamic history_state/3.
:- dynamic history_move/4.
:- dynamic history_event/4.
:- dynamic next_history_id/1.

%% record_match(+Match, -Id)
% Starts a history for Match and records its initial state and a start event.
% Id may be a variable (a fresh integer is generated), an atom, or an integer.
% Supplying an identifier that is already in use fails, so records are never
% silently overwritten.
record_match(match(Game, State, Controllers), Id) :-
    resolve_history_id(Id),
    assertz(history_match(Id, Game, Controllers, ongoing)),
    assertz(history_state(Id, 0, State)),
    record_event(Id, start, State).

% resolve_history_id(+Id)
% Generates a fresh numeric identifier or validates an explicit one. Validation
% happens before anything is asserted, so a bad identifier leaves no partial
% history behind.
resolve_history_id(Id) :-
    (   var(Id)
    ->  fresh_history_id(Id)
    ;   valid_history_id(Id),
        \+ history_match(Id, _, _, _)
    ).

valid_history_id(Id) :-
    (   atom(Id)
    ;   integer(Id)
    ),
    !.
valid_history_id(Id) :-
    type_error(history_id, Id).

% fresh_history_id(-Id)
% Uses a persistent counter so identifiers stay unique even after clearing
% history records. The counter is intentionally not reset by clear_history/0.
fresh_history_id(Id) :-
    (   retract(next_history_id(Current))
    ->  true
    ;   Current = 1
    ),
    Id = Current,
    Next is Current + 1,
    assertz(next_history_id(Next)).

%% record_step(+Id, +Move, +NextMatch)
% Records one applied transition. The player is read from the state before the
% move, NextMatch supplies the resulting state, and both the move and the new
% state are stored. The move is also added to the event timeline.
record_step(Id, Move, NextMatch) :-
    history_match(Id, Game, _Controllers, _Result),
    current_history_state(Id, Step, StateBefore),
    engine:match_game(NextMatch, Game),
    engine:match_state(NextMatch, StateAfter),
    (   game:current_player(Game, StateBefore, Player)
    ->  true
    ;   Player = none
    ),
    NextStep is Step + 1,
    assertz(history_move(Id, NextStep, Player, Move)),
    assertz(history_state(Id, NextStep, StateAfter)),
    record_event(Id, move(NextStep, Player, Move), StateAfter).

%% recorded_step(+Id, +Match, -Move, -NextMatch)
% Convenience wrapper: advances Match through the engine and records the
% resulting transition in one call. Validation and move selection stay inside
% engine:step_match/3.
recorded_step(Id, Match, Move, NextMatch) :-
    engine:step_match(Match, Move, NextMatch),
    record_step(Id, Move, NextMatch).

% current_history_state(+Id, -Step, -State)
% Returns the latest recorded state. Step 0 always exists for a recorded match.
current_history_state(Id, Step, State) :-
    history_state(Id, Step, State),
    \+ ( history_state(Id, LaterStep, _),
         LaterStep > Step
       ).

%% record_event(+Id, +Event, +Detail)
% Adds a custom or bookkeeping event to the history timeline. Sequence numbers
% are assigned automatically in recording order.
record_event(Id, Event, Detail) :-
    history_match(Id, _Game, _Controllers, _Result),
    next_event_sequence(Id, Sequence),
    assertz(history_event(Id, Sequence, Event, Detail)).

% next_event_sequence(+Id, -Sequence)
% The next free position in the event timeline.
next_event_sequence(Id, Sequence) :-
    findall(Existing,
            history_event(Id, Existing, _Event, _Detail),
            ExistingSequences),
    length(ExistingSequences, Count),
    Sequence is Count + 1.

%% finish_history(+Id, +Result)
% Stores the terminal result and appends an end event. A history can be finished
% once it has been recorded; unknown identifiers simply fail.
finish_history(Id, Result) :-
    history_match(Id, Game, Controllers, _),
    retract(history_match(Id, Game, Controllers, _)),
    assertz(history_match(Id, Game, Controllers, Result)),
    record_event(Id, end(Result), Result).

%% play_match(+Match, -Id, -FinalMatch)
% Records and plays a match to completion. Each engine step is stored through
% record_step/3, and the terminal result is recorded with finish_history/2.
% The result is the same final match the engine would produce without recording.
play_match(Match, Id, FinalMatch) :-
    record_match(Match, Id),
    play_recorded(Match, Id, FinalMatch).

play_recorded(Match, Id, FinalMatch) :-
    (   engine:match_status(Match, finished(Result))
    ->  finish_history(Id, Result),
        FinalMatch = Match
    ;   recorded_step(Id, Match, _Move, NextMatch),
        play_recorded(NextMatch, Id, FinalMatch)
    ).

%% match_history(+Id, -Game, -Controllers, -InitialState, -Result)
% Joins match metadata with the initial state snapshot. This is the main entry
% point for later statistics queries that need the full match context.
match_history(Id, Game, Controllers, InitialState, Result) :-
    history_match(Id, Game, Controllers, Result),
    history_state(Id, 0, InitialState).

%% move_count(+Id, -Count)
% Number of moves recorded for a match.
move_count(Id, Count) :-
    history_match(Id, _Game, _Controllers, _Result),
    findall(Step,
            history_move(Id, Step, _Player, _Move),
            Steps),
    length(Steps, Count).

% ---------------------------------------------------------------------------
% Aggregate queries (Phase 6, Subphase 3)
%
% These predicates derive statistics from the history records instead of
% storing duplicated counters. Every aggregate is recomputed with findall/3,
% sort/2, and length/2, so results always match the dynamic database and
% clearing a history immediately updates every report.
%
% Query predicates accept bound or free arguments: with a free argument they
% enumerate the recorded values, and with a bound argument they report the
% matching counts (zero included where the entity exists in the history).
% ---------------------------------------------------------------------------

%% completed_match(?Id, ?Game, ?Controllers, ?Result)
% Enumerates recorded matches that reached a terminal result. Ongoing matches
% are excluded so result-based statistics never count an unfinished game.
completed_match(Id, Game, Controllers, Result) :-
    history_match(Id, Game, Controllers, Result),
    Result \== ongoing.

%% match_winner(?Id, ?Game, ?Winner)
% Enumerates completed matches won by Winner.
match_winner(Id, Game, Winner) :-
    completed_match(Id, Game, _, win(Winner)).

%% draw_match(?Id, ?Game)
% Enumerates completed matches that ended in a draw.
draw_match(Id, Game) :-
    completed_match(Id, Game, _, draw).

%% move_history(+Id, -Moves)
% Chronological list of move(Step, Player, Move) terms for one match. Steps are
% contiguous and asserted in play order, so findall/3 preserves the sequence.
move_history(Id, Moves) :-
    history_match(Id, _Game, _Controllers, _Result),
    findall(move(Step, Player, Move),
            history_move(Id, Step, Player, Move),
            Moves).

%% last_event(+Id, -Event, -Detail)
% Most recent event in the timeline, selected by highest sequence number.
last_event(Id, Event, Detail) :-
    history_match(Id, _Game, _Controllers, _Result),
    history_event(Id, Sequence, Event, Detail),
    \+ ( history_event(Id, Later, _LaterEvent, _LaterDetail),
         Later > Sequence
       ).

%% match_count(-Count)
% Number of recorded matches, including ongoing ones.
match_count(Count) :-
    count_where(history_match(_, _, _, _), Count).

%% completed_match_count(-Count)
% Number of recorded matches that already have a terminal result.
completed_match_count(Count) :-
    count_where(completed_match(_, _, _, _), Count).

%% draw_count(-Count)
% Number of completed matches that ended in a draw.
draw_count(Count) :-
    count_where(draw_match(_, _), Count).

%% matches_by_game(?Game, -Count)
% Number of recorded matches per game (ongoing included). With Game free, it
% enumerates every game that has at least one history.
matches_by_game(Game, Count) :-
    distinct_game(Game),
    count_where(history_match(_, Game, _, _), Count).

%% wins_by_game(?Game, -Wins)
% Number of decided (non-draw) matches per game.
wins_by_game(Game, Wins) :-
    distinct_game(Game),
    count_where(( history_match(_, Game, _, Result),
                  Result = win(_)
                ),
                Wins).

%% draws_by_game(?Game, -Draws)
% Number of drawn matches per game.
draws_by_game(Game, Draws) :-
    distinct_game(Game),
    count_where(( history_match(_, Game, _, Result),
                  Result == draw
                ),
                Draws).

%% move_count_by_game(?Game, -Total)
% Total moves recorded across every match of Game.
move_count_by_game(Game, Total) :-
    distinct_game(Game),
    count_where(( history_match(Id, Game, _, _),
                  history_move(Id, _, _, _)
                ),
                Total).

%% outcomes_by_game(?Game, ?Outcome, -Count)
% Distribution of terminal results per game. Outcome is win(Player) or draw.
% With Outcome free it enumerates the outcomes that actually occurred.
outcomes_by_game(Game, Outcome, Count) :-
    distinct_game(Game),
    findall(O, ( history_match(_, Game, _, O),
                 O \== ongoing
               ),
            Outcomes),
    sort(Outcomes, DistinctOutcomes),
    (   nonvar(Outcome)
    ->  memberchk(Outcome, DistinctOutcomes)
    ;   member(Outcome, DistinctOutcomes)
    ),
    count_where(history_match(_, Game, _, Outcome), Count).

%% wins_by_player(?Player, -Wins)
% Wins per participant across all games. With Player free, it enumerates every
% recorded participant, including those with zero wins.
wins_by_player(Player, Wins) :-
    distinct_player(Player),
    count_where(history_match(_, _, _, win(Player)), Wins).

%% wins_by_controller(?Controller, -Wins)
% Wins attributed to a controller configuration (for example a heuristic
% profile). A controller wins when its player owns the recorded result.
wins_by_controller(Controller, Wins) :-
    distinct_controller(Controller),
    count_where(( history_match(_, _, Controllers, win(Winner)),
                  member(Winner-Controller, Controllers)
                ),
                Wins).

%% player_statistics(?Player, -Summary)
% Per-player record over completed matches: summary(Games, Wins, Losses, Draws).
% Games counts completed matches in which the player appears in Controllers, so
% Wins + Losses + Draws = Games for the standard win/draw result vocabulary.
player_statistics(Player, summary(Games, Wins, Losses, Draws)) :-
    distinct_player(Player),
    findall(Result,
            ( completed_match(_, _, Controllers, Result),
              member(Player-_, Controllers)
            ),
            Results),
    length(Results, Games),
    count_in_list(win(Player), Results, Wins),
    count_where(( member(win(Winner), Results),
                  Winner \== Player
                ),
                Losses),
    count_in_list(draw, Results, Draws).

%% controller_statistics(?Controller, -Summary)
% Per-controller record over completed matches: summary(Games, Wins, Losses,
% Draws). Outcomes are relative to the player using the controller, which makes
% the summary suitable for comparing heuristic configurations.
controller_statistics(Controller, summary(Games, Wins, Losses, Draws)) :-
    distinct_controller(Controller),
    findall(Player-Result,
            ( completed_match(_, _, Controllers, Result),
              member(Player-Controller, Controllers)
            ),
            Pairs),
    length(Pairs, Games),
    count_where(( member(Player-Result, Pairs),
                  Result == win(Player)
                ),
                Wins),
    count_where(( member(Player-Result, Pairs),
                  Result = win(Winner),
                  Winner \== Player
                ),
                Losses),
    count_where(( member(_-Result, Pairs),
                  Result == draw
                ),
                Draws).

% distinct_game(-Game)
% Every game identifier present in the history, sorted and deduplicated. A
% ground argument is matched deterministically; a free argument enumerates.
distinct_game(Game) :-
    findall(G, history_match(_, G, _, _), Games),
    sort(Games, DistinctGames),
    (   nonvar(Game)
    ->  memberchk(Game, DistinctGames)
    ;   member(Game, DistinctGames)
    ).

% distinct_player(-Player)
% Every participant present in a recorded controller list. A ground argument is
% matched deterministically; a free argument enumerates.
distinct_player(Player) :-
    findall(P, ( history_match(_, _, Controllers, _),
                 member(P-_, Controllers)
               ),
            Players),
    sort(Players, DistinctPlayers),
    (   nonvar(Player)
    ->  memberchk(Player, DistinctPlayers)
    ;   member(Player, DistinctPlayers)
    ).

% distinct_controller(-Controller)
% Every controller configuration present in a recorded controller list. A ground
% argument is matched deterministically; a free argument enumerates.
distinct_controller(Controller) :-
    findall(C, ( history_match(_, _, Controllers, _),
                 member(_-C, Controllers)
               ),
            Controllers),
    sort(Controllers, DistinctControllers),
    (   nonvar(Controller)
    ->  memberchk(Controller, DistinctControllers)
    ;   member(Controller, DistinctControllers)
    ).

% count_where(+Goal, -Count)
% Counts the solutions of Goal without retaining them.
count_where(Goal, Count) :-
    findall(x, Goal, Solutions),
    length(Solutions, Count).

% count_in_list(+Element, +List, -Count)
% Counts how many times Element occurs in List.
count_in_list(Element, List, Count) :-
    findall(x, member(Element, List), Occurrences),
    length(Occurrences, Count).

%% clear_history/0
% Removes every history record. The identifier counter is preserved so new
% histories cannot collide with identifiers used before the clear.
clear_history :-
    retractall(history_match(_, _, _, _)),
    retractall(history_state(_, _, _)),
    retractall(history_move(_, _, _, _)),
    retractall(history_event(_, _, _, _)).

%% clear_history(+Id)
% Removes the records belonging to one history identifier.
clear_history(Id) :-
    must_be(ground, Id),
    retractall(history_match(Id, _, _, _)),
    retractall(history_state(Id, _, _)),
    retractall(history_move(Id, _, _, _)),
    retractall(history_event(Id, _, _, _)).
