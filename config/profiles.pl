:- module(mesalog_profiles, []).

:- use_module('../src/heuristics', []).

:- multifile heuristics:profile/2.

% Named heuristic profiles for MesaLog (Phase 5, Subphase 3).
%
% Profiles are reusable heuristic configurations. They are stored as clauses of
% the multifile heuristics:profile/2 hook, so the evaluator does not need any
% special case: profile(Name) is compiled by heuristics:heuristic_terms/3 into
% the same validated Feature-Weight list used by weighted(...) heuristics.
%
% Profiles that only use material, center, and mobility work with every game.
% Profiles using open_threats or pressure are intended for board games
% (Tic-Tac-Toe and Connect Four). The nim_* profiles use Nim-only features, so
% selecting them for another game raises a domain_error(feature, Feature).

% balanced(-Heuristic)
% General-purpose configuration with a slight preference for material and
% mobility over pure central control.
heuristics:profile(balanced, weighted([material-2, center-1, mobility-2])).

% solid(-Heuristic)
% Defensive configuration that prioritizes material and center control.
heuristics:profile(solid, weighted([material-3, center-2, mobility-2])).

% aggressive(-Heuristic)
% Tactical board-game configuration that strongly rewards immediate threats and
% accumulated pressure.
heuristics:profile(aggressive, weighted([open_threats-6, pressure-3, mobility-1])).

% tactical(-Heuristic)
% Milder board-game configuration balancing threats, pressure, and mobility.
heuristics:profile(tactical, weighted([open_threats-4, pressure-2, mobility-1])).

% nim_control(-Heuristic)
% Nim configuration focused on Nim-sum control and heap mobility.
heuristics:profile(nim_control, weighted([threats-3, mobility-2])).

% nim_endgame(-Heuristic)
% Nim configuration that recognizes the immediate single-heap win.
heuristics:profile(nim_endgame, weighted([endgame-5, threats-2, mobility-1])).

% default(-Heuristic)
% Alias that demonstrates profile composition and gives callers a stable name.
heuristics:profile(default, profile(balanced)).
