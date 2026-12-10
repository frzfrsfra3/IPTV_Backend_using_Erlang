-module(realbackend_app).
-behaviour(application).

-export([start/2, stop/1]).

start(_StartType, _StartArgs) ->
    case realbackend_sup:start_link() of
        {ok, Pid} ->
            ok = rb_http:start(),
            {ok, Pid};
        Error ->
            Error
    end.

stop(_State) ->
    rb_http:stop(),
    ok.
