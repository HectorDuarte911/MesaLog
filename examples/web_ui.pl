:- module(web_ui, []).

:- use_module('../src/web').

% Runnable entry point for the MesaLog visual layer.
%
% Usage:
%   swipl -q examples/web_ui.pl
%
% Set MESALOG_PORT to listen on another port. The MesaLog.vbs launcher uses
% this for its --port option:
%   $env:MESALOG_PORT = 9090; swipl -q examples/web_ui.pl
%
% The server keeps running until interrupted with Ctrl+C. To use another port
% from the toplevel:
%   ?- use_module('src/web'), web:serve(9090).

main :-
    server_port(Port),
    catch(web:serve(Port),
          Error,
          ( print_message(error, Error),
            halt(1)
          )).

% server_port(-Port)
% Reads MESALOG_PORT when it is a valid TCP port and falls back to 8080.
server_port(Port) :-
    (   catch(getenv('MESALOG_PORT', Raw), _, fail),
        atom_number(Raw, Candidate),
        integer(Candidate),
        Candidate > 0,
        Candidate < 65536
    ->  Port = Candidate
    ;   Port = 8080
    ).

:- initialization(main, main).
