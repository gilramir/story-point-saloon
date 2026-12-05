# Story Point Saloon in a container: the server, on Erlang/OTP, serving the
# page and its WebSockets on port 8080.
#
# The image is made from what the build scripts make, so build first:
#
#   bin/build-image                   # bin/build-web, bin/build-server, podman build
#
# or by hand:
#
#   bin/build-web && bin/build-server
#   podman build -t story-point-saloon .
#   podman run --rm -p 8080:8080 story-point-saloon
#
# Until Geng's first release its compiler is not something an image can
# install, so this does not compile the program itself. Once it is, a build
# stage will.
#
# It runs as any user (OpenShift gives it an arbitrary one, in group 0), on
# a read-only root filesystem, and writes nothing but a crash dump to /tmp.
# The rooms live in memory: run one replica (deploy/kustomize/README.md).

# The Erlang/OTP to run on: 27 or later, as the code was compiled with 27.
# A site that mirrors its images points this at its own copy.
ARG ERLANG_IMAGE=docker.io/library/erlang:27-slim

FROM ${ERLANG_IMAGE}

LABEL org.opencontainers.image.title="Story Point Saloon" \
      org.opencontainers.image.description="Live story-point estimation for a software team, written in Geng" \
      org.opencontainers.image.source="https://github.com/gilramir/story-point-saloon" \
      org.opencontainers.image.licenses="BSD-3-Clause"

# The applications, where ERL_LIBS finds them: the server's (with Geng's
# runtime in it) and cowboy with the two libraries it uses.
COPY server/out/saloon.otp/ebin /app/lib/saloon/ebin
COPY server/_build/default/lib/cowboy/ebin /app/lib/cowboy/ebin
COPY server/_build/default/lib/cowlib/ebin /app/lib/cowlib/ebin
COPY server/_build/default/lib/ranch/ebin /app/lib/ranch/ebin
# The page: index.html, main.js, the translations, the font and its licence.
COPY web/out /app/web
# The licences of what the image distributes.
COPY LICENSE /app/licenses/story-point-saloon
COPY server/_build/default/lib/cowboy/LICENSE /app/licenses/cowboy
COPY server/_build/default/lib/cowlib/LICENSE /app/licenses/cowlib
COPY server/_build/default/lib/ranch/LICENSE /app/licenses/ranch

ENV ERL_LIBS=/app/lib \
    SALOON_WEB=/app/web \
    SALOON_PORT=8080 \
    HOME=/tmp \
    ERL_CRASH_DUMP=/tmp/erl_crash.dump

WORKDIR /tmp
USER 1001
EXPOSE 8080

# Started as permanent, so that the application ending stops the node, and
# the container with it, for the platform to restart. On SIGTERM, Erlang
# stops cleanly.
CMD ["erl", "-noshell", "-eval", "case application:ensure_all_started(saloon, permanent) of {ok, _} -> ok; Error -> io:format(standard_error, \"Story Point Saloon did not start: ~p~n\", [Error]), halt(1) end"]
