#!/usr/bin/env bash

set -o errexit

data=/usr/share/elasticsearch/data

if [ "$(id -u)" = "0" ]; then
  mkdir -p "$data"
  chown -R 1000:0 "$data"
  exec setpriv --reuid=1000 --regid=0 --clear-groups /usr/local/bin/docker-entrypoint.sh "$@"
fi

exec /usr/local/bin/docker-entrypoint.sh "$@"
