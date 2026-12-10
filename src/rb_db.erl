-module(rb_db).
-behaviour(gen_server).

-export([start_link/0]).
-export([query/1, query/2, execute/1, execute/2, insert_id/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-define(SERVER, ?MODULE).

start_link() ->
    gen_server:start_link({local, ?SERVER}, ?MODULE, [], []).

query(Sql) ->
    query(Sql, []).

query(Sql, Params) ->
    gen_server:call(?SERVER, {query, Sql, Params}, 30000).

execute(Sql) ->
    execute(Sql, []).

execute(Sql, Params) ->
    gen_server:call(?SERVER, {execute, Sql, Params}, 30000).

insert_id() ->
    gen_server:call(?SERVER, insert_id, 10000).

init([]) ->
    Opts = rb_config:mysql_opts(),
    case mysql:start_link(Opts) of
        {ok, Conn} ->
            {ok, #{conn => Conn}};
        {error, Reason} ->
            logger:error("MySQL connect failed: ~p", [Reason]),
            {stop, {mysql_connect_failed, Reason}}
    end.

handle_call({query, Sql, Params}, _From, #{conn := Conn} = State) ->
    Result = case Params of
        [] -> mysql:query(Conn, Sql);
        _ -> mysql:query(Conn, Sql, Params)
    end,
    Reply = case Result of
        {ok, ColumnNames, Rows} ->
            Cols = [to_atom_col(C) || C <- ColumnNames],
            {ok, rb_util:rows_to_maps(Cols, Rows)};
        {ok, ColumnNames, Rows, _Activity} ->
            Cols = [to_atom_col(C) || C <- ColumnNames],
            {ok, rb_util:rows_to_maps(Cols, Rows)};
        ok ->
            {ok, []};
        {error, Reason} ->
            {error, Reason}
    end,
    {reply, Reply, State};

handle_call({execute, Sql, Params}, _From, #{conn := Conn} = State) ->
    Result = case Params of
        [] -> mysql:query(Conn, Sql);
        _ -> mysql:query(Conn, Sql, Params)
    end,
    Reply = case Result of
        ok -> ok;
        {ok, _} -> ok;
        {ok, _, _} -> ok;
        {ok, _, _, _} -> ok;
        {error, Reason} -> {error, Reason}
    end,
    {reply, Reply, State};

handle_call(insert_id, _From, #{conn := Conn} = State) ->
    case catch mysql:insert_id(Conn) of
        Id when is_integer(Id) ->
            {reply, {ok, Id}, State};
        _ ->
            case mysql:query(Conn, "SELECT LAST_INSERT_ID() AS id") of
                {ok, _, [[Id]]} -> {reply, {ok, Id}, State};
                {ok, _, [{Id}]} -> {reply, {ok, Id}, State};
                {ok, _, [Row]} when is_list(Row) -> {reply, {ok, hd(Row)}, State};
                Other -> {reply, {error, Other}, State}
            end
    end;

handle_call(_Req, _From, State) ->
    {reply, {error, unknown}, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, #{conn := Conn}) ->
    catch mysql:stop(Conn),
    ok;
terminate(_Reason, _) ->
    ok.

code_change(_Old, State, _Extra) ->
    {ok, State}.

to_atom_col(C) when is_binary(C) -> binary_to_atom(C, utf8);
to_atom_col(C) when is_list(C) -> list_to_atom(C);
to_atom_col(C) when is_atom(C) -> C.
