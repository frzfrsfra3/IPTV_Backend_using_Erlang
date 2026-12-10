-module(rb_ws_handler).

-export([init/2]).
-export([websocket_init/1, websocket_handle/2, websocket_info/2, terminate/3]).

init(Req0, State) ->
    case cowboy_req:parse_header(<<"upgrade">>, Req0) of
        undefined ->
            %% Non-WS hit on /socket.io — acknowledge like a health ping
            Req = rb_json:reply(Req0, 200, #{ok => true, transport => <<"websocket">>}),
            {ok, Req, State};
        _ ->
            {cowboy_websocket, Req0, State}
    end.

websocket_init(State) ->
    rb_ws_hub:register(self()),
    logger:info("WS client connected: ~p", [self()]),
    {ok, State}.

websocket_handle({text, Msg}, State) ->
    %% Echo ping / ignore client messages (compat with simple clients)
    case Msg of
        <<"ping">> -> {reply, {text, <<"pong">>}, State};
        _ -> {ok, State}
    end;
websocket_handle(_Frame, State) ->
    {ok, State}.

websocket_info({ws_broadcast, Bin}, State) ->
    {reply, {text, Bin}, State};
websocket_info(_Info, State) ->
    {ok, State}.

terminate(_Reason, _Req, _State) ->
    rb_ws_hub:unregister(self()),
    ok.
