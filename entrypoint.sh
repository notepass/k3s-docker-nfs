#!/bin/sh
# Start rpcbind before k3s, so NFSv3 mounts can start rpc.statd (via
# /usr/sbin/start-statd) and register with the local portmapper.
# NFSv4 does not need this, so failures are non-fatal.
if [ -x /sbin/rpcbind ]; then
    mkdir -p /run/rpcbind
    /sbin/rpcbind -f -w >/dev/null 2>&1 &
fi

exec /bin/k3s "$@"
