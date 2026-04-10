#!/usr/bin/env bash
set -eu -o pipefail

# 把单个 SQL 文件导入到容器中的 mathlib_db。
docker exec -i tbps-postgres psql \
  -U postgres \
  -h 127.0.0.1 \
  -p 5432 \
  -d mathlib_db < "$1"
