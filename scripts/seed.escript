#!/usr/bin/env escript
%% -*- erlang -*-
%% Seed iptv_erlang (Erlang-branded data).
%% Usage (from project root, after rebar3 compile):
%%   escript scripts/seed.escript
%%   escript scripts/seed.escript --count=5000 --fresh

main(Args) ->
    {Count, Fresh} = parse_args(Args, 5000, false),
    add_paths(),
    {ok, _} = application:ensure_all_started(crypto),
    try rb_seed:run(Count, Fresh) of
        ok ->
            halt(0)
    catch
        Class:Reason:Stack ->
            io:format(standard_error, "Seed failed: ~p:~p~n~p~n", [Class, Reason, Stack]),
            halt(1)
    end.

add_paths() ->
    Root = filename:dirname(filename:dirname(escript:script_name())),
    Pattern = filename:join([Root, "_build", "default", "lib", "*", "ebin"]),
    code:add_pathsa(filelib:wildcard(Pattern)),
    ok.

parse_args([], Count, Fresh) ->
    {Count, Fresh};
parse_args(["--fresh" | Rest], Count, _) ->
    parse_args(Rest, Count, true);
parse_args([Arg | Rest], Count, Fresh) ->
    case string:prefix(Arg, "--count=") of
        nomatch ->
            parse_args(Rest, Count, Fresh);
        NumStr ->
            parse_args(Rest, list_to_integer(NumStr), Fresh)
    end.
