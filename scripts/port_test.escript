#!/usr/bin/env escript
%%! -noshell
main(_) ->
    Ports = [3000, 3001, 3002, 3010, 8080],
    lists:foreach(fun(P) ->
        case gen_tcp:listen(P, [{reuseaddr, true}, {ip, {127,0,0,1}}]) of
            {ok, L} -> gen_tcp:close(L), io:format("127.0.0.1:~p OK~n", [P]);
            {error, R} -> io:format("127.0.0.1:~p FAIL ~p~n", [P, R])
        end,
        case gen_tcp:listen(P, [{reuseaddr, true}]) of
            {ok, L2} -> gen_tcp:close(L2), io:format("0.0.0.0:~p OK~n", [P]);
            {error, R2} -> io:format("0.0.0.0:~p FAIL ~p~n", [P, R2])
        end
    end, Ports).
