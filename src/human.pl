:- module(human, [
    human_move/3,
    human_move/4
]).

:- use_module(game).
:- use_module(engine).
:- use_module(mesalog).
:- use_module(dsl).
:- use_module(arbiter, [reason_message/2]).

% Human move source for MesaLog (Phase 7, Subphase 1).
%
% This module installs a human controller as a clause of the multifile
% engine:choose_move/5 hook. It closes the interactive path:
%
%   typed text -> dsl:read_move/4 -> mesalog:validate_move/4 -> engine step
%
% The DSL only translates the phrase; legality stays in the arbiter through
% mesalog:validate_move/4. Invalid or unparsable input is reported and the
% prompt repeats, so a typo never produces an illegal engine transition.
%
% Controllers:
% - human: reads moves from user_input, for real interactive play.
% - human(Stream): reads moves from Stream, for scripted demos and tests.
%
% Input lines are DSL phrases; an optional trailing period is accepted. Leading
% and trailing whitespace is ignored and blank lines simply prompt again.
%   remove 2 from 1
%   place x at (2,3)
%   drop piece in 4

:- multifile engine:choose_move/5.

% engine:choose_move/5 clauses make the human source available to the engine
% alongside first_legal, fixed(Move), and the ai(...) controllers.
engine:choose_move(human, Game, State, _Player, Move) :-
    human_move(Game, State, user_input, Move).
engine:choose_move(human(Stream), Game, State, _Player, Move) :-
    human_move(Game, State, Stream, Move).

%% human_move(+Game, +State, -Move)
% Reads one legal move for Game in State from user_input.
human_move(Game, State, Move) :-
    human_move(Game, State, user_input, Move).

%% human_move(+Game, +State, +Stream, -Move)
% Reads DSL text from Stream until it parses and validates to a legal move.
% End of input raises an end_of_file error instead of looping forever.
human_move(Game, State, Stream, Move) :-
    must_be(atom, Game),
    must_be(stream, Stream),
    repeat,
    prompt_for_move(Game, State),
    read_line_to_string(Stream, Line),
    (   Line == end_of_file
    ->  throw(error(end_of_file, human_move(Game, State)))
    ;   normalize_line(Line, Text),
        (   Text == ''
        ->  format('Please enter a move.~n', []),
            fail
        ;   parse_and_validate(Text, Game, State, Move)
        )
    ),
    !.

% normalize_line(+Line, -Text)
% Trims leading/trailing whitespace and collapses internal runs of spaces, so
% indented input and accidental blank lines behave like plain DSL phrases.
normalize_line(Line, Text) :-
    split_string(Line, " \t\r\n", " \t\r\n", Parts),
    atomic_list_concat(Parts, ' ', Text).

% prompt_for_move(+Game, +State)
% Shows whose turn it is before reading the next line. The prompt is written to
% current_output; the move itself is read from the controller stream.
prompt_for_move(Game, State) :-
    (   game:current_player(Game, State, Player)
    ->  format('~w to move in ~w. Enter a move: ', [Player, Game])
    ;   format('Enter a move for ~w: ', [Game])
    ),
    flush_output.

% parse_and_validate(+Text, +Game, +State, -Move)
% Parses one line with the DSL, then checks it through the normal validation
% flow. Parsing errors and rejected moves are reported and fail, which sends
% human_move/4 back to the prompt.
parse_and_validate(Line, Game, State, Move) :-
    catch(dsl:read_move(Line, Game, State, Candidate),
          Error,
          ( report_input_error(Error), fail )),
    mesalog:validate_move(Game, State, Candidate, Validation),
    (   Validation == ok
    ->  Move = Candidate
    ;   Validation = error(Reason)
    ->  reason_message(Reason, Message),
        format('Move rejected: ~w~n', [Message]),
        fail
    ;   format('Move could not be validated: ~w~n', [Validation]),
        fail
    ).

% report_input_error(+Error)
% Turns the most common DSL errors into short, actionable messages.
report_input_error(error(syntax_error(Detail), _Context)) :-
    !,
    format('Could not parse the move: ~w~n', [Detail]).
report_input_error(error(domain_error(dsl_move(Game), Term), _Context)) :-
    !,
    format('~w does not understand the move ~w.~n', [Game, Term]).
report_input_error(error(domain_error(current_player(Player), Mark), _Context)) :-
    !,
    format('It is ~w''s turn; ~w is not the mark to place.~n', [Player, Mark]).
report_input_error(error(type_error(Type, Value), _Context)) :-
    !,
    format('Expected ~w but got ~w.~n', [Type, Value]).
report_input_error(Error) :-
    format('Could not read the move: ~w~n', [Error]).
