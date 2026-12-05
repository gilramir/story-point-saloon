# Running Story Point Saloon on a small server

Two files: `story-point-saloon.container`, which runs the image as a systemd
service with podman, and `Caddyfile`, which puts HTTPS in front of it.

## What it costs

Measured against the server: about 94 MB at rest, and about 44 KB more for
each person connected. 200 rooms of 6 people (1,200 connections) took it to
145 MB, and 1,000 votes cast at once were all revealed within 67 ms. The
unit caps the container at 300 MB.

## The limits

So that nobody can fill its memory, the server has limits, each set by an
environment variable (the unit lists them at their defaults):

| Variable | Default | When it is reached |
|---|---|---|
| `SALOON_MAX_ROOMS` | 200 | a new room is refused: the saloon is full |
| `SALOON_MAX_PEOPLE` | 50 | someone new is refused: the room is full; members coming back are let in |
| `SALOON_MAX_STORIES` | 500 | the PM is told to copy the summary and start a new room |
| `SALOON_MAX_CONNECTIONS` | 2000 | new connections wait to be accepted |
| `SALOON_MAX_MESSAGE` | 8192 | a page that sends a larger message is disconnected |

`SALOON_PORT` (8080) and `SALOON_ADDRESS` (all addresses) say where the
server listens. In the container, change the port on the machine's side, in
`PublishPort`.

## Setting it up

1. Build the image and copy it to the server:

   ```sh
   bin/build-image
   podman save localhost/story-point-saloon:latest | ssh vps podman load
   ```

   (or push it to a registry and change `Image=` to match.)

2. On the server, install the unit, changing the port in `PublishPort` if
   8080 is taken:

   ```sh
   sudo cp story-point-saloon.container /etc/containers/systemd/
   sudo systemctl daemon-reload
   sudo systemctl start story-point-saloon
   ```

   It starts again at boot by itself; Quadlet units are not `enable`d.
   With rootless podman, use `~/.config/containers/systemd/` and
   `systemctl --user`, and `loginctl enable-linger` so it runs while you are
   logged out.

3. Add the `Caddyfile`'s site block to Caddy's configuration, with your host
   name and the same port, and reload Caddy. It gets the certificate itself.

The port in `PublishPort` is bound to 127.0.0.1, so only Caddy reaches the
server; do not open it in the firewall.

A restart empties the rooms, so update between meetings: build and load the
new image, then `systemctl restart story-point-saloon`.
