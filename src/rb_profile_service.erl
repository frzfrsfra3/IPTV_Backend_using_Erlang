-module(rb_profile_service).

-export([get_all/1, create/1, get_by_id/1, update/2, delete/1]).

get_all(Params) ->
    Page0 = rb_util:get(Params, page, 1),
    PerPage0 = rb_util:get(Params, per_page, 10),
    Q = rb_util:get(Params, q),
    {Where, Bind} = case Q of
        undefined -> {"1=1", []};
        null -> {"1=1", []};
        <<>> -> {"1=1", []};
        _ ->
            Like = <<"%", (rb_util:to_bin(Q))/binary, "%">>,
            {"title LIKE ?", [Like]}
    end,
    case rb_db:query("SELECT COUNT(*) AS count FROM tv_profiles WHERE " ++ Where, Bind) of
        {ok, [#{count := Total0}]} ->
            Total = to_num(Total0),
            {Page, PerPage, Offset, LastPage} = rb_util:pagination(Page0, PerPage0, Total),
            Sql = "SELECT * FROM tv_profiles WHERE " ++ Where ++ " ORDER BY id LIMIT ? OFFSET ?",
            case rb_db:query(Sql, Bind ++ [PerPage, Offset]) of
                {ok, Rows} ->
                    {ok, #{
                        data => Rows,
                        current_page => Page,
                        per_page => PerPage,
                        total => Total,
                        last_page => LastPage
                    }};
                {error, Reason} -> {error, Reason}
            end;
        {error, Reason} -> {error, Reason}
    end.

create(Data) ->
    Sql = "INSERT INTO tv_profiles (title, profile_type, days, price_usd) VALUES (?, ?, ?, ?)",
    Params = [
        rb_util:get(Data, title),
        rb_util:get(Data, profile_type),
        rb_util:get(Data, days, 1),
        rb_util:get(Data, price_usd, 0)
    ],
    case rb_db:execute(Sql, Params) of
        ok ->
            {ok, Id} = rb_db:insert_id(),
            {ok, Data#{id => Id}};
        {error, Reason} -> {error, Reason}
    end.

get_by_id(Id) ->
    case rb_db:query("SELECT * FROM tv_profiles WHERE id = ? LIMIT 1", [Id]) of
        {ok, [Row]} -> {ok, Row};
        {ok, []} -> {error, not_found};
        {error, Reason} -> {error, Reason}
    end.

update(Id, Data) ->
    Fields = [title, profile_type, days, price_usd],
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
        [] -> {ok, Data#{id => Id}};
        _ ->
            Sql = "UPDATE tv_profiles SET " ++ string:join(lists:reverse(Sets), ", ") ++ " WHERE id = ?",
            case rb_db:execute(Sql, Params ++ [Id]) of
                ok -> {ok, Data#{id => Id}};
                {error, Reason} -> {error, Reason}
            end
    end.

delete(Id) ->
    case rb_db:execute("DELETE FROM tv_profiles WHERE id = ?", [Id]) of
        ok -> ok;
        {error, Reason} -> {error, Reason}
    end.

to_num(N) when is_integer(N) -> N;
to_num(N) when is_float(N) -> trunc(N);
to_num(N) when is_binary(N) -> binary_to_integer(N);
to_num(_) -> 0.
