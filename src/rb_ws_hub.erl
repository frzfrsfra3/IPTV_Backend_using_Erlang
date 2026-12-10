-module(rb_ws_hub).
-behaviour(gen_server).

-export([start_link/0, register/1, unregister/1, broadcast/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-define(SERVER, ?MODULE).

start_link() ->
    gen_server:start_link({local, ?SERVER}, ?MODULE, [], []).

register(Pid) ->
    gen_server:cast(?SERVER, {register, Pid}).

unregister(Pid) ->
    gen_server:cast(?SERVER, {unregister, Pid}).

broadcast(Payload) when is_map(Payload) ->
    gen_server:cast(?SERVER, {broadcast, Payload}).

init([]) ->
    {ok, #{clients => #{}}}.

handle_call(_Req, _From, State) ->
    {reply, ok, State}.

handle_cast({register, Pid}, #{clients := Clients} = State) ->
    monitor(process, Pid),
    {noreply, State#{clients := Clients#{Pid => true}}};

handle_cast({unregister, Pid}, #{clients := Clients} = State) ->
    {noreply, State#{clients := maps:remove(Pid, Clients)}};

handle_cast({broadcast, Payload}, #{clients := Clients} = State) ->
    Bin = rb_json:encode(Payload),
    maps:foreach(fun(Pid, _) ->
        Pid ! {ws_broadcast, Bin}
    end, Clients),
    {noreply, State};

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info({'DOWN', _Ref, process, Pid, _Reason}, #{clients := Clients} = State) ->
    {noreply, State#{clients := maps:remove(Pid, Clients)}};

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

code_change(_Old, State, _Extra) ->
    {ok, State}.
