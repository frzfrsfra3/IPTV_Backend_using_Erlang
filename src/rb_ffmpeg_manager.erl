-module(rb_ffmpeg_manager).
-behaviour(gen_server).

-export([start_link/0, start_stream/1, stop_stream/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-define(SERVER, ?MODULE).

start_link() ->
    gen_server:start_link({local, ?SERVER}, ?MODULE, [], []).

start_stream(Stream) ->
    gen_server:call(?SERVER, {start_stream, Stream}, 15000).

stop_stream(Stream) ->
    gen_server:call(?SERVER, {stop_stream, Stream}, 10000).

init([]) ->
    {ok, #{procs => #{}}}.

handle_call({start_stream, Stream}, _From, #{procs := Procs} = State) ->
    Id = maps:get(id, Stream),
    Slug = rb_util:to_bin(maps:get(slug, Stream)),
    Source = rb_util:to_bin(maps:get(source_url, Stream)),
    Base = rb_config:hls_base_path(),
    OutDir = filename:join(Base, binary_to_list(Slug)),
    ok = filelib:ensure_dir(filename:join(OutDir, "dummy")),
    clean_dir(OutDir),
    Playlist = filename:join(OutDir, "index.m3u8"),
    Segment = filename:join(OutDir, "index%d.ts"),
    Binary = rb_config:ffmpeg_binary(),
    Args = [
        "-hide_banner", "-loglevel", "warning",
        "-user_agent", "VLC/3.0.18",
        "-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "10",
        "-i", binary_to_list(Source),
        "-c", "copy",
        "-f", "hls",
        "-hls_time", integer_to_list(rb_config:hls_time()),
        "-hls_list_size", integer_to_list(rb_config:hls_list_size()),
        "-hls_flags", "delete_segments+append_list+omit_endlist",
        "-hls_segment_type", "mpegts",
        "-hls_segment_filename", Segment,
        Playlist
    ],
    PortOpts = [stream, exit_status, use_stdio, stderr_to_stdout, {args, Args}],
    try
        Port = open_port({spawn_executable, Binary}, PortOpts),
        OsPid = case erlang:port_info(Port, os_pid) of
            {os_pid, P} -> P;
            _ -> 0
        end,
        %% mimic Node delay before considering started
        timer:sleep(2000),
        NewProcs = Procs#{Id => #{port => Port, pid => OsPid, slug => Slug}},
        {reply, {ok, OsPid}, State#{procs := NewProcs}}
    catch
        _:Reason ->
            {reply, {error, Reason}, State}
    end;

handle_call({stop_stream, Stream}, _From, #{procs := Procs} = State) ->
    Id = maps:get(id, Stream),
    Slug = rb_util:to_bin(maps:get(slug, Stream, <<>>)),
    NewProcs = case maps:find(Id, Procs) of
        {ok, #{port := Port, pid := OsPid}} ->
            catch port_close(Port),
            kill_os_pid(OsPid),
            maps:remove(Id, Procs);
        error ->
            case maps:get(pid, Stream, undefined) of
                undefined -> ok;
                null -> ok;
                Pid when is_integer(Pid) -> kill_os_pid(Pid);
                _ -> ok
            end,
            Procs
    end,
    Base = rb_config:hls_base_path(),
    case Slug of
        <<>> -> ok;
        _ -> clean_dir(filename:join(Base, binary_to_list(Slug)))
    end,
    {reply, ok, State#{procs := NewProcs}};

handle_call(_Req, _From, State) ->
    {reply, {error, unknown}, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info({Port, {data, _Data}}, State) when is_port(Port) ->
    {noreply, State};
handle_info({Port, {exit_status, _Code}}, #{procs := Procs} = State) when is_port(Port) ->
    NewProcs = maps:filter(
        fun(_Id, #{port := P}) -> P =/= Port; (_, _) -> true end,
        Procs
    ),
    {noreply, State#{procs := NewProcs}};
handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, #{procs := Procs}) ->
    maps:foreach(fun(_Id, #{port := Port, pid := Pid}) ->
        catch port_close(Port),
        kill_os_pid(Pid)
    end, Procs),
    ok;
terminate(_Reason, _) ->
    ok.

code_change(_Old, State, _Extra) ->
    {ok, State}.

clean_dir(Dir) ->
    case file:list_dir(Dir) of
        {ok, Files} ->
            lists:foreach(fun(F) ->
                file:delete(filename:join(Dir, F))
            end, Files);
        _ -> ok
    end.

kill_os_pid(0) -> ok;
kill_os_pid(Pid) when is_integer(Pid) ->
    Cmd = case os:type() of
        {win32, _} -> "taskkill /PID " ++ integer_to_list(Pid) ++ " /T /F";
        _ -> "kill -TERM " ++ integer_to_list(Pid)
    end,
    os:cmd(Cmd),
    ok;
kill_os_pid(_) -> ok.
