-module(rb_util).

-export([
    get/2,
    get/3,
    to_int/1,
    to_bin/1,
    today/0,
    add_days/2,
    iso_date/1,
    now_seconds/0,
    row_to_map/2,
    rows_to_maps/2,
    hash_password/1,
    check_password/2,
    compute_activate_status_exp/2,
    pagination/3
]).

get(Map, Key) when is_map(Map) ->
    case maps:find(Key, Map) of
        {ok, V} -> V;
        error ->
            case maps:find(to_bin(Key), Map) of
                {ok, V2} -> V2;
                error ->
                    case maps:find(to_atom(Key), Map) of
                        {ok, V3} -> V3;
                        error -> undefined
                    end
            end
    end;
get(List, Key) when is_list(List) ->
    proplists:get_value(Key, List, undefined).

get(Map, Key, Default) ->
    case get(Map, Key) of
        undefined -> Default;
        null -> Default;
        V -> V
    end.

to_int(undefined) -> undefined;
to_int(null) -> undefined;
to_int(I) when is_integer(I) -> I;
to_int(B) when is_binary(B) ->
    try binary_to_integer(B) catch _:_ -> undefined end;
to_int(L) when is_list(L) ->
    try list_to_integer(L) catch _:_ -> undefined end;
to_int(_) -> undefined.

to_bin(undefined) -> <<>>;
to_bin(null) -> <<>>;
to_bin(B) when is_binary(B) -> B;
to_bin(A) when is_atom(A) -> atom_to_binary(A, utf8);
to_bin(I) when is_integer(I) -> integer_to_binary(I);
to_bin(L) when is_list(L) -> list_to_binary(L);
to_bin(Other) -> iolist_to_binary(io_lib:format("~p", [Other])).

to_atom(A) when is_atom(A) -> A;
to_atom(B) when is_binary(B) -> binary_to_atom(B, utf8);
to_atom(L) when is_list(L) -> list_to_atom(L).

today() ->
    {Y, M, D} = date(),
    lists:flatten(io_lib:format("~4..0B-~2..0B-~2..0B", [Y, M, D])).

add_days(DateBin, Days) when is_binary(DateBin) ->
    add_days(binary_to_list(DateBin), Days);
add_days(DateStr, Days) when is_list(DateStr) ->
    case parse_date(DateStr) of
        {ok, Date} ->
            Greg = calendar:date_to_gregorian_days(Date) + Days,
            iso_date(calendar:gregorian_days_to_date(Greg));
        error ->
            %% fallback: today + Days
            Greg = calendar:date_to_gregorian_days(date()) + Days,
            iso_date(calendar:gregorian_days_to_date(Greg))
    end;
add_days(_, Days) when is_integer(Days) ->
    Greg = calendar:date_to_gregorian_days(date()) + Days,
    iso_date(calendar:gregorian_days_to_date(Greg)).

iso_date({Y, M, D}) ->
    list_to_binary(lists:flatten(io_lib:format("~4..0B-~2..0B-~2..0B", [Y, M, D]))).

parse_date([Y1,Y2,Y3,Y4, $-, M1,M2, $-, D1,D2 | _]) ->
    try
        Y = list_to_integer([Y1,Y2,Y3,Y4]),
        M = list_to_integer([M1,M2]),
        D = list_to_integer([D1,D2]),
        {ok, {Y, M, D}}
    catch _:_ -> error
    end;
parse_date(_) -> error.

now_seconds() ->
    erlang:system_time(second).

row_to_map(Columns, Row) when is_list(Columns), is_list(Row) ->
    maps:from_list(lists:zip(Columns, Row));
row_to_map(Columns, Row) when is_list(Columns), is_tuple(Row) ->
    maps:from_list(lists:zip(Columns, tuple_to_list(Row))).

rows_to_maps(Columns, Rows) ->
    [row_to_map(Columns, R) || R <- Rows].

%% Same bcryptjs hashes as the Node realbackend (works on Windows; no NIF).
hash_password(Password) ->
    case bcrypt_cli(["hash", b64(to_bin(Password)), "10"]) of
        {ok, Hash} when Hash =/= <<>> -> Hash;
        {ok, _} -> error(bcrypt_empty_hash);
        {error, Reason} -> error({bcrypt_hash_failed, Reason})
    end.

check_password(Password, Hash0) ->
    case bcrypt_cli(["check", b64(to_bin(Password)), b64(to_bin(Hash0))]) of
        {ok, <<"true">>} -> true;
        _ -> false
    end.

b64(Bin) when is_binary(Bin) ->
    base64:encode(Bin);
b64(List) when is_list(List) ->
    base64:encode(list_to_binary(List)).

bcrypt_cli(Args) ->
    Node = case os:find_executable("node") of
        false -> error(node_not_found);
        Path -> Path
    end,
    Script = bcrypt_script(),
    Port = open_port({spawn_executable, Node}, [
        {args, [Script | Args]},
        binary,
        exit_status,
        stderr_to_stdout,
        hide
    ]),
    collect_port(Port, <<>>).

bcrypt_script() ->
    case code:priv_dir(realbackend) of
        {error, _} ->
            filename:join([filename:dirname(code:which(?MODULE)), "..", "priv", "bcrypt_cli.js"]);
        Dir ->
            filename:join(Dir, "bcrypt_cli.js")
    end.

collect_port(Port, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect_port(Port, <<Acc/binary, Data/binary>>);
        {Port, {exit_status, 0}} ->
            {ok, trim_bin(Acc)};
        {Port, {exit_status, Code}} ->
            {error, {exit, Code, trim_bin(Acc)}}
    after 30000 ->
        catch port_close(Port),
        {error, timeout}
    end.

trim_bin(Bin) ->
    S = binary_to_list(Bin),
    list_to_binary(string:trim(S)).

compute_activate_status_exp(<<"new">>, _) -> <<"new">>;
compute_activate_status_exp("new", _) -> <<"new">>;
compute_activate_status_exp(<<"pending">>, _) -> <<"pending">>;
compute_activate_status_exp("pending", _) -> <<"pending">>;
compute_activate_status_exp(Status, ExpiredDate) ->
    Today = today(),
    Exp = to_bin(ExpiredDate),
    case {Status, Exp < list_to_binary(Today)} of
        {_, true} -> <<"expired">>;
        {<<"cancel">>, _} -> <<"cancel">>;
        {"cancel", _} -> <<"cancel">>;
        _ -> <<"active">>
    end.

pagination(Page0, PerPage0, Total) ->
    Page = max(1, to_int_default(Page0, 1)),
    PerPage = max(1, to_int_default(PerPage0, 10)),
    LastPage = case Total of
        0 -> 1;
        _ -> trunc(math:ceil(Total / PerPage))
    end,
    Offset = (Page - 1) * PerPage,
    {Page, PerPage, Offset, LastPage}.

to_int_default(V, Default) ->
    case to_int(V) of
        undefined -> Default;
        I -> I
    end.
