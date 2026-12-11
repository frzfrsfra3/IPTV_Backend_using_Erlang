-module(rb_seed).

-export([run/0, run/1, run/2]).

%% Seed iptv_erlang with Erlang-branded demo data.
%%   rebar3 compile
%%   escript scripts/seed.escript --count=5000 --fresh
%% Or from shell:
%%   rb_seed:run(5000, true).

-define(PASSWORD_HASH,
    <<"$2y$10$R/eiaD2fn.pQ/7SRn7UoBe/4FqA9TYc9AFoJrPJzE0PpH4WK.ZgNe">>). %% "password"

run() ->
    run(5000, false).

run(Count) when is_integer(Count) ->
    run(Count, false).

run(Count, Fresh) when is_integer(Count), is_boolean(Fresh) ->
    ok = ensure_mysql_app(),
    Opts = rb_config:mysql_opts(),
    Db = proplists:get_value(database, Opts, "iptv_erlang"),
    ConnOpts = lists:keydelete(database, 1, Opts),
    {ok, Conn} = mysql:start_link(ConnOpts),
    ok = q(Conn, "CREATE DATABASE IF NOT EXISTS `" ++ Db ++
                 "` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"),
    ok = q(Conn, "USE `" ++ Db ++ "`"),
    ensure_tables(Conn),
    case Fresh of
        true ->
            ok = q(Conn, "SET FOREIGN_KEY_CHECKS=0"),
            lists:foreach(fun(T) -> ok = q(Conn, "TRUNCATE TABLE `" ++ T ++ "`") end,
                          ["streams", "tv", "tv_profiles", "users"]),
            ok = q(Conn, "SET FOREIGN_KEY_CHECKS=1"),
            io:format("Truncated tables (--fresh).~n");
        false ->
            ok
    end,
    seed_admin(Conn),
    ProfileIds = seed_profiles(Conn),
    AdminId = fetch_admin_id(Conn),
    seed_stream(Conn, AdminId, ProfileIds),
    io:format("Seeding ~p Erlang TV users...~n", [Count]),
    seed_tvs(Conn, Count, AdminId, ProfileIds),
    {ok, _, [[N]]} = mysql:query(Conn, "SELECT COUNT(*) FROM tv"),
    io:format("Done. Database=~s~n", [Db]),
    io:format("Admin login: erlang-admin@iptv.local / password~n"),
    io:format("TV sample: erlang_user_0001 / password~n"),
    io:format("TV rows: ~p~n", [N]),
    catch mysql:stop(Conn),
    ok.

ensure_mysql_app() ->
    case application:ensure_all_started(mysql) of
        {ok, _} -> ok;
        {error, {already_started, _}} -> ok;
        Other -> error({mysql_app_failed, Other})
    end.

q(Conn, Sql) ->
    case mysql:query(Conn, Sql) of
        ok -> ok;
        {ok, _, _} -> ok;
        {ok, _, _, _} -> ok;
        {error, Reason} -> error({mysql_query_failed, Sql, Reason})
    end.

q(Conn, Sql, Params) ->
    case mysql:query(Conn, Sql, Params) of
        ok -> ok;
        {ok, _, _} -> ok;
        {ok, _, _, _} -> ok;
        {error, Reason} -> error({mysql_query_failed, Sql, Reason})
    end.

ensure_tables(Conn) ->
    Statements = [
"CREATE TABLE IF NOT EXISTS users (
  id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  name VARCHAR(255) NOT NULL,
  last_name VARCHAR(255) NULL,
  email VARCHAR(255) NOT NULL UNIQUE,
  password VARCHAR(255) NOT NULL,
  created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
)",
"CREATE TABLE IF NOT EXISTS tv_profiles (
  id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  title VARCHAR(255) NULL,
  profile_type VARCHAR(255) NULL,
  days INT UNSIGNED NOT NULL DEFAULT 1,
  price_usd DECIMAL(10,2) NOT NULL DEFAULT 0,
  created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
)",
"CREATE TABLE IF NOT EXISTS tv (
  id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  first_name VARCHAR(255) NULL,
  last_name VARCHAR(255) NULL,
  username VARCHAR(255) NULL UNIQUE,
  password VARCHAR(255) NULL,
  phone_number VARCHAR(255) NULL,
  profile_id INT UNSIGNED NULL,
  expired_date DATE NULL,
  mac_address VARCHAR(255) NULL,
  device_number VARCHAR(255) NULL,
  status TINYINT(1) NOT NULL DEFAULT 1,
  activate_status VARCHAR(64) NOT NULL DEFAULT 'pending',
  activated_date DATE NULL,
  last_activation_data TEXT NULL,
  stream_token VARCHAR(64) NULL UNIQUE,
  activated_by_id INT UNSIGNED NULL,
  created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
)",
"CREATE TABLE IF NOT EXISTS streams (
  id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  title VARCHAR(255) NULL,
  slug VARCHAR(255) NULL UNIQUE,
  profile_id INT UNSIGNED NULL,
  source_url TEXT NULL,
  source_type VARCHAR(64) NOT NULL DEFAULT 'hls',
  status VARCHAR(64) NOT NULL DEFAULT 'inactive',
  created_by INT UNSIGNED NULL,
  pid INT NULL,
  created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
)"
    ],
    lists:foreach(fun(S) -> ok = q(Conn, S) end, Statements).

seed_admin(Conn) ->
    ok = q(Conn,
        "INSERT INTO users (name, last_name, email, password)
         VALUES (?, ?, ?, ?)
         ON DUPLICATE KEY UPDATE name=VALUES(name), password=VALUES(password)",
        [<<"Erlang">>, <<"Admin">>, <<"erlang-admin@iptv.local">>, ?PASSWORD_HASH]).

fetch_admin_id(Conn) ->
    {ok, _, Rows} = mysql:query(Conn,
        "SELECT id FROM users WHERE email=?", [<<"erlang-admin@iptv.local">>]),
    [[Id]] = Rows,
    Id.

seed_profiles(Conn) ->
    {ok, _, [[N]]} = mysql:query(Conn, "SELECT COUNT(*) FROM tv_profiles"),
    case N of
        0 ->
            Profiles = [
                {<<"Erlang Basic">>, <<"erlang_basic">>, 30, 4.99},
                {<<"Erlang Standard">>, <<"erlang_standard">>, 30, 9.99},
                {<<"Erlang Premium">>, <<"erlang_premium">>, 60, 19.99},
                {<<"Erlang Ultra">>, <<"erlang_ultra">>, 90, 29.99}
            ],
            lists:foreach(fun({Title, Type, Days, Price}) ->
                ok = q(Conn,
                    "INSERT INTO tv_profiles (title, profile_type, days, price_usd) VALUES (?, ?, ?, ?)",
                    [Title, Type, Days, Price])
            end, Profiles);
        _ ->
            ok
    end,
    {ok, _, Rows} = mysql:query(Conn, "SELECT id FROM tv_profiles ORDER BY id"),
    [Id || [Id] <- Rows].

seed_stream(Conn, AdminId, ProfileIds) ->
    ProfileId = case ProfileIds of
        [P | _] -> P;
        [] -> null
    end,
    ok = q(Conn,
        "INSERT INTO streams (title, slug, profile_id, source_url, source_type, status, created_by)
         VALUES (?, ?, ?, ?, ?, ?, ?)
         ON DUPLICATE KEY UPDATE title=VALUES(title)",
        [<<"Erlang Demo Channel">>, <<"erlang-demo">>, ProfileId,
         <<"https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8">>,
         <<"hls">>, <<"inactive">>, AdminId]).

seed_tvs(Conn, Count, AdminId, ProfileIds) ->
    Today = list_to_binary(rb_util:today()),
    Expired = rb_util:add_days(rb_util:today(), 90),
    StatusPool = [<<"active">>, <<"active">>, <<"active">>, <<"pending">>, <<"cancel">>],
    seed_tvs_loop(Conn, 1, Count, AdminId, ProfileIds, Today, Expired, StatusPool, []).

seed_tvs_loop(Conn, I, Count, _AdminId, _ProfileIds, _Today, _Expired, _StatusPool, Acc)
  when I > Count ->
    flush_tv_batch(Conn, lists:reverse(Acc)),
    ok;
seed_tvs_loop(Conn, I, Count, AdminId, ProfileIds, Today, Expired, StatusPool, Acc) ->
    Num = pad4(I),
    Username = list_to_binary("erlang_user_" ++ Num),
    First = list_to_binary("Erlang" ++ Num),
    Phone = list_to_binary("+1000" ++ pad7(I)),
    Device = list_to_binary("ERL-DEV-" ++ Num),
    Mac = iolist_to_binary(io_lib:format(
        "ER:~2.16.0B:~2.16.0B:~2.16.0B:~2.16.0B:~2.16.0B",
        [(I bsr 16) band 255, (I bsr 8) band 255, I band 255, (I * 3) band 255, (I * 7) band 255])),
    ProfileId = lists:nth(((I - 1) rem length(ProfileIds)) + 1, ProfileIds),
    Activate = lists:nth(((I - 1) rem length(StatusPool)) + 1, StatusPool),
    Token = <<"erl_", (hex_token())/binary>>,
    Row = {First, <<"User">>, Username, ?PASSWORD_HASH, Phone, ProfileId, Expired,
           Mac, Device, Activate, Today, Token, AdminId},
    Acc1 = [Row | Acc],
    case length(Acc1) >= 200 of
        true ->
            flush_tv_batch(Conn, lists:reverse(Acc1)),
            case I rem 1000 of
                0 -> io:format("  ... ~p/~p~n", [I, Count]);
                _ -> ok
            end,
            seed_tvs_loop(Conn, I + 1, Count, AdminId, ProfileIds, Today, Expired, StatusPool, []);
        false ->
            seed_tvs_loop(Conn, I + 1, Count, AdminId, ProfileIds, Today, Expired, StatusPool, Acc1)
    end.

flush_tv_batch(_Conn, []) ->
    ok;
flush_tv_batch(Conn, Rows) ->
    Placeholders = string:join(lists:duplicate(length(Rows), "(?,?,?,?,?,?,?,?,?,1,?,?,?,?)"), ","),
    Sql = "INSERT INTO tv
        (first_name, last_name, username, password, phone_number, profile_id, expired_date,
         mac_address, device_number, status, activate_status, activated_date, stream_token, activated_by_id)
        VALUES " ++ Placeholders ++
        " ON DUPLICATE KEY UPDATE first_name=VALUES(first_name)",
    Params = lists:append([[A, B, C, D, E, F, G, H, I, J, K, L, M] ||
                           {A, B, C, D, E, F, G, H, I, J, K, L, M} <- Rows]),
    ok = q(Conn, Sql, Params).

pad4(I) ->
    lists:flatten(io_lib:format("~4..0B", [I])).

pad7(I) ->
    lists:flatten(io_lib:format("~7..0B", [I])).

hex_token() ->
    Bin = crypto:strong_rand_bytes(6),
    iolist_to_binary([io_lib:format("~2.16.0B", [X]) || <<X>> <= Bin]).
