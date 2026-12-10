-module(rb_stream_service).

-export([
    get_all/1,
    create/1,
    get_by_id/1,
    update/2,
    delete/1,
    start/1,
    stop/1
]).

get_all(Params) ->
    Page0 = rb_util:get(Params, page, 1),
    PerPage0 = rb_util:get(Params, per_page, 10),
    case rb_db:query("SELECT COUNT(*) AS count FROM streams") of
        {ok, [#{count := Total0}]} ->
            Total = to_num(Total0),
            {Page, PerPage, Offset, LastPage} = rb_util:pagination(Page0, PerPage0, Total),
            Sql =
                "SELECT streams.*, tv_profiles.title AS profile_title "
                "FROM streams LEFT JOIN tv_profiles ON streams.profile_id = tv_profiles.id "
                "ORDER BY streams.id DESC LIMIT ? OFFSET ?",
            case rb_db:query(Sql, [PerPage, Offset]) of
                {ok, Rows} ->
                    Data = [enrich(R) || R <- Rows],
                    {ok, #{
                        data => Data,
                        current_page => Page,
                        per_page => PerPage,
                        total => Total,
                        last_page => LastPage
                    }};
                {error, Reason} -> {error, Reason}
            end;
        {error, Reason} -> {error, Reason}
    end.

enrich(Row) ->
    Profile = case maps:get(profile_id, Row, null) of
        null -> null;
        undefined -> null;
        Pid -> #{id => Pid, title => maps:get(profile_title, Row, null)}
    end,
    Row#{profile => Profile}.

create(Data) ->
    Sql =
        "INSERT INTO streams (title, slug, source_url, source_type, profile_id, created_by, status) "
        "VALUES (?, ?, ?, ?, ?, ?, 'inactive')",
    Params = [
        rb_util:get(Data, title),
        rb_util:get(Data, slug),
        rb_util:get(Data, source_url),
        rb_util:get(Data, source_type, <<"hls">>),
        rb_util:get(Data, profile_id, null),
        rb_util:get(Data, created_by)
    ],
    case rb_db:execute(Sql, Params) of
        ok ->
            {ok, Id} = rb_db:insert_id(),
            {ok, Data#{id => Id, status => <<"inactive">>}};
        {error, Reason} -> {error, Reason}
    end.

get_by_id(Id) ->
    case rb_db:query("SELECT * FROM streams WHERE id = ? LIMIT 1", [Id]) of
        {ok, [Row]} -> {ok, Row};
        {ok, []} -> {error, not_found};
        {error, Reason} -> {error, Reason}
    end.

update(Id, Data) ->
    Fields = [title, slug, source_url, source_type, profile_id, status],
    {Sets, Params} = lists:foldl(
        fun(Field, {AccSets, AccParams}) ->
            case rb_util:get(Data, Field) of
                undefined -> {AccSets, AccParams};
                V -> {[atom_to_list(Field) ++ " = ?" | AccSets], AccParams ++ [V]}
            end
        end,
        {[], []},
        Fields
    ),
    case Sets of
        [] -> get_by_id(Id);
        _ ->
            Sql = "UPDATE streams SET " ++ string:join(lists:reverse(Sets), ", ") ++ " WHERE id = ?",
            case rb_db:execute(Sql, Params ++ [Id]) of
                ok -> get_by_id(Id);
                {error, Reason} -> {error, Reason}
            end
    end.

delete(Id) ->
    _ = stop(Id),
    case rb_db:execute("DELETE FROM streams WHERE id = ?", [Id]) of
        ok -> ok;
        {error, Reason} -> {error, Reason}
    end.

start(Id) ->
    case get_by_id(Id) of
        {error, not_found} -> {error, <<"Stream not found">>};
        {error, Reason} -> {error, Reason};
        {ok, Stream} ->
            Status = maps:get(status, Stream),
            case Status of
                <<"active">> -> {error, <<"Already running">>};
                <<"starting">> -> {error, <<"Already running">>};
                "active" -> {error, <<"Already running">>};
                "starting" -> {error, <<"Already running">>};
                _ ->
                    ok = rb_db:execute("UPDATE streams SET status = 'starting' WHERE id = ?", [Id]),
                    broadcast(#{id => Id, status => <<"starting">>}),
                    spawn(fun() -> do_start(Stream) end),
                    {ok, #{stream_id => Id, status => <<"starting">>}}
            end
    end.

do_start(Stream) ->
    Id = maps:get(id, Stream),
    case rb_ffmpeg_manager:start_stream(Stream) of
        {ok, Pid} ->
            rb_db:execute("UPDATE streams SET pid = ?, status = 'active' WHERE id = ?", [Pid, Id]),
            broadcast(#{id => Id, status => <<"active">>});
        {error, _Reason} ->
            rb_db:execute("UPDATE streams SET status = 'inactive', pid = NULL WHERE id = ?", [Id]),
            broadcast(#{id => Id, status => <<"inactive">>})
    end.

stop(Id) ->
    case get_by_id(Id) of
        {ok, Stream} ->
            rb_ffmpeg_manager:stop_stream(Stream),
            rb_db:execute("UPDATE streams SET pid = NULL, status = 'inactive' WHERE id = ?", [Id]),
            broadcast(#{id => Id, status => <<"inactive">>}),
            ok;
        {error, not_found} -> {error, <<"Stream not found">>};
        {error, Reason} -> {error, Reason}
    end.

broadcast(StreamMap) ->
    rb_ws_hub:broadcast(#{
        event => <<"stream.status.changed">>,
        data => #{stream => StreamMap}
    }).

to_num(N) when is_integer(N) -> N;
to_num(N) when is_float(N) -> trunc(N);
to_num(N) when is_binary(N) -> binary_to_integer(N);
to_num(_) -> 0.
