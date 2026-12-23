# k3s-nfs

`rancher/k3s` with an NFS client installed, built for multiple k3s versions.

The official k3s image is built `FROM scratch` (static binaries, no package manager
or libc), so `apk add nfs-utils` cannot be run in it. This image overlays the NFS
client binaries and their musl libraries from an Alpine stage onto the official
k3s root filesystem.

## AI notice

The contents of this repo where created with AI.

## What is included

- nfs-utils client: `mount.nfs`, `mount.nfs4`, `umount.nfs`, `umount.nfs4`,
  `showmount`, `rpc.statd`, `sm-notify`, `start-statd`, `nfsidmap`, `rpc.idmapd`
- util-linux `mount`/`umount` in `/usr/bin` (takes precedence over busybox `mount`,
  which does not use mount helpers) and `flock` (needed by `start-statd`)
- `rpcbind`/`rpcinfo`, started in the background by the entrypoint wrapper before
  `k3s` runs, so **NFSv3** mounts (and rpc.statd) work inside the container
- minimal config: `/etc/netconfig`, `/etc/services`, `/etc/protocols`,
  `/etc/idmapd.conf`, request-key config, `libnfsidmap` plugins
- an `rpc` user in `/etc/passwd`/`/etc/group` (rpcbind drops privileges to it)

Server-side NFS daemons and the python-based tools (`nfsiostat`, etc.) are not
included.

## Versions

Each version is configured by one JSON file in `versions/`, named after the image
tag (the upstream k3s tag with `+` replaced by `-`):

```json
{
  "k3s_version": "v1.35.5-k3s1",
  "alpine_version": "3.22"
}
```

Currently included:

- `v1.35.5-k3s1` through `v1.35.12-k3s1` (Alpine 3.22)
- `v1.36.0-k3s1` through `v1.36.8-k3s1` (Alpine 3.22)
- `v1.37.0-k3s1` through `v1.37.4-k3s1` (Alpine 3.24)

To add a version, add the corresponding `versions/<tag>.json` file. To rebuild an
existing image with updated Alpine packages/tools, modify its config file (or
change the `Dockerfile`, which rebuilds all versions).

## Build

```bash
docker build \
  --build-arg K3S_VERSION=v1.37.4-k3s1 \
  --build-arg ALPINE_VERSION=3.24 \
  -t k3s-nfs:v1.37.4-k3s1 .
```

`K3S_VERSION` defaults to `v1.35.5-k3s1` and `ALPINE_VERSION` defaults to `3.22`.

## GitHub Actions

`.github/workflows/build-publish.yml` builds and pushes images to
`ghcr.io/<owner>/<repo>:<version>` (multi-arch `linux/amd64` + `linux/arm64`).

- Pushes to `main` build only the version configs added/modified between the
  previous and current commit. Changes to the `Dockerfile`, `entrypoint.sh`, or the
  workflow/script rebuild all versions. Deleted config files are ignored (already
  published images are not removed).
- Manual runs (`workflow_dispatch`) accept `all` or a comma-separated list of
  version tags.

`.github/workflows/sync-upstream-versions.yml` runs daily (and on manual dispatch)
and checks the upstream `k3s-io/k3s` tags for new stable releases (`>= v1.35.5+k3s1`,
no RCs). For each missing version it reads the Alpine version from that tag's
`package/Dockerfile`, adds the `versions/<tag>.json` file, and commits/pushes it
using the `notes-automation-app` GitHub App (`GH_APP_CLIENT_ID` variable and
`GH_APP_KEY` secret). The push triggers the build workflow for the new configs.

## Use

Replace the image in your k3s docker-compose / run command:

```yaml
services:
  server:
    image: k3s-nfs:v1.35.5-k3s1
    # ...
```

The entrypoint accepts the same arguments as the official image
(`server`, `agent`, etc.), e.g.:

```bash
docker run --privileged k3s-nfs:v1.35.5-k3s1 server
```

## Notes

- NFSv4 mounts work without rpcbind.
- NFSv3 mounts need the rpcbind started by the entrypoint wrapper. This matches
  v3-style `/etc/exports` on the server (direct paths, no `fsid=0` pseudo-root).
- k3s prepends its bundled busybox `bin` directory to `PATH` for its own process,
  so kubelet may use busybox `mount` (which supports NFS when rpcbind is running),
  while interactive `mount -t nfs` uses util-linux `mount` -> `/sbin/mount.nfs`.
- Validated: `mount -t nfs -o vers=3 <server>:/export /mnt` (including read/write
  and umount) against a local NFSv3 server, and rpcbind/rpc.statd registration.
