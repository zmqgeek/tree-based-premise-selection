#!/usr/bin/env bash
set -eu -o pipefail

# 一条主线完成：
# 1. 启动数据库
# 2. 解压 SQL dump
# 3. 逐个导入 SQL 文件
./scripts/init-db.sh
./scripts/decompress.sh
fd --no-ignore -e sql -x ./scripts/exec-sql-file.sh
