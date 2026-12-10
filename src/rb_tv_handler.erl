-module(rb_tv_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, [Action] = State) ->
    case cowboy_req:method(Req0) of
        <<"OPTIONS">> ->
            {ok, rb_json:reply(Req0, 204, #{}), State};
        Method ->
            case needs_auth(Action) of
                true ->
                    case rb_auth:require_user(Req0) of
                        {ok, User} ->
                            dispatch(Action, Method, User, Req0, State);
                        {error, _} ->
                            {ok, rb_json:reply(Req0, 401, #{message => <<"No token">>}), State}
                    end;
                false ->
                    dispatch(Action, Method, undefined, Req0, State)
            end
    end.

needs_auth(_) -> true.

dispatch(index, <<"POST">>, _User, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    reply_result(rb_tv_service:get_customers(Body), 200, 500, Req1, State);

dispatch(pending, <<"POST">>, _User, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    reply_result(rb_tv_service:get_pending_customers(Body), 200, 500, Req1, State);

dispatch(get_profiles, <<"GET">>, _User, Req0, State) ->
    reply_result(rb_tv_service:get_profiles_for_activation(), 200, 500, Req0, State);

dispatch(create, <<"POST">>, User, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    case rb_tv_service:create_customer(Body, maps:get(id, User)) of
        {ok, Tv} ->
            {ok, rb_json:reply(Req1, 201, #{message => <<"Customer created">>, data => Tv}), State};
        {error, Reason} ->
            {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(get_by_id, <<"GET">>, _User, Req0, State) ->
    Id = cowboy_req:binding(id, Req0),
    case rb_tv_service:get_customer_by_id(Id) of
        {ok, Data} -> {ok, rb_json:reply(Req0, 200, Data), State};
        {error, Reason} -> {ok, rb_json:reply(Req0, 404, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(update, <<"POST">>, _User, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    case rb_tv_service:update_customer(Body) of
        {ok, Data} -> {ok, rb_json:reply(Req1, 200, #{message => <<"Updated">>, data => Data}), State};
        {error, Reason} -> {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(activate, <<"POST">>, _User, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    case rb_tv_service:activate_customer(Body) of
        {ok, Data} -> {ok, rb_json:reply(Req1, 200, #{message => <<"Activated">>, data => Data}), State};
        {error, Reason} -> {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(delete, <<"POST">>, _User, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    Id = rb_util:get(Body, id),
    case rb_tv_service:delete_customer(Id) of
        ok -> {ok, rb_json:reply(Req1, 200, #{message => <<"Deleted">>}), State};
        {error, Reason} -> {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(activate_or_cancel, <<"POST">>, _User, Req0, State) ->
    {ok, Body, Req1} = rb_json:read_body(Req0),
    case rb_tv_service:activate_or_cancel(Body) of
        {ok, Data} -> {ok, rb_json:reply(Req1, 200, #{message => <<"Status updated">>, data => Data}), State};
        {error, Reason} -> {ok, rb_json:reply(Req1, 400, #{message => rb_util:to_bin(Reason)}), State}
    end;

dispatch(_, _, _, Req0, State) ->
    {ok, rb_json:reply(Req0, 405, #{message => <<"Method not allowed">>}), State}.

reply_result({ok, Data}, OkStatus, _ErrStatus, Req, State) ->
    {ok, rb_json:reply(Req, OkStatus, Data), State};
reply_result({error, Reason}, _OkStatus, ErrStatus, Req, State) ->
    {ok, rb_json:reply(Req, ErrStatus, #{message => rb_util:to_bin(Reason)}), State}.
