-module(rb_json).

-export([
    encode/1,
    decode/1,
    reply/3,
    reply_text/3,
    read_body/1,
    cors_headers/0
]).

encode(Term) ->
    jsx:encode(normalize(Term)).

decode(Bin) when is_binary(Bin) ->
    case Bin of
        <<>> -> #{};
        _ ->
            try jsx:decode(Bin, [{return_maps, true}, {labels, atom}])
            catch _:_ ->
                try jsx:decode(Bin, [{return_maps, true}])
                catch _:_ -> #{}
                end
            end
    end;
decode(_) ->
    #{}.

reply(Req, Status, Body) when is_map(Body); is_list(Body) ->
    Headers = cors_headers() ++ [{<<"content-type">>, <<"application/json">>}],
    cowboy_req:reply(Status, maps:from_list(Headers), encode(Body), Req);
reply(Req, Status, Body) when is_binary(Body) ->
    Headers = cors_headers() ++ [{<<"content-type">>, <<"application/json">>}],
    cowboy_req:reply(Status, maps:from_list(Headers), Body, Req).

reply_text(Req, Status, Text) when is_list(Text) ->
    reply_text(Req, Status, list_to_binary(Text));
reply_text(Req, Status, Text) when is_binary(Text) ->
    Headers = cors_headers() ++ [{<<"content-type">>, <<"text/plain">>}],
    cowboy_req:reply(Status, maps:from_list(Headers), Text, Req).

read_body(Req0) ->
    case cowboy_req:read_body(Req0) of
        {ok, Data, Req} -> {ok, decode(Data), Req};
        {more, _Data, Req} -> {error, body_too_large, Req}
    end.

cors_headers() ->
    [
        {<<"access-control-allow-origin">>, <<"*">>},
        {<<"access-control-allow-headers">>, <<"authorization, content-type, x-token, x-stream-slug">>},
        {<<"access-control-allow-methods">>, <<"GET, POST, PUT, DELETE, OPTIONS">>}
    ].

%% Convert proplists / mixed terms into jsx-friendly maps/lists.
normalize(Map) when is_map(Map) ->
    maps:from_list([{normalize_key(K), normalize(V)} || {K, V} <- maps:to_list(Map)]);
normalize([{_, _} | _] = PL) ->
    maps:from_list([{normalize_key(K), normalize(V)} || {K, V} <- PL]);
normalize(List) when is_list(List) ->
    case io_lib:printable_unicode_list(List) of
        true -> unicode:characters_to_binary(List);
        false -> [normalize(X) || X <- List]
    end;
normalize(Atom) when is_atom(Atom) -> Atom;
normalize(Bin) when is_binary(Bin) -> Bin;
normalize(Int) when is_integer(Int) -> Int;
normalize(Float) when is_float(Float) -> Float;
normalize(true) -> true;
normalize(false) -> false;
normalize(null) -> null;
normalize(undefined) -> null;
normalize(Other) ->
    iolist_to_binary(io_lib:format("~p", [Other])).

normalize_key(K) when is_atom(K) -> K;
normalize_key(K) when is_binary(K) -> binary_to_atom(K, utf8);
normalize_key(K) when is_list(K) -> list_to_atom(K);
normalize_key(K) -> K.
