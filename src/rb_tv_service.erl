-module(rb_tv_service).

-export([
    get_customers/1,
    get_pending_customers/1,
    get_profiles_for_activation/0,
    create_customer/2,
    get_customer_by_id/1,
    update_customer/1,
    activate_customer/1,
    delete_customer/1,
    activate_or_cancel/1
]).

get_customers(Params) ->
    list_customers(Params, false).

get_pending_customers(Params) ->
    list_customers(Params, true).

list_customers(Params, PendingOnly) ->
    Page0 = rb_util:get(Params, page, 1),
    PerPage0 = rb_util:get(Params, page_size, rb_util:get(Params, per_page, 10)),
    Q = rb_util:get(Params, q),
    WhereParts = case PendingOnly of
        true -> ["tv.activate_status = 'pending'"];
        false -> ["1=1"]
    end,
    {WhereSql, Bind} = case Q of
        undefined -> {string:join(WhereParts, " AND "), []};
        null -> {string:join(WhereParts, " AND "), []};
        <<>> -> {string:join(WhereParts, " AND "), []};
        _ ->
            Like = <<"%", (rb_util:to_bin(Q))/binary, "%">>,
            {string:join(WhereParts ++ ["(tv.first_name LIKE ? OR tv.last_name LIKE ?)"], " AND "),
             [Like, Like]}
    end,
    CountSql = "SELECT COUNT(*) AS count FROM tv LEFT JOIN users ON tv.activated_by_id = users.id WHERE " ++ WhereSql,
    case rb_db:query(CountSql, Bind) of
        {ok, [#{count := Total0}]} ->
            Total = to_num(Total0),
            {Page, PerPage, Offset, LastPage} = rb_util:pagination(Page0, PerPage0, Total),
            DataSql =
                "SELECT tv.*, users.name AS activator_name, users.last_name AS activator_last_name "
                "FROM tv LEFT JOIN users ON tv.activated_by_id = users.id WHERE " ++ WhereSql ++
                " ORDER BY tv.id DESC LIMIT ? OFFSET ?",
            case rb_db:query(DataSql, Bind ++ [PerPage, Offset]) of
                {ok, Rows} ->
                    {ok, #{
                        data => [enrich_tv(R) || R <- Rows],
                        current_page => Page,
                        per_page => PerPage,
                        total => Total,
                        last_page => LastPage
                    }};
                {error, Reason} -> {error, Reason}
            end;
        {error, Reason} -> {error, Reason}
    end.

enrich_tv(Tv) ->
    Status = maps:get(activate_status, Tv, undefined),
    Expired = maps:get(expired_date, Tv, undefined),
    Activator = case maps:get(activator_name, Tv, undefined) of
        undefined -> null;
        null -> null;
        Name ->
            #{
                name => Name,
                last_name => maps:get(activator_last_name, Tv, null),
                branch => null
            }
    end,
    Tv#{
        activate_status_exp => rb_util:compute_activate_status_exp(Status, Expired),
        activated_by => Activator
    }.

get_profiles_for_activation() ->
    case rb_db:query("SELECT id, title, days, price_usd FROM tv_profiles") of
        {ok, Profiles} -> {ok, #{profiles => Profiles, user_infos => #{}}};
        {error, Reason} -> {error, Reason}
    end.

create_customer(Data, UserId) ->
    ProfileId = rb_util:get(Data, profile_id),
    case rb_db:query("SELECT * FROM tv_profiles WHERE id = ? LIMIT 1", [ProfileId]) of
        {ok, []} -> {error, <<"Profile not found">>};
        {ok, [Profile]} ->
            Days = to_num(maps:get(days, Profile, 0)),
            ExpiredDate = rb_util:add_days(rb_util:today(), Days),
            Hash = rb_util:hash_password(rb_util:get(Data, password)),
            Sql =
                "INSERT INTO tv (first_name, last_name, username, password, phone_number, profile_id, "
                "expired_date, mac_address, device_number, status, activated_by_id, activate_status, activated_date) "
                "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, 'active', ?)",
            Params = [
                rb_util:get(Data, first_name),
                rb_util:get(Data, last_name),
                rb_util:get(Data, username),
                Hash,
                rb_util:get(Data, phone_number),
                ProfileId,
                ExpiredDate,
                rb_util:get(Data, mac_address, null),
                rb_util:get(Data, device_number, null),
                UserId,
                list_to_binary(rb_util:today())
            ],
            case rb_db:execute(Sql, Params) of
                ok ->
                    {ok, Id} = rb_db:insert_id(),
                    {ok, #{
                        id => Id,
                        first_name => rb_util:get(Data, first_name),
                        last_name => rb_util:get(Data, last_name),
                        username => rb_util:get(Data, username),
                        phone_number => rb_util:get(Data, phone_number),
                        profile_id => ProfileId,
                        expired_date => ExpiredDate,
                        status => 1,
                        activated_by_id => UserId,
                        activate_status => <<"active">>,
                        activated_date => list_to_binary(rb_util:today())
                    }};
                {error, Reason} -> {error, Reason}
            end;
        {error, Reason} -> {error, Reason}
    end.

get_customer_by_id(Id) ->
    case rb_db:query("SELECT * FROM tv WHERE id = ? LIMIT 1", [Id]) of
        {ok, []} -> {error, <<"Customer not found">>};
        {ok, [Tv]} ->
            {ok, Profiles} = rb_db:query("SELECT id, title FROM tv_profiles"),
            {ok, #{tv => Tv, profiles => Profiles, user_infos => #{}}};
        {error, Reason} -> {error, Reason}
    end.

update_customer(Data) ->
    Id = rb_util:get(Data, id),
    case rb_db:query("SELECT * FROM tv WHERE id = ? LIMIT 1", [Id]) of
        {ok, []} -> {error, <<"Not found">>};
        {ok, [_]} ->
            Fields = [
                first_name, last_name, username, phone_number, profile_id,
                mac_address, device_number, status, activate_status, expired_date
            ],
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
            {Sets2, Params2} = case rb_util:get(Data, password) of
                undefined -> {Sets, Params};
                null -> {Sets, Params};
                <<>> -> {Sets, Params};
                Password ->
                    Hash = rb_util:hash_password(Password),
                    {["password = ?" | Sets], Params ++ [Hash]}
            end,
            case Sets2 of
                [] -> {ok, #{id => Id}};
                _ ->
                    Sql = "UPDATE tv SET " ++ string:join(lists:reverse(Sets2), ", ") ++ " WHERE id = ?",
                    case rb_db:execute(Sql, Params2 ++ [Id]) of
                        ok -> {ok, Data#{id => Id}};
                        {error, Reason} -> {error, Reason}
                    end
            end;
        {error, Reason} -> {error, Reason}
    end.

activate_customer(Data) ->
    Id = rb_util:get(Data, id),
    ProfileId = rb_util:get(Data, profile_id),
    case rb_db:query("SELECT * FROM tv WHERE id = ? LIMIT 1", [Id]) of
        {ok, []} -> {error, <<"Not found">>};
        {ok, [Customer]} ->
            case rb_db:query("SELECT * FROM tv_profiles WHERE id = ? LIMIT 1", [ProfileId]) of
                {ok, []} -> {error, <<"Profile not found">>};
                {ok, [Profile]} ->
                    Days = to_num(maps:get(days, Profile, 0)),
                    Base = maps:get(expired_date, Customer),
                    NewExpiry = rb_util:add_days(Base, Days),
                    Sql = "UPDATE tv SET profile_id = ?, activate_status = 'active', activated_date = ?, "
                          "expired_date = ?, status = 1 WHERE id = ?",
                    case rb_db:execute(Sql, [ProfileId, list_to_binary(rb_util:today()), NewExpiry, Id]) of
                        ok -> {ok, #{id => Id, activate_status => <<"active">>}};
                        {error, Reason} -> {error, Reason}
                    end;
                {error, Reason} -> {error, Reason}
            end;
        {error, Reason} -> {error, Reason}
    end.

delete_customer(Id) ->
    case rb_db:execute("DELETE FROM tv WHERE id = ?", [Id]) of
        ok -> ok;
        {error, Reason} -> {error, Reason}
    end.

activate_or_cancel(Data) ->
    Id = rb_util:get(Data, id),
    Status = rb_util:to_bin(rb_util:get(Data, status)),
    case rb_db:query("SELECT * FROM tv WHERE id = ? LIMIT 1", [Id]) of
        {ok, []} -> {error, <<"Not found">>};
        {ok, [Customer]} ->
            case Status of
                <<"active">> ->
                    ProfileId = maps:get(profile_id, Customer),
                    Days = case rb_db:query("SELECT days FROM tv_profiles WHERE id = ? LIMIT 1", [ProfileId]) of
                        {ok, [#{days := D}]} -> to_num(D);
                        _ -> 0
                    end,
                    NewExpiry = rb_util:add_days(maps:get(expired_date, Customer), Days),
                    Sql = "UPDATE tv SET activate_status = 'active', expired_date = ?, status = 1 WHERE id = ?",
                    case rb_db:execute(Sql, [NewExpiry, Id]) of
                        ok -> {ok, #{id => Id, activate_status => Status}};
                        {error, Reason} -> {error, Reason}
                    end;
                _ ->
                    case rb_db:execute("UPDATE tv SET activate_status = ? WHERE id = ?", [Status, Id]) of
                        ok -> {ok, #{id => Id, activate_status => Status}};
                        {error, Reason} -> {error, Reason}
                    end
            end;
        {error, Reason} -> {error, Reason}
    end.

to_num(N) when is_integer(N) -> N;
to_num(N) when is_float(N) -> trunc(N);
to_num(N) when is_binary(N) -> binary_to_integer(N);
to_num(_) -> 0.
