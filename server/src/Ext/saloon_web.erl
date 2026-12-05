%% The web server: cowboy, serving the page (SALOON_WEB's index.html and
%% main.js) and a WebSocket per open page at /ws.
%%
%% This is all the Erlang the server has. The handler is the WebSocket's
%% process: it hands the page's first message to `Saloon.Server.Socket.hello',
%% which makes or finds the room, and every later one to `received'. The room
%% sends this process the text to pass on to the page, already encoded.
-module(saloon_web).

-behaviour(cowboy_websocket).

-export([listen/2, code/2, replaced/3, setting/4, record/3]).
-export([execute/2]).
-export([init/2, websocket_init/1, websocket_handle/2, websocket_info/2]).

-define(SOCKET, 'app@Saloon@Server@Socket').
%% How often the server pings each page, so that a proxy in between does not
%% close a connection that is quiet while the team talks.
-define(PING, 30000).

%% `Saloon.Server.Web.listen': raises if the port cannot be had. A listener
%% left from an earlier start of the application is stopped first.
%%
%% SALOON_ADDRESS is the address to listen on, all of the machine's by
%% default; 127.0.0.1 when a proxy on the same machine is the way in.
%% SALOON_MAX_CONNECTIONS (2000) is how many connections are served at once;
%% more wait to be accepted. SALOON_MAX_MESSAGE (8192) is the largest
%% message, in bytes, that a page may send; the largest a page sends is under
%% 1 KB, and a connection that sends more is closed (1009).
listen(Succeed, _Fail) ->
    {ok, _} = application:ensure_all_started(cowboy),
    Port = list_to_integer(os:getenv("SALOON_PORT", "8080")),
    {ok, Address} = inet:parse_address(os:getenv("SALOON_ADDRESS", "0.0.0.0")),
    Web = os:getenv("SALOON_WEB", "web/out"),
    Dispatch = cowboy_router:compile([{'_', [
        {"/ws", ?MODULE, []},
        {"/", cowboy_static, {file, filename:join(Web, "index.html")}},
        {"/[...]", cowboy_static, {dir, Web}}
    ]}]),
    _ = cowboy:stop_listener(saloon_http),
    Transport = #{
        socket_opts => [{port, Port}, {ip, Address}],
        max_connections => number("SALOON_MAX_CONNECTIONS", 2000)
    },
    {ok, _} = cowboy:start_clear(saloon_http, Transport, #{
        env => #{dispatch => Dispatch},
        middlewares => [cowboy_router, ?MODULE, cowboy_handler]
    }),
    logger:notice("Story Point Saloon is on http://~s:~b/", [inet:ntoa(Address), Port]),
    Succeed(#{}).

%% A middleware between cowboy's router and its handler: every answer says
%% "no-cache", so a browser asks again for the page and its program each time
%% it loads them, and gets a new build the moment there is one. It still
%% keeps them: when nothing changed, the answer is a short 304, by the ETag.
%% Without it a browser may run a program it kept from before a rebuild.
execute(Req, Env) ->
    {ok, cowboy_req:set_resp_header(<<"cache-control">>, <<"no-cache">>, Req), Env}.

%% `Saloon.Server.Room.replaced': tell a WebSocket's process that its member
%% has joined from another connection, which closes this one.
replaced({pid, Pid}, Succeed, _Fail) ->
    Pid ! replaced,
    Succeed(#{}).

%% `Saloon.Server.Socket.newCode': six characters, from an alphabet without
%% the ones people misread (0 and O, 1, I and L).
code(Succeed, _Fail) ->
    Alphabet = <<"ABCDEFGHJKMNPQRSTUVWXYZ23456789">>,
    Size = byte_size(Alphabet),
    Code = << <<(binary:at(Alphabet, B rem Size))>> || <<B>> <= crypto:strong_rand_bytes(6) >>,
    Succeed(Code).

init(Req, _Opts) ->
    {cowboy_websocket, Req, #{}, #{
        idle_timeout => 3 * ?PING,
        max_frame_size => number("SALOON_MAX_MESSAGE", 8192)
    }}.

%% `Saloon.Server.Room.record': one line on standard output, with the time
%% in UTC first, for deploy/vps/saloon-usage to read.
record(Line, Succeed, _Fail) ->
    Now = calendar:system_time_to_rfc3339(erlang:system_time(second), [{offset, "Z"}]),
    io:put_chars(standard_io, [Now, " saloon ", Line, $\n]),
    Succeed(#{}).

%% `Saloon.Server.Socket.setting': a limit from the environment.
setting(Name, Default, Succeed, _Fail) ->
    Succeed(number(binary_to_list(Name), Default)).

%% A whole number above 0 from the environment variable, or the default.
number(Name, Default) ->
    case string:to_integer(os:getenv(Name, "")) of
        {N, ""} when N > 0 -> N;
        _ -> Default
    end.

websocket_init(State) ->
    erlang:send_after(?PING, self(), ping),
    {[], State}.

websocket_handle({text, Text}, #{room := Room, member := Member} = State) ->
    {ok, _} = geng_rt:run(?SOCKET:received({pid, Room}, Member, Text)),
    {[], State};
websocket_handle({text, Text}, State) ->
    case geng_rt:run(?SOCKET:hello({pid, self()}, Text)) of
        {ok, {ok, #{room := {pid, Room}, member := Member}}} ->
            erlang:monitor(process, Room),
            {[], State#{room => Room, member => Member}};
        {ok, {err, #{code := Code, why := Why}}} ->
            {[{close, Code, Why}], State}
    end;
websocket_handle(_Frame, State) ->
    {[], State}.

%% What the room sends is the text for the page. A room that ends closes the
%% connection; the page reconnects and joins again.
websocket_info(Text, State) when is_binary(Text) ->
    {[{text, Text}], State};
websocket_info(ping, State) ->
    erlang:send_after(?PING, self(), ping),
    {[ping], State};
websocket_info(replaced, State) ->
    {[{close, 4409, <<"joined-elsewhere">>}], State};
websocket_info({'DOWN', _, process, _, _}, State) ->
    {[{close, 1012, <<"the room restarted">>}], State};
websocket_info(_Message, State) ->
    {[], State}.
