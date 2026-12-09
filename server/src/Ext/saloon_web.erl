%% The web server: cowboy, serving the page (SALOON_WEB's index.html and
%% main.js) and a WebSocket per open page at /ws.
%%
%% This is all the Erlang the server has. The handler is the WebSocket's
%% process: it hands the page's first message to `Saloon.Server.Socket.hello',
%% which makes or finds the room, and every later one to `received'. The room
%% sends this process the text to pass on to the page, already encoded.
-module(saloon_web).

-behaviour(cowboy_websocket).

-export([listen/2, code/2, replaced/3, setting/4, record/3, forget/3]).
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
        {"/", ?MODULE, {page, Web}},
        {"/index.html", ?MODULE, {page, Web}},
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
    case {os:getenv("SALOON_PUBLIC_URL", ""), public_url()} of
        {"", _} -> ok;
        {_, {ok, _}} -> ok;
        {Bad, none} -> logger:warning("SALOON_PUBLIC_URL is not an http or https address, and is not used: ~ts", [Bad])
    end,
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

%% `Saloon.Server.Room.forget': once the room calling it is down, its child
%% spec is deleted from the `rooms' supervisor. OTP keeps a Transient child's
%% spec after it ends normally, which would keep every room ever opened
%% (server/tla/README.md). The watcher is not linked to the room, which is
%% about to end. The supervisor may hear the room go after the watcher does,
%% so a spec still `running' is tried again a few times; a room started again
%% after a crash stays running, and is left.
forget(Code, Succeed, _Fail) ->
    Room = self(),
    spawn(fun() ->
        Ref = erlang:monitor(process, Room),
        receive {'DOWN', Ref, process, Room, _} -> ok end,
        delete_child(Code, 10)
    end),
    Succeed(#{}).

delete_child(_, 0) ->
    ok;
delete_child(Code, Tries) ->
    case erlang:whereis(rooms) of
        undefined ->
            ok;
        Sup ->
            case catch supervisor:delete_child(Sup, Code) of
                {error, running} ->
                    timer:sleep(10),
                    delete_child(Code, Tries - 1);
                _ ->
                    ok
            end
    end.

%% `Saloon.Server.Socket.newCode': six characters, from an alphabet without
%% the ones people misread (0 and O, 1, I and L).
code(Succeed, _Fail) ->
    Alphabet = <<"ABCDEFGHJKMNPQRSTUVWXYZ23456789">>,
    Size = byte_size(Alphabet),
    Code = << <<(binary:at(Alphabet, B rem Size))>> || <<B>> <= crypto:strong_rand_bytes(6) >>,
    Succeed(Code).

init(Req0, {page, Web}) ->
    {ok, Html} = file:read_file(filename:join(Web, "index.html")),
    Base = base(Req0, public_url()),
    Body = binary:replace(Html, <<"__SALOON_BASE__">>, Base, [global]),
    Req = cowboy_req:reply(200, #{<<"content-type">> => <<"text/html; charset=utf-8">>}, Body, Req0),
    {ok, Req, page};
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

%% Where the page is served, ending in "/", for the whole addresses that a
%% link's preview needs (index.html's og: tags). SALOON_PUBLIC_URL says so
%% when it is set (listen/2 warns when it is not an address); otherwise it is
%% the request's: the scheme a proxy in front
%% names in X-Forwarded-Proto, or the connection's, the Host header, and the
%% path a proxy took off, in X-Forwarded-Prefix. Each part is checked to hold
%% only what an address may, since it goes into the page: a part that does
%% not pass is left out, and with no host the addresses stay relative.
base(_Req, {ok, Public}) ->
    slashed(list_to_binary(Public));
base(Req, none) ->
    Scheme = case cowboy_req:header(<<"x-forwarded-proto">>, Req) of
        <<"https">> -> <<"https">>;
        <<"http">> -> <<"http">>;
        _ -> cowboy_req:scheme(Req)
    end,
    Host = cowboy_req:header(<<"host">>, Req, <<>>),
    Prefix = cowboy_req:header(<<"x-forwarded-prefix">>, Req, <<>>),
    case {safe(Host, "^[A-Za-z0-9.:\\[\\]-]+$"), safe(Prefix, "^(/[A-Za-z0-9._~-]+)*/?$")} of
        {true, PrefixOk} ->
            Path = case PrefixOk of true -> Prefix; false -> <<>> end,
            slashed(<<Scheme/binary, "://", Host/binary, Path/binary>>);
        {false, _} ->
            <<>>
    end.

safe(Text, Pattern) ->
    re:run(Text, Pattern) =/= nomatch.

slashed(Url) ->
    case binary:last(Url) of
        $/ -> Url;
        _ -> <<Url/binary, "/">>
    end.

%% SALOON_PUBLIC_URL, if it is set and is an address the page may hold.
public_url() ->
    Public = os:getenv("SALOON_PUBLIC_URL", ""),
    case re:run(Public, "^https?://[A-Za-z0-9.:\\[\\]-]+(/[A-Za-z0-9._~/-]*)?$") of
        {match, _} -> {ok, Public};
        nomatch -> none
    end.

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
