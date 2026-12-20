#!/bin/sh
# Starts CookSwifty as the unprivileged user `vapor`. Started as root (the default), it first makes sure the data
# folder belongs to `vapor`: bind mounts such as `/home/docker/cookswifty:/data` usually belong to another user.
set -e

data_dir=${DATA_DIR:-$(dirname "${DATABASE_PATH:-/data/cookswifty.sqlite}")}

if [ "$(id -u)" = "0" ]; then
    mkdir -p "$data_dir"
    if ! setpriv --reuid=vapor --regid=vapor --init-groups test -w "$data_dir"; then
        echo "CookSwifty: $data_dir does not belong to the app user (vapor, UID $(id -u vapor)); changing the owner."
        chown -R vapor:vapor "$data_dir" \
            || echo "CookSwifty: chown failed; run on the host: chown -R $(id -u vapor):$(id -g vapor) <data folder>" >&2
    fi
    export HOME=/app
    exec setpriv --reuid=vapor --regid=vapor --init-groups /app/App "$@"
fi

exec /app/App "$@"
