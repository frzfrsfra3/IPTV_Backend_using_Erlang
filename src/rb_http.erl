-module(rb_http).

-export([start/0, stop/0]).

start() ->
    Dispatch = cowboy_router:compile([
        {'_', [
            {"/api/auth/login", rb_auth_handler, []},

            {"/api/tvs/index", rb_tv_handler, [index]},
            {"/api/tvs/pending", rb_tv_handler, [pending]},
            {"/api/tvs/get_profiles", rb_tv_handler, [get_profiles]},
            {"/api/tvs/create", rb_tv_handler, [create]},
            {"/api/tvs/get/:id", rb_tv_handler, [get_by_id]},
            {"/api/tvs/update", rb_tv_handler, [update]},
            {"/api/tvs/activate", rb_tv_handler, [activate]},
            {"/api/tvs/delete", rb_tv_handler, [delete]},
            {"/api/tvs/activate_or_cancel", rb_tv_handler, [activate_or_cancel]},

            {"/api/tv_profiles/index", rb_profile_handler, [index]},
            {"/api/tv_profiles/create", rb_profile_handler, [create]},
            {"/api/tv_profiles/get/:id", rb_profile_handler, [get_by_id]},
            {"/api/tv_profiles/update", rb_profile_handler, [update]},
            {"/api/tv_profiles/delete", rb_profile_handler, [delete]},

            {"/api/streams", rb_stream_handler, [collection]},
            {"/api/streams/:id", rb_stream_handler, [item]},
            {"/api/streams/:id/start", rb_stream_handler, [start]},
            {"/api/streams/:id/stop", rb_stream_handler, [stop]},

            {"/api/stream/auth", rb_hls_handler, [auth]},
            {"/api/stream-auth-check", rb_hls_handler, [check]},
            {"/api/stream-auth-check/:slug", rb_hls_handler, [check]},
            {"/api/hls-proxy/:slug/:file", rb_hls_handler, [proxy]},

            {"/socket.io", rb_ws_handler, []},
            {"/ws", rb_ws_handler, []}
        ]}
    ]),
    Port = rb_config:port(),
    {ok, _} = cowboy:start_clear(realbackend_http,
        [{port, Port}],
        #{env => #{dispatch => Dispatch},
          middlewares => [cowboy_router, cowboy_handler],
          metrics_callback => fun rb_access_log:metrics_callback/1,
          stream_handlers => [cowboy_metrics_h, cowboy_stream_h]}),
    logger:info("Backend running on port ~p", [Port]),
    ok.

stop() ->
    cowboy:stop_listener(realbackend_http).
