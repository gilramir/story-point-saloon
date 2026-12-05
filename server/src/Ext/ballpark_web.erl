%% The web server: cowboy, serving the page (BALLPARK_WEB's index.html and
%% main.js) and a WebSocket per open page at /ws.
%%
%% This is all the Erlang the server has. The handler is the WebSocket's
%% process: it hands the page's first message to `Ballpark.Server.Socket.hello',
%% which makes or finds the room, and every later one to `received'. The room
%% sends this process the text to pass on to the page, already encoded.
-module(ballpark_web).

-behaviour(cowboy_websocket).

-export([listen/2, code/2, replaced/3]).
-export([init/2, websocket_init/1, websocket_handle/2, websocket_info/2]).

-define(SOCKET, 'app@Ballpark@Server@Socket').
%% How often the server pings each page, so that a proxy in between does not
%% close a connection that is quiet while the team talks.
-define(PING, 30000).

%% `Ballpark.Server.Web.listen': raises if the port cannot be had. A listener
%% left from an earlier start of the application is stopped first.
listen(Succeed, _Fail) ->
    {ok, _} = application:ensure_all_started(cowboy),
    Port = list_to_integer(os:getenv("BALLPARK_PORT", "8080")),
    Web = os:getenv("BALLPARK_WEB", "web/out"),
    Dispatch = cowboy_router:compile([{'_', [
        {"/ws", ?MODULE, []},
        {"/", cowboy_static, {file, filename:join(Web, "index.html")}},
        {"/[...]", cowboy_static, {dir, Web}}
    ]}]),
    _ = cowboy:stop_listener(ballpark_http),
    {ok, _} = cowboy:start_clear(ballpark_http, [{port, Port}], #{env => #{dispatch => Dispatch}}),
    logger:notice("Story Point Saloon is on http://localhost:~b/", [Port]),
    Succeed(#{}).

%% `Ballpark.Server.Room.replaced': tell a WebSocket's process that its member
%% has joined from another connection, which closes this one.
replaced({pid, Pid}, Succeed, _Fail) ->
    Pid ! replaced,
    Succeed(#{}).

%% `Ballpark.Server.Socket.newCode': six characters, from an alphabet without
%% the ones people misread (0 and O, 1, I and L).
code(Succeed, _Fail) ->
    Alphabet = <<"ABCDEFGHJKMNPQRSTUVWXYZ23456789">>,
    Size = byte_size(Alphabet),
    Code = << <<(binary:at(Alphabet, B rem Size))>> || <<B>> <= crypto:strong_rand_bytes(6) >>,
    Succeed(Code).

init(Req, _Opts) ->
    {cowboy_websocket, Req, #{}, #{idle_timeout => 3 * ?PING}}.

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
