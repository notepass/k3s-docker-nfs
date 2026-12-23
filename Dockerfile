# syntax=docker/dockerfile:1

# k3s image with NFS client support (nfs-utils + util-linux mount + rpcbind/statd).
#
# The official k3s image is built FROM scratch and has no package manager or libc,
# so nfs-utils cannot be installed in it directly. Instead, we overlay the NFS
# client binaries and their musl shared libraries from an Alpine stage on top of
# the official k3s root filesystem.

ARG K3S_VERSION=v1.35.5-k3s1
ARG ALPINE_VERSION=3.22

FROM rancher/k3s:${K3S_VERSION} AS k3s

FROM alpine:${ALPINE_VERSION} AS tools
RUN apk add --no-cache nfs-utils rpcbind util-linux

# Collect only the NFS *client* pieces (no NFS server daemons, no python tools).
RUN set -eu; \
    mkdir -p /out/etc /out/usr/lib /out/var/lib/nfs/sm /out/var/lib/nfs/sm.bak /out/run/rpcbind; \
    copy_bin() { \
        mkdir -p "/out$(dirname "$2")"; \
        cp -aL "$1" "/out$2"; \
    }; \
    # util-linux mount/umount are placed in /usr/bin so they take precedence over
    # the bundled busybox applets in /bin (busybox mount does not use mount helpers).
    copy_bin /bin/mount /usr/bin/mount; \
    copy_bin /bin/umount /usr/bin/umount; \
    copy_bin /usr/bin/flock /usr/bin/flock; \
    for f in /sbin/mount.nfs /sbin/mount.nfs4 /sbin/umount.nfs /sbin/umount.nfs4 \
             /sbin/rpc.statd /sbin/rpcbind /sbin/rpcinfo \
             /usr/sbin/sm-notify /usr/sbin/start-statd /usr/sbin/showmount \
             /usr/sbin/nfsidmap /usr/sbin/rpc.idmapd; do \
        if [ -e "$f" ]; then copy_bin "$f" "$f"; fi; \
    done; \
    # musl's ldd only inspects one binary per invocation, so call it per binary.
    for bin in /bin/mount /bin/umount /usr/bin/flock \
               /sbin/mount.nfs /sbin/umount.nfs /sbin/rpc.statd /sbin/rpcbind /sbin/rpcinfo \
               /usr/sbin/sm-notify /usr/sbin/showmount /usr/sbin/nfsidmap /usr/sbin/rpc.idmapd; do \
        if [ -e "$bin" ]; then \
            ldd "$bin" 2>/dev/null | awk '/=> \//{print $3} /^[[:space:]]*\/lib/{print $1}'; \
        fi; \
    done | sort -u | while read -r lib; do \
        mkdir -p "/out$(dirname "$lib")"; \
        cp -L "$lib" "/out$lib"; \
    done; \
    for f in /etc/netconfig /etc/services /etc/protocols /etc/idmapd.conf /etc/request-key.conf; do \
        if [ -e "$f" ]; then cp -a "$f" /out/etc/; fi; \
    done; \
    if [ -d /etc/request-key.d ]; then cp -a /etc/request-key.d /out/etc/; fi; \
    if [ -d /usr/lib/libnfsidmap ]; then cp -a /usr/lib/libnfsidmap /out/usr/lib/; fi; \
    # rpcbind drops privileges to the "rpc" user, which the k3s image does not have.
    cp -a /var/lib/rpcbind /out/var/lib/rpcbind; \
    printf 'root:x:0:0:root:/:/bin/sh\nrpc:x:100:101:rpc:/var/lib/rpcbind:/sbin/nologin\n' > /out/etc/passwd; \
    printf 'root:x:0:\nrpc:x:101:\n' > /out/etc/group; \
    # rpc.statd runs as nobody (65534); match Alpine's directory ownership.
    chown 65534:0 /out/var/lib/nfs/sm /out/var/lib/nfs/sm.bak; \
    chmod 700 /out/var/lib/nfs/sm /out/var/lib/nfs/sm.bak

COPY entrypoint.sh /out/usr/local/bin/k3s-nfs-entrypoint.sh
RUN chmod 0755 /out/usr/local/bin/k3s-nfs-entrypoint.sh

FROM scratch
ARG K3S_VERSION
LABEL org.opencontainers.image.title="k3s-nfs" \
      org.opencontainers.image.description="k3s with NFS client support (nfs-utils)" \
      org.opencontainers.image.version="${K3S_VERSION}"

VOLUME /var/lib/kubelet
VOLUME /var/lib/rancher/k3s
VOLUME /var/lib/cni
VOLUME /var/log

COPY --from=k3s / /
COPY --from=tools /out/ /

ENV PATH="/var/lib/rancher/k3s/data/cni:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/bin/aux"
ENV CRI_CONFIG_FILE="/var/lib/rancher/k3s/agent/etc/crictl.yaml"

ENTRYPOINT ["/usr/local/bin/k3s-nfs-entrypoint.sh"]
CMD ["agent"]
