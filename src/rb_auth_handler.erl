-module(rb_auth_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    case cowboy_req:method(Req0) of
        <<"OPTIONS">> ->
            Req = rb_json:reply(Req0, 204, #{}),
            {ok, Req, State};
        <<"POST">> ->
            case rb_json:read_body(Req0) of
                {ok, Body, Req1} ->
                    case rb_auth:login(Body) of
                        {ok, Result} ->
                            Req = rb_json:reply(Req1, 200, Result),
                            {ok, Req, State};
                        {error, invalid_credentials} ->
                            Req = rb_json:reply(Req1, 401, #{message => <<"Invalid credentials">>}),
                            {ok, Req, State};
                        {error, Reason} ->
                            Msg = rb_util:to_bin(io_lib:format("~p", [Reason])),
                            Req = rb_json:reply(Req1, 500, #{message => Msg}),
                            {ok, Req, State}
                    end;
                {error, _, Req1} ->
                    Req = rb_json:reply(Req1, 400, #{message => <<"Bad body">>}),
                    {ok, Req, State}
            end;
        _ ->
            Req = rb_json:reply(Req0, 405, #{message => <<"Method not allowed">>}),
            {ok, Req, State}
    end.
