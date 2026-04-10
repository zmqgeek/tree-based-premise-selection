#!/usr/bin/env bash
set -eu -o pipefail

# 拉起 Docker 中的 PostgreSQL，并确保目标数据库存在。
(docker compose up --wait)
sleep 10

echo "SELECT 'CREATE DATABASE mathlib_db' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'mathlib_db')\gexec" | \
docker exec -i \
  tbps-postgres \
    psql \
      -U postgres \
      -h 127.0.0.1 \
      -p 5432
