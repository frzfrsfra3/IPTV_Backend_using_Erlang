-module(rb_stream_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, [Action] = State) ->
    case cowboy_req:method(Req0) of
        <<"OPTIONS">> ->
            {ok, rb_json:reply(Req0, 204, #{}), State};
        Method ->
            case rb_auth:require_user(Req0) of
                {ok, User} -> dispatch(Action, Method, User, Req0, State);
                {error, _} ->
                    {ok, rb_json:reply(Req0, 401, #{message => <<"No token">>}), State}
            end
    end.

%% GET/POST /api/streams
dispatch(collection, <<"GET">>, _User, Req0, State) ->
    Qs = maps:from_list(cowboy_req:parse_qs(Req0)),
    case rb_stream_service:get_all(Qs) of
        {ok, Data} -> {ok, rb_json:reply(Req0, 200, Data), State};
        {error, Reason} -> {ok, rb_json:reply(Req0, 500, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(collection, <<"POST">>, User, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    Data = Body#{created_by => maps:get(id, User)},
    case rb_stream_service:create(Data) of
        {ok, Stream} ->
            {ok, rb_json:reply(Req1, 201, #{message => <<"Stream created">>, data => Stream}), State};
        {error, Reason} ->
            {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

%% GET/PUT/DELETE /api/streams/:id
dispatch(item, <<"GET">>, _User, Req0, State) ->
    Id = cowboy_req:binding(id, Req0),
    case rb_stream_service:get_by_id(Id) of
        {ok, Stream} -> {ok, rb_json:reply(Req0, 200, Stream), State};
        {error, not_found} -> {ok, rb_json:reply(Req0, 404, #{message => <<"Not found">>}), State};
        {error, Reason} -> {ok, rb_json:reply(Req0, 500, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(item, <<"PUT">>, _User, Req0, State) ->
    Id = cowboy_req:binding(id, Req0),
    {ok, Body, Req1} = rb_json:read_body(Req0),
    case rb_stream_service:update(Id, Body) of
        {ok, Stream} ->
            {ok, rb_json:reply(Req1, 200, #{message => <<"Updated">>, data => Stream}), State};
        {error, Reason} ->
            {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(item, <<"DELETE">>, _User, Req0, State) ->
    Id = cowboy_req:binding(id, Req0),
    case rb_stream_service:delete(Id) of
        ok -> {ok, rb_json:reply(Req0, 200, #{message => <<"Deleted">>}), State};
        {error, Reason} -> {ok, rb_json:reply(Req0, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(start, <<"POST">>, _User, Req0, State) ->
    Id = cowboy_req:binding(id, Req0),
    case rb_stream_service:start(Id) of
        {ok, Result} ->
            {ok, rb_json:reply(Req0, 200, maps:merge(#{message => <<"Stream will start">>}, Result)), State};
        {error, Reason} ->
            {ok, rb_json:reply(Req0, 409, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(stop, <<"POST">>, _User, Req0, State) ->
    Id = cowboy_req:binding(id, Req0),
    case rb_stream_service:stop(Id) of
        ok -> {ok, rb_json:reply(Req0, 200, #{message => <<"Stream stopped">>}), State};
        {error, Reason} -> {ok, rb_json:reply(Req0, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(_, _, _, Req0, State) ->
    {ok, rb_json:reply(Req0, 405, #{message => <<"Method not allowed">>}), State}.
