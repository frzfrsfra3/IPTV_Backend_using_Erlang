-module(rb_profile_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, [Action] = State) ->
    case cowboy_req:method(Req0) of
        <<"OPTIONS">> ->
            {ok, rb_json:reply(Req0, 204, #{}), State};
        Method ->
            case rb_auth:require_user(Req0) of
                {ok, _User} -> dispatch(Action, Method, Req0, State);
                {error, _} ->
                    {ok, rb_json:reply(Req0, 401, #{message => <<"No token">>}), State}
            end
    end.

dispatch(index, <<"POST">>, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    case rb_profile_service:get_all(Body) of
        {ok, Data} -> {ok, rb_json:reply(Req1, 200, Data), State};
        {error, Reason} -> {ok, rb_json:reply(Req1, 500, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(create, <<"POST">>, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    case rb_profile_service:create(Body) of
        {ok, Data} -> {ok, rb_json:reply(Req1, 201, #{message => <<"Created">>, data => Data}), State};
        {error, Reason} -> {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(get_by_id, <<"GET">>, Req0, State) ->
    Id = cowboy_req:binding(id, Req0),
    case rb_profile_service:get_by_id(Id) of
        {ok, Profile} -> {ok, rb_json:reply(Req0, 200, Profile), State};
        {error, not_found} -> {ok, rb_json:reply(Req0, 404, #{message => <<"Not found">>}), State};
        {error, Reason} -> {ok, rb_json:reply(Req0, 500, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(update, <<"POST">>, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    Id = rb_util:get(Body, id),
    case rb_profile_service:update(Id, Body) of
        {ok, Data} -> {ok, rb_json:reply(Req1, 200, #{message => <<"Updated">>, data => Data}), State};
        {error, Reason} -> {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(delete, <<"POST">>, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    Id = rb_util:get(Body, id),
    case rb_profile_service:delete(Id) of
        ok -> {ok, rb_json:reply(Req1, 200, #{message => <<"Deleted">>}), State};
        {error, Reason} -> {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(_, _, Req0, State) ->
    {ok, rb_json:reply(Req0, 405, #{message => <<"Method not allowed">>}), State}.
