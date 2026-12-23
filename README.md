# k3s-nfs

`rancher/k3s:v1.35.5-k3s1` with an NFS client installed.

The official k3s image is built `FROM scratch` (static binaries, no package manager
or libc), so `apk add nfs-utils` cannot be run in it. This image overlays the NFS
client binaries and their musl libraries from an Alpine 3.22 stage onto the official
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

## Build

```bash
docker build -t k3s-nfs:v1.35.5-k3s1 .
```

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
