-module(rb_config).

-export([
    get/1,
    get/2,
    port/0,
    jwt_secret/0,
    jwt_ttl/0,
    hls_base_path/0,
    ffmpeg_binary/0,
    hls_time/0,
    hls_list_size/0,
    mysql_opts/0
]).

get(Key) ->
    get(Key, undefined).

get(Key, Default) ->
    application:get_env(realbackend, Key, Default).

port() ->
    get(port, 3000).

jwt_secret() ->
    get(jwt_secret, <<"your-secret-key">>).

jwt_ttl() ->
    get(jwt_ttl_seconds, 86400).

hls_base_path() ->
    get(hls_base_path, "/var/www/stream/channels").

ffmpeg_binary() ->
    get(ffmpeg_binary, "/usr/bin/ffmpeg").

hls_time() ->
    get(hls_time, 4).

hls_list_size() ->
    get(hls_list_size, 6).

mysql_opts() ->
    Opts = get(mysql, []),
    [
        {host, proplists:get_value(host, Opts, "localhost")},
        {port, proplists:get_value(port, Opts, 3306)},
        {user, proplists:get_value(user, Opts, "root")},
        {password, proplists:get_value(password, Opts, "")},
        {database, proplists:get_value(database, Opts, "iptv_erlang")}
    ].
