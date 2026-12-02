:- module(heuristics, [
    evaluate/5,
    heuristic_terms/3,
    available_features/2,
    builtin_heuristic/2,
    feature_value/5,
    perspective_sign/3
]).

:- use_module(game).
:- use_module(library(lists)).
:- use_module(library(error)).

% Heuristic framework for MesaLog (Phase 5, Subphases 1-2).
%
% This module decouples evaluation strategy from search. A heuristic is either
% a named built-in or a weighted combination of game features. Game modules
% contribute features as clauses of the multifile hooks known_feature/2 and
% feature_value/5, so this core stays independent of any concrete game.
%
% Score convention: every feature value and every final score is a number in
% [-1, 1] relative to the fixed Perspective player. Positive values favor that
% player, negative values favor the opponent, and 0 is neutral. This matches
% the terminal score convention used by ai.pl.
%
% A feature value of +1 or -1 is clamped if weights push the result outside the
% interval. Weights may be negative; normalization uses the sum of absolute
% weights so the output remains bounded.

:- multifile
    known_feature/2,
    feature_value/5.

% ---------------------------------------------------------------------------
% Built-in catalog
% ---------------------------------------------------------------------------

% builtin_heuristic(+Name, -Heuristic)
% Named heuristics are compiled into weighted feature lists, so built-ins and
% user-defined configurations share exactly the same evaluation path.
builtin_heuristic(material, weighted([material-1])).
builtin_heuristic(positional, weighted([center-1])).
builtin_heuristic(mobility, weighted([mobility-1])).

% ---------------------------------------------------------------------------
% Compilation and validation
% ---------------------------------------------------------------------------

%% heuristic_terms(+Game, +Heuristic, -Terms)
% Compiles Heuristic into a validated list of Feature-Weight pairs. Validation
% is game-aware: a feature unknown to Game is rejected here instead of silently
% contributing nothing during evaluation.
heuristic_terms(Game, builtin(Name), Terms) :-
    !,
    must_be(atom, Name),
    (   builtin_heuristic(Name, Heuristic)
    ->  true
    ;   domain_error(builtin_heuristic, Name)
    ),
    heuristic_terms(Game, Heuristic, Terms).
heuristic_terms(Game, weighted(Pairs), Terms) :-
    !,
    must_be(list, Pairs),
    (   Pairs == []
    ->  domain_error(non_empty_weights, Pairs)
    ;   true
    ),
    maplist(validated_term(Game), Pairs, Terms).
heuristic_terms(_Game, Heuristic, _Terms) :-
    type_error(heuristic, Heuristic).

% validated_term(+Game, +Raw, -Term)
% Accepts both Feature-Weight and (Feature, Weight) notation. The latter is the
% readable form used in the design plan for custom heuristics.
validated_term(Game, Raw, Feature-Weight) :-
    (   raw_pair(Raw, Feature0, Weight0)
    ->  true
    ;   type_error(weighted_term, Raw)
    ),
    must_be(atom, Feature0),
    must_be(number, Weight0),
    (   known_feature(Game, Feature0)
    ->  true
    ;   domain_error(feature, Feature0)
    ),
    Feature = Feature0,
    Weight = Weight0.

raw_pair(Feature-Weight, Feature, Weight).
raw_pair((Feature, Weight), Feature, Weight).

%% available_features(+Game, -Features)
% Lists the feature names contributed by Game, sorted and without duplicates.
available_features(Game, Features) :-
    findall(Feature, known_feature(Game, Feature), Found),
    sort(Found, Features).

% ---------------------------------------------------------------------------
% Evaluation
% ---------------------------------------------------------------------------

%% evaluate(+Heuristic, +Game, +State, +Perspective, -Score)
% Computes the normalized weighted score of State from Perspective's point of
% view. once/1 keeps each feature deterministic even if a game contributes more
% than one clause for it.
evaluate(Heuristic, Game, State, Perspective, Score) :-
    heuristic_terms(Game, Heuristic, Terms),
    findall(Weight*Value,
            (   member(Feature-Weight, Terms),
                once(feature_value(Game, State, Perspective, Feature, Value))
            ),
            Contributions),
    sum_list(Contributions, RawScore),
    weight_total(Terms, Total),
    (   Total =:= 0
    ->  Score = 0
    ;   Scaled is RawScore / Total,
        clamp(Scaled, Score)
    ),
    !.

weight_total(Terms, Total) :-
    findall(Magnitude,
            ( member(_-Weight, Terms),
              Magnitude is abs(Weight)
            ),
            Magnitudes),
    sum_list(Magnitudes, Total).

clamp(Value, Clamped) :-
    Clamped is max(-1, min(1, Value)).

% ---------------------------------------------------------------------------
% Shared helpers for game feature evaluators
% ---------------------------------------------------------------------------

%% perspective_sign(+Player, +Perspective, -Sign)
% Returns 1 when Player is the perspective player and -1 otherwise. Game
% modules use it to turn state-relative counts into perspective-relative values.
perspective_sign(Player, Perspective, 1) :-
    Player == Perspective,
    !.
perspective_sign(_Player, _Perspective, -1).
