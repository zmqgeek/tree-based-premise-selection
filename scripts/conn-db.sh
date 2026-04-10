#!/usr/bin/env bash
set -eu -o pipefail

# 进入容器内的 PostgreSQL，方便手工查看表和数据。
docker exec -it \
  tbps-postgres \
    psql \
      -U postgres \
      -h 127.0.0.1 \
      -p 5432 \
      -d mathlib_db
