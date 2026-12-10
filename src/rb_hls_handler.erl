-module(rb_hls_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, [Action] = State) ->
    case cowboy_req:method(Req0) of
        <<"OPTIONS">> ->
            {ok, rb_json:reply(Req0, 204, #{}), State};
        _ ->
            dispatch(Action, Req0, State)
    end.

%% GET /api/stream/auth  — x-token or ?token=
dispatch(auth, Req0, State) ->
    Token = case cowboy_req:header(<<"x-token">>, Req0) of
        undefined ->
            Qs = maps:from_list(cowboy_req:parse_qs(Req0)),
            maps:get(<<"token">>, Qs, undefined);
        T -> T
    end,
    case Token of
        undefined ->
            {ok, rb_json:reply_text(Req0, 401, <<"Unauthorized">>), State};
        _ ->
            Sql = "SELECT id FROM tv WHERE stream_token = ? AND status = 1 AND expired_date > NOW() LIMIT 1",
            case rb_db:query(Sql, [Token]) of
                {ok, [_]} -> {ok, rb_json:reply_text(Req0, 200, <<"OK">>), State};
                {ok, []} -> {ok, rb_json:reply_text(Req0, 403, <<"Forbidden">>), State};
                {error, _} -> {ok, rb_json:reply_text(Req0, 500, <<"Error">>), State}
            end
    end;

%% GET /api/stream-auth-check[/:slug] — Basic auth
dispatch(check, Req0, State) ->
    case cowboy_req:header(<<"authorization">>, Req0) of
        <<"Basic ", Base64/binary>> ->
            case decode_basic(Base64) of
                {ok, Username, Password} ->
                    case rb_db:query("SELECT * FROM tv WHERE username = ? LIMIT 1", [Username]) of
                        {ok, [Tv]} ->
                            Hash = maps:get(password, Tv),
                            case rb_util:check_password(Password, Hash) of
                                false ->
                                    {ok, rb_json:reply_text(Req0, 401, <<"Invalid credentials">>), State};
                                true ->
                                    case subscription_ok(Tv) of
                                        false ->
                                            {ok, rb_json:reply_text(Req0, 403, <<"Subscription expired / inactive">>), State};
                                        true ->
                                            Slug = case cowboy_req:binding(slug, Req0, undefined) of
                                                undefined -> cowboy_req:header(<<"x-stream-slug">>, Req0);
                                                S -> S
                                            end,
                                            case check_stream_profile(Slug, Tv) of
                                                ok ->
                                                    {ok, rb_json:reply_text(Req0, 200, <<"OK">>), State};
                                                denied ->
                                                    {ok, rb_json:reply_text(Req0, 403, <<"Stream not allowed">>), State}
                                            end
                                    end
                            end;
                        {ok, []} ->
                            {ok, rb_json:reply_text(Req0, 401, <<"Invalid credentials">>), State};
                        {error, _} ->
                            {ok, rb_json:reply_text(Req0, 500, <<"Error">>), State}
                    end;
                error ->
                    {ok, rb_json:reply_text(Req0, 401, <<"Authorization Required">>), State}
            end;
        _ ->
            {ok, rb_json:reply_text(Req0, 401, <<"Authorization Required">>), State}
    end;

%% GET /api/hls-proxy/:slug/:file?username=&password=
dispatch(proxy, Req0, State) ->
    Qs = maps:from_list(cowboy_req:parse_qs(Req0)),
    Username = maps:get(<<"username">>, Qs, undefined),
    Password = maps:get(<<"password">>, Qs, undefined),
    case {Username, Password} of
        {undefined, _} ->
            {ok, rb_json:reply_text(Req0, 400, <<"Missing credentials">>), State};
        {_, undefined} ->
            {ok, rb_json:reply_text(Req0, 400, <<"Missing credentials">>), State};
        _ ->
            case rb_db:query("SELECT * FROM tv WHERE username = ? LIMIT 1", [Username]) of
                {ok, [Tv]} ->
                    case rb_util:check_password(Password, maps:get(password, Tv)) of
                        false ->
                            {ok, rb_json:reply_text(Req0, 401, <<"Invalid credentials">>), State};
                        true ->
                            Slug = cowboy_req:binding(slug, Req0),
                            File = cowboy_req:binding(file, Req0),
                            Path = filename:join([rb_config:hls_base_path(), binary_to_list(Slug), binary_to_list(File)]),
                            case file:read_file(Path) of
                                {ok, Bin} ->
                                    CT = case lists:suffix(".m3u8", binary_to_list(File)) of
                                        true -> <<"application/vnd.apple.mpegurl">>;
                                        false -> <<"video/MP2T">>
                                    end,
                                    Headers = maps:from_list(rb_json:cors_headers() ++ [
                                        {<<"content-type">>, CT}
                                    ]),
                                    Req = cowboy_req:reply(200, Headers, Bin, Req0),
                                    {ok, Req, State};
                                {error, _} ->
                                    {ok, rb_json:reply_text(Req0, 404, <<"File not found">>), State}
                            end
                    end;
                {ok, []} ->
                    {ok, rb_json:reply_text(Req0, 401, <<"Invalid credentials">>), State};
                {error, _} ->
                    {ok, rb_json:reply_text(Req0, 500, <<"Error">>), State}
            end
    end.

decode_basic(Base64) ->
    try
        Decoded = base64:decode(Base64),
        case binary:split(Decoded, <<":">>) of
            [User, Pass] -> {ok, User, Pass};
            _ -> error
        end
    catch
        _:_ -> error
    end.

subscription_ok(Tv) ->
    StatusFlag = maps:get(status, Tv, 0),
    Activate = rb_util:to_bin(maps:get(activate_status, Tv, <<>>)),
    Expired = rb_util:to_bin(maps:get(expired_date, Tv, <<"1970-01-01">>)),
    Today = list_to_binary(rb_util:today()),
    (StatusFlag =:= 1 orelse StatusFlag =:= true)
        andalso Activate =:= <<"active">>
        andalso Expired > Today.

check_stream_profile(undefined, _) -> ok;
check_stream_profile(null, _) -> ok;
check_stream_profile(Slug, Tv) ->
    case rb_db:query("SELECT profile_id FROM streams WHERE slug = ? LIMIT 1", [Slug]) of
        {ok, []} -> ok;
        {ok, [#{profile_id := null}]} -> ok;
        {ok, [#{profile_id := undefined}]} -> ok;
        {ok, [#{profile_id := StreamProfileId}]} ->
            case maps:get(profile_id, Tv) of
                StreamProfileId -> ok;
                _ -> denied
            end;
        _ -> ok
    end.
