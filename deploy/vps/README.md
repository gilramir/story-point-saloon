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

The server runs under rootless podman, as an account of its own that owns
nothing else. Inside the container the program is user 1001; on the machine
it is one of the account's subordinate IDs, such as 101000, which owns
nothing at all. Even a way out of the container would land there, and not
as root. These steps are for Ubuntu 24.04, whose podman is 4.9.

1. **Build the image** on your own machine, save it, and copy it over with
   the files from this directory:

   ```sh
   bin/build-image
   podman save localhost/story-point-saloon:latest | gzip > story-point-saloon.tar.gz
   scp story-point-saloon.tar.gz deploy/vps/{story-point-saloon.container,Caddyfile,saloon-usage} vps:
   ```

   The image is built for the machine you build it on (amd64, usually); on
   the server, `uname -m` should say `x86_64`.

2. **Install podman** and what rootless podman uses:

   ```sh
   sudo apt update
   sudo apt install -y podman uidmap slirp4netns passt
   ```

3. **Make the account**, with no password and no login shell, and let its
   services run while nobody is logged in:

   ```sh
   sudo useradd --create-home --shell /usr/sbin/nologin saloon
   grep saloon /etc/subuid                # saloon:…:65536, made by useradd
   sudo loginctl enable-linger saloon
   ```

4. **Choose the port.** If 8080 is taken (`sudo ss -ltnp | grep :8080`),
   change the first 8080 in `PublishPort=127.0.0.1:8080:8080` in
   `story-point-saloon.container`; the second is the port inside the
   container. It is bound to 127.0.0.1, so only this machine reaches it:
   do not open it in the firewall.

5. **Give the account the image and the unit**, and open a shell as it:

   ```sh
   sudo install -o saloon -g saloon -m 644 story-point-saloon.tar.gz story-point-saloon.container ~saloon/
   sudo -u saloon -H env XDG_RUNTIME_DIR=/run/user/$(id -u saloon) bash
   ```

   `XDG_RUNTIME_DIR` is how `podman` and `systemctl --user` find the
   account's services. In that shell:

   ```sh
   cd
   podman load -i story-point-saloon.tar.gz && rm story-point-saloon.tar.gz
   mkdir -p ~/.config/containers/systemd
   mv story-point-saloon.container ~/.config/containers/systemd/
   systemctl --user daemon-reload
   systemctl --user start story-point-saloon
   systemctl --user status story-point-saloon       # active (running)
   curl -sI http://127.0.0.1:8080/ | head -1        # HTTP/1.1 200 OK
   exit
   ```

   It starts again at boot by itself: a Quadlet unit is not `enable`d.

6. **Caddy.** Add the `Caddyfile`'s site block to `/etc/caddy/Caddyfile`,
   with your host name, whose DNS points at this machine, and the same port.
   To serve it under a path on a site you already have, such as
   `https://example.com/saloon/`, use the commented block at the end of the
   `Caddyfile` instead. The access log goes to `/var/log/caddy/`:

   ```sh
   sudo install -d -o caddy -g caddy /var/log/caddy
   caddy validate --config /etc/caddy/Caddyfile
   sudo systemctl reload caddy
   ```

   Caddy gets the certificate itself, over ports 80 and 443, which the
   firewall must let in.

The server's output is in the journal:

```sh
sudo journalctl _SYSTEMD_USER_UNIT=story-point-saloon.service    # or, as saloon: journalctl --user -u story-point-saloon
```

To update it, copy the new image over and, in a shell as `saloon` (step 5):

```sh
podman load -i story-point-saloon.tar.gz && rm story-point-saloon.tar.gz
systemctl --user restart story-point-saloon
podman image prune -f
```

A restart empties the rooms, so update between meetings.

This was tried on Linux Mint 22.3, which is Ubuntu 24.04 underneath: the
unit as a user service, with the memory limit holding and the program
running as user 101000 on the machine, and `saloon-usage` reading its lines
from the user journal. Then every step was followed on a VPS, which serves
it at <https://hangil.app/saloon/>, under a path on an existing site.

## How much it is used

Each room writes a line when it opens and one when it ends, 30 minutes
after the last person left, which the journal shows (above):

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
sudo saloon-usage                                   # the last 30 days, from saloon's service
sudo saloon-usage --since "7 days ago" --caddy /var/log/caddy/saloon*.log*
```

```
day         opened  ended  used  people  stories  minutes  page loads  addresses
2026-12-05       2      2     2       8        3        1           3          2
```

`used` is the rooms that recorded a story, the ones a team really used,
and `minutes` the median time they were in use. With `--caddy` it adds page
loads, the different addresses they came from, and below the table the
sites that sent people. `--account` names another account than `saloon`,
and `--system` reads a system service. It needs only Python 3, which
Ubuntu has. A
restart of the server ends no room in the log, so rooms open at a restart
are counted as opened but never as ended.
