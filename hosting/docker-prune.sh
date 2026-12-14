#!/bin/bash
# Daily Docker cleanup: build cache unused for 3 days and dangling images. Stopped containers are left alone.
set -u
before=$(df --output=used -B1G / | tail -1)
docker builder prune -af --filter until=72h >/dev/null
docker image prune -f >/dev/null
echo "$(date '+%F %T') disk used ${before}G -> $(df --output=used -B1G / | tail -1)G"
