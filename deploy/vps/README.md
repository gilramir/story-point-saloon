# Running Story Point Saloon on a small server

`story-point-saloon.container` runs the image as a systemd service with
podman, `Caddyfile` puts HTTPS in front of it, and `saloon-usage` says how
much it is used.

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

## A shared link's preview

A link to the saloon, shared in chat or on a social site, shows a picture
(`web/static/preview.png`) with the name and a line about it. Those sites
want the picture's whole address, so the server puts it in the page as it
sends it, made from the headers Caddy sends: the host, `https`, and, under
a path, the prefix (the `Caddyfile` shows both). If something in between
sends other headers, set `SALOON_PUBLIC_URL` to the address people use,
such as `https://saloon.example.com/`, in the unit's `Environment=`
lines; one that is not an `http` or `https` address is not used, and the
server says so as it starts.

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
   To serve it under a path on a site you already have, such as
   `https://example.com/saloon/`, use the commented block at the end of the
   `Caddyfile` instead. Nothing in the app needs to know its address: the
   page makes its room links and its WebSocket address from the one it was
   loaded from.
   Its log goes to `/var/log/caddy/`; if Caddy cannot open the file there,
   make the directory Caddy's: `sudo install -d -o caddy -g caddy
   /var/log/caddy`.

The port in `PublishPort` is bound to 127.0.0.1, so only Caddy reaches the
server; do not open it in the firewall.

A restart empties the rooms, so update between meetings: build and load the
new image, then `systemctl restart story-point-saloon`.

## How much it is used

Each room writes a line when it opens and one when it ends, 30 minutes
after the last person left, which `journalctl -u story-point-saloon` shows:

```
2026-12-05T12:15:25Z saloon room-opened deck=tshirt
2026-12-05T12:47:37Z saloon room-closed minutes=1 people=3 most=3 stories=2 deck=tshirt
```

`minutes` is how long it was in use, `people` how many joined it, and `most`
the most at once. The lines name no person, story or room. Caddy's log, as
the `Caddyfile` sets it up, has each request, with the visitor's address;
it is kept 14 days.

`saloon-usage` puts the two together, a row for each day:

```sh
sudo cp saloon-usage /usr/local/bin/
sudo saloon-usage                                   # the last 30 days
sudo saloon-usage --since "7 days ago" --caddy /var/log/caddy/saloon*.log*
```

```
day         opened  ended  used  people  stories  minutes  page loads  addresses
2026-12-05       2      2     2       8        3        1           3          2
```

`used` is the rooms that recorded a story, the ones a team really used,
and `minutes` the median time they were in use. With `--caddy` it adds page
loads, the different addresses they came from, and below the table the
sites that sent people. It needs only Python 3, which Ubuntu has. A
restart of the server ends no room in the log, so rooms open at a restart
are counted as opened but never as ended.
