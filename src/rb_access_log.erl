-module(rb_access_log).

-export([metrics_callback/1]).

%% Cowboy metrics hook — prints one line per finished HTTP request.
metrics_callback(#{
    req := Req,
    resp_status := Status,
    req_start := Start,
    req_end := End
}) ->
    Method = cowboy_req:method(Req),
    Path = cowboy_req:path(Req),
    Micros = erlang:convert_time_unit(End - Start, native, microsecond),
    Ms = Micros / 1000,
    io:format("[API] ~s ~s -> ~p (~.2f ms)~n", [Method, Path, Status, Ms]),
    ok;
metrics_callback(_) ->
    ok.
