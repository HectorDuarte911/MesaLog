:- module(phase6_statistics_query_tests, []).

:- use_module(library(plunit)).
:- use_module('../src/engine').
:- use_module('../src/statistics').
:- use_module('../src/games/nim').
:- use_module('../src/games/tic_tac_toe').
:- use_module('../src/games/connect_four').

% Phase 6, Subphase 3: aggregate statistics queries.
%
% The suite checks the derived reports on top of the history records: result
% filtering, move timelines, per-game distributions, per-player and
% per-controller summaries, and how clearing a history updates every report.
% Each test starts from an empty history so the expected counts are explicit.

nim_match(Match) :-
    engine:init_match(nim, [player1-first_legal, player2-first_legal], Match).

ttt_match(Match) :-
    engine:init_match(tic_tac_toe, [x-first_legal, o-first_legal], Match).

% record_finished(+Id, +Game, +Controllers, +Result)
% Records a match with metadata and a terminal result but no moves. This keeps
% result-based tests independent from move selection and game length.
record_finished(Id, Game, Controllers, Result) :-
    engine:init_match(Game, Controllers, Match),
    statistics:record_match(Match, Id),
    statistics:finish_history(Id, Result).

:- begin_tests(phase6_statistics_query).

test(completed_matches_exclude_ongoing) :-
    statistics:clear_history,
    nim_match(Ongoing),
    statistics:record_match(Ongoing, ongoing_nim),
    record_finished(finished_ttt, tic_tac_toe,
                    [x-first_legal, o-first_legal], win(x)),
    findall(Id, statistics:completed_match(Id, _, _, _), Ids),
    assertion(Ids == [finished_ttt]),
    statistics:match_count(Matches),
    statistics:completed_match_count(Completed),
    assertion(Matches == 2),
    assertion(Completed == 1).

test(winner_and_draw_enumerators) :-
    statistics:clear_history,
    record_finished(nim_win, nim,
                    [player1-first_legal, player2-first_legal], win(player2)),
    record_finished(ttt_win, tic_tac_toe,
                    [x-first_legal, o-first_legal], win(x)),
    record_finished(ttt_draw, tic_tac_toe,
                    [x-first_legal, o-first_legal], draw),
    findall(Id-Winner, statistics:match_winner(Id, _, Winner), Winners),
    findall(Id, statistics:draw_match(Id, _), Draws),
    assertion(Winners == [nim_win-player2, ttt_win-x]),
    assertion(Draws == [ttt_draw]).

test(move_history_is_chronological) :-
    statistics:clear_history,
    nim_match(Start),
    statistics:play_match(Start, Id, Final),
    engine:match_status(Final, finished(win(player2))),
    statistics:move_history(Id, Moves),
    length(Moves, Count),
    Moves = [move(1, player1, _)|_],
    last(Moves, move(12, player2, _)),
    findall(Step, member(move(Step, _, _), Moves), Steps),
    numlist(1, 12, ExpectedSteps),
    assertion(Count == 12),
    assertion(Steps == ExpectedSteps).

test(move_count_by_game_sums_recorded_moves) :-
    statistics:clear_history,
    nim_match(NimStart),
    statistics:play_match(NimStart, _, _),
    ttt_match(TttStart),
    statistics:play_match(TttStart, _, _),
    statistics:move_count_by_game(nim, NimMoves),
    statistics:move_count_by_game(tic_tac_toe, TttMoves),
    assertion(NimMoves == 12),
    assertion(TttMoves == 7).

test(matches_by_game_counts_all_matches) :-
    statistics:clear_history,
    nim_match(NimOngoing),
    statistics:record_match(NimOngoing, nim_ongoing),
    record_finished(nim_done, nim,
                    [player1-first_legal, player2-first_legal], win(player2)),
    record_finished(ttt_done, tic_tac_toe,
                    [x-first_legal, o-first_legal], win(x)),
    statistics:matches_by_game(nim, NimMatches),
    statistics:matches_by_game(tic_tac_toe, TttMatches),
    findall(Game-Count, statistics:matches_by_game(Game, Count), Pairs),
    assertion(NimMatches == 2),
    assertion(TttMatches == 1),
    assertion(Pairs == [nim-2, tic_tac_toe-1]).

test(wins_and_draws_by_game) :-
    statistics:clear_history,
    record_finished(nim_p1, nim,
                    [player1-first_legal, player2-first_legal], win(player1)),
    record_finished(nim_p2, nim,
                    [player1-first_legal, player2-first_legal], win(player2)),
    record_finished(ttt_win, tic_tac_toe,
                    [x-first_legal, o-first_legal], win(x)),
    record_finished(ttt_draw, tic_tac_toe,
                    [x-first_legal, o-first_legal], draw),
    record_finished(c4_win, connect_four,
                    [red-first_legal, yellow-first_legal], win(red)),
    statistics:wins_by_game(nim, NimWins),
    statistics:draws_by_game(nim, NimDraws),
    statistics:wins_by_game(tic_tac_toe, TttWins),
    statistics:draws_by_game(tic_tac_toe, TttDraws),
    statistics:wins_by_game(connect_four, C4Wins),
    statistics:draws_by_game(connect_four, C4Draws),
    assertion(NimWins == 2),
    assertion(NimDraws == 0),
    assertion(TttWins == 1),
    assertion(TttDraws == 1),
    assertion(C4Wins == 1),
    assertion(C4Draws == 0).

test(outcomes_by_game_reports_distribution) :-
    statistics:clear_history,
    record_finished(nim_p1, nim,
                    [player1-first_legal, player2-first_legal], win(player1)),
    record_finished(nim_p2, nim,
                    [player1-first_legal, player2-first_legal], win(player2)),
    record_finished(nim_draw, nim,
                    [player1-first_legal, player2-first_legal], draw),
    findall(Outcome-Count,
            statistics:outcomes_by_game(nim, Outcome, Count),
            Distribution),
    statistics:outcomes_by_game(nim, win(player2), Player2Wins),
    statistics:outcomes_by_game(nim, draw, Draws),
    assertion(Distribution == [draw-1, win(player1)-1, win(player2)-1]),
    assertion(Player2Wins == 1),
    assertion(Draws == 1).

test(wins_by_player_enumerates_participants) :-
    statistics:clear_history,
    record_finished(nim_done, nim,
                    [player1-first_legal, player2-first_legal], win(player2)),
    record_finished(ttt_done, tic_tac_toe,
                    [x-first_legal, o-first_legal], win(x)),
    statistics:wins_by_player(player2, Player2Wins),
    statistics:wins_by_player(player1, Player1Wins),
    statistics:wins_by_player(x, XWins),
    statistics:wins_by_player(o, OWins),
    findall(Player-Wins, statistics:wins_by_player(Player, Wins), Pairs),
    assertion(Player2Wins == 1),
    assertion(Player1Wins == 0),
    assertion(XWins == 1),
    assertion(OWins == 0),
    assertion(Pairs == [o-0, player1-0, player2-1, x-1]).

test(wins_by_controller_attributes_winner) :-
    statistics:clear_history,
    record_finished(nim_done, nim,
                    [player1-first_legal, player2-ai(alpha_beta, 2)],
                    win(player2)),
    statistics:wins_by_controller(first_legal, FirstLegalWins),
    statistics:wins_by_controller(ai(alpha_beta, 2), AiWins),
    assertion(FirstLegalWins == 0),
    assertion(AiWins == 1).

test(player_statistics_summarizes_results) :-
    statistics:clear_history,
    record_finished(nim_done, nim,
                    [player1-first_legal, player2-first_legal], win(player2)),
    record_finished(ttt_win, tic_tac_toe,
                    [x-first_legal, o-first_legal], win(x)),
    record_finished(ttt_draw, tic_tac_toe,
                    [x-first_legal, o-first_legal], draw),
    statistics:player_statistics(player2,
                                 summary(P2Games, P2Wins, P2Losses, P2Draws)),
    statistics:player_statistics(player1,
                                 summary(P1Games, P1Wins, P1Losses, P1Draws)),
    statistics:player_statistics(x,
                                 summary(XGames, XWins, XLosses, XDraws)),
    statistics:player_statistics(o,
                                 summary(OGames, OWins, OLosses, ODraws)),
    assertion(summary(P2Games, P2Wins, P2Losses, P2Draws)
              == summary(1, 1, 0, 0)),
    assertion(summary(P1Games, P1Wins, P1Losses, P1Draws)
              == summary(1, 0, 1, 0)),
    assertion(summary(XGames, XWins, XLosses, XDraws)
              == summary(2, 1, 0, 1)),
    assertion(summary(OGames, OWins, OLosses, ODraws)
              == summary(2, 0, 1, 1)).

test(player_statistics_ignores_ongoing_matches) :-
    statistics:clear_history,
    nim_match(Ongoing),
    statistics:record_match(Ongoing, nim_ongoing),
    record_finished(nim_done, nim,
                    [player1-first_legal, player2-first_legal], win(player2)),
    statistics:player_statistics(player1, Summary),
    assertion(Summary == summary(1, 0, 1, 0)).

test(controller_statistics_summarizes_results) :-
    statistics:clear_history,
    record_finished(nim_done, nim,
                    [player1-first_legal, player2-ai(alpha_beta, 2)],
                    win(player2)),
    record_finished(ttt_win, tic_tac_toe,
                    [x-ai(alpha_beta, 2), o-first_legal], win(x)),
    record_finished(ttt_draw, tic_tac_toe,
                    [x-ai(alpha_beta, 2), o-first_legal], draw),
    statistics:controller_statistics(first_legal, FirstLegalSummary),
    statistics:controller_statistics(ai(alpha_beta, 2), AiSummary),
    assertion(FirstLegalSummary == summary(3, 0, 2, 1)),
    assertion(AiSummary == summary(3, 2, 0, 1)).

test(draw_count_matches_draw_matches) :-
    statistics:clear_history,
    record_finished(draw_one, tic_tac_toe,
                    [x-first_legal, o-first_legal], draw),
    record_finished(draw_two, nim,
                    [player1-first_legal, player2-first_legal], draw),
    record_finished(win_one, nim,
                    [player1-first_legal, player2-first_legal], win(player1)),
    statistics:draw_count(Draws),
    statistics:completed_match_count(Completed),
    assertion(Draws == 2),
    assertion(Completed == 3).

test(aggregates_are_empty_after_clear) :-
    statistics:clear_history,
    record_finished(nim_done, nim,
                    [player1-first_legal, player2-first_legal], win(player2)),
    statistics:match_count(Before),
    statistics:clear_history,
    statistics:match_count(After),
    statistics:completed_match_count(Completed),
    statistics:draw_count(Draws),
    findall(Game, statistics:matches_by_game(Game, _), Games),
    findall(Player, statistics:wins_by_player(Player, _), Players),
    findall(Controller, statistics:wins_by_controller(Controller, _),
            Controllers),
    assertion(Before == 1),
    assertion(After == 0),
    assertion(Completed == 0),
    assertion(Draws == 0),
    assertion(Games == []),
    assertion(Players == []),
    assertion(Controllers == []),
    assertion(\+ statistics:wins_by_game(nim, _)).

test(move_history_requires_a_recorded_match) :-
    statistics:clear_history,
    assertion(\+ statistics:move_history(missing, _)).

:- end_tests(phase6_statistics_query).
