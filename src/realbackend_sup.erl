-module(realbackend_sup).
-behaviour(supervisor).

-export([start_link/0]).
-export([init/1]).

start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    Flags = #{strategy => one_for_one, intensity => 10, period => 60},
    Children = [
        #{id => rb_db,
          start => {rb_db, start_link, []},
          restart => permanent,
          shutdown => 5000,
          type => worker,
          modules => [rb_db]},
        #{id => rb_ws_hub,
          start => {rb_ws_hub, start_link, []},
          restart => permanent,
          shutdown => 5000,
          type => worker,
          modules => [rb_ws_hub]},
        #{id => rb_ffmpeg_manager,
          start => {rb_ffmpeg_manager, start_link, []},
          restart => permanent,
          shutdown => 5000,
          type => worker,
          modules => [rb_ffmpeg_manager]}
    ],
    {ok, {Flags, Children}}.
