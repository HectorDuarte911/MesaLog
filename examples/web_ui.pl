:- module(web_ui, []).

:- use_module('../src/web').

% Runnable entry point for the MesaLog visual layer.
%
% Usage:
%   swipl -q examples/web_ui.pl
%
% The server keeps running until interrupted with Ctrl+C. To use another port,
% start it from the toplevel instead:
%   ?- use_module('src/web'), web:serve(9090).

main :-
    catch(web:serve(8080),
          Error,
          ( print_message(error, Error),
            halt(1)
          )).

:- initialization(main, main).
