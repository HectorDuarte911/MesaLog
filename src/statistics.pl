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
    clear_history/0,
    clear_history/1
]).

:- use_module(engine, []).
:- use_module(game, []).

% Match history for MesaLog (Phase 6, Subphase 2).
%
% This module records match metadata, states, moves, and events in the dynamic
% database. It deliberately keeps engine/step_match/3 pure: recording is done by
% the helpers here or by the caller around each step, so history does not change
% how moves are selected or validated.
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
