# Running Story Point Saloon on Kubernetes or OpenShift

`base/` is what every site has in common: a Deployment and a Service.
`openshift/` is an example overlay: the base, the image from a registry, and
a Route. A site keeps its own overlay, in its own repository, and points it
at this repository's base; it does not copy the base.

## The image

```sh
bin/build-image quay.example.com/your-team/story-point-saloon:0.1.0
podman push quay.example.com/your-team/story-point-saloon:0.1.0
```

`bin/build-image` builds the page and the server, then the image from the
`Containerfile`. The image runs as any user, as OpenShift's restricted
policy requires, on a read-only root filesystem with only `/tmp` writable,
and listens on port 8080.

## An overlay of your own

Copy `openshift/kustomization.yaml` and `openshift/route.yaml` into your
repository, and change what is marked `CHANGE`: the namespace, the image,
and the host if you want your own. Point `resources` at this repository's
base by URL:

```yaml
resources:
  - https://github.com/gilramir/story-point-saloon//deploy/kustomize/base?ref=main
  - route.yaml
```

Use a release tag for `ref` once there is one, so that the base does not
change under you. Then:

```sh
oc apply -k .          # or: kubectl apply -k .
oc kustomize .         # to see what it makes first
```

On plain Kubernetes, put an Ingress in place of the Route, sending its host
to the `story-point-saloon` service's `http` port. Most ingress controllers
pass WebSockets through without being told to.

## Things to know

- **One replica.** Rooms live in the server's memory. A second pod would
  not know the first one's rooms, so the base runs one, and updates it with
  the `Recreate` strategy, which stops the old pod before starting the new.
- **A restart empties the rooms.** The pages reconnect by themselves when
  the server comes back, but the room they were in is gone, and with it the
  stories estimated so far. Copy or download the summary before an update.
  Rooms that are open are why `oc rollout` is best done between meetings.
- **Quiet connections stay open.** The server pings each page every 30
  seconds, so a router or proxy that closes idle connections sees traffic.
- **Memory.** A room is small; 128 MiB is plenty for a team's rooms, and the
  limit is 512 MiB.
- **A shared link's preview.** The page names its preview picture by its
  whole address, which the server makes from the request's `Host` and
  `X-Forwarded-Proto`, as OpenShift's router sends them. If the address
  comes out wrong, set `SALOON_PUBLIC_URL` to the one people use.
- **Limits.** The server limits rooms, people per room, stories per room,
  connections and message size, each by an environment variable
  ([the list](../vps/README.md#the-limits)); set them in the container's
  `env` from an overlay to change them.
