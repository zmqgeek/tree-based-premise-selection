#!/usr/bin/env bash
set -eu -o pipefail

# 这个脚本的目标是“尽早失败”：
# 在真正跑评测之前，把常见环境问题一次性检查出来。
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

DB_CONTAINER="tbps-postgres"
DB_NAME="mathlib_db"
DB_USER="postgres"
DB_HOST="127.0.0.1"
DB_PORT="5432"
MATHLIB_DUMP="$REPO_ROOT/data/mathlib_filtered_backup0515.sql.xz"
WL_DUMP="$REPO_ROOT/data/wl_encodings_new_backup0515.sql.xz"

need_cmd() {
  # 检查命令是否在 PATH 中；这里优先挡住最常见的环境问题。
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[ERROR] Missing required command: $1"
    echo "        Enter the project shell first: nix develop"
    exit 1
  fi
}

suggest_import_data() {
  # 当数据容器或表缺失时，优先提示重新拉 LFS + 重新导库。
  if [ ! -f "$MATHLIB_DUMP" ] || [ ! -f "$WL_DUMP" ]; then
    echo "        Bundled SQL dumps are missing."
    echo "        Run: git lfs pull"
  fi
  echo "        Then run: ./scripts/import-data.sh"
}

suggest_init_or_import() {
  # 对“只重启数据库”和“重新初始化数据”给出不同建议。
  echo "        If you only need to restart PostgreSQL, run: ./scripts/init-db.sh"
  echo "        If this is a fresh setup or the data may be missing, run: ./scripts/import-data.sh"
}

psql_in_container() {
  # 统一封装容器内 psql 调用，避免下面重复写一大串参数。
  docker exec -i "$DB_CONTAINER" psql \
    -U "$DB_USER" \
    -h "$DB_HOST" \
    -p "$DB_PORT" \
    "$@"
}

echo "[check] Verifying required commands..."
need_cmd docker
need_cmd lake
need_cmd uv

echo "[check] Verifying Lean tool files..."
test -f "$REPO_ROOT/tbps-be/Lean_tool/lean-toolchain" || {
  echo "[ERROR] Missing Lean toolchain file: tbps-be/Lean_tool/lean-toolchain"
  exit 1
}
test -f "$REPO_ROOT/tbps-be/Lean_tool/Mathlib_Construction.lean" || {
  echo "[ERROR] Missing Lean entry file: tbps-be/Lean_tool/Mathlib_Construction.lean"
  exit 1
}

echo "[check] Verifying Docker daemon..."
if ! docker info >/dev/null 2>&1; then
  echo "[ERROR] Docker is not available. Start Docker first."
  exit 1
fi

echo "[check] Verifying PostgreSQL container..."
if ! docker inspect "$DB_CONTAINER" >/dev/null 2>&1; then
  echo "[ERROR] Container '$DB_CONTAINER' does not exist."
  suggest_import_data
  exit 1
fi

if [ "$(docker inspect -f '{{.State.Running}}' "$DB_CONTAINER")" != "true" ]; then
  echo "[ERROR] Container '$DB_CONTAINER' is not running."
  suggest_init_or_import
  exit 1
fi

echo "[check] Verifying database existence..."
if ! psql_in_container -tAc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME'" | grep -qx '1'; then
  echo "[ERROR] Database '$DB_NAME' was not found."
  suggest_init_or_import
  exit 1
fi

echo "[check] Verifying required tables..."
# 用 to_regclass 检查两张核心表是否存在，避免直接查询时报错。
TABLE_CHECK=$(psql_in_container -d "$DB_NAME" -tAc \
  "SELECT
     COALESCE(to_regclass('public.mathlib_filtered')::text, ''),
     COALESCE(to_regclass('public.wl_encodings_new')::text, '');")
MATHLIB_TABLE=$(echo "$TABLE_CHECK" | cut -d'|' -f1 | xargs)
WL_TABLE=$(echo "$TABLE_CHECK" | cut -d'|' -f2 | xargs)

if [ "$MATHLIB_TABLE" != "mathlib_filtered" ]; then
  echo "[ERROR] Table 'mathlib_filtered' is missing in '$DB_NAME'."
  suggest_import_data
  exit 1
fi

if [ "$WL_TABLE" != "wl_encodings_new" ]; then
  echo "[ERROR] Table 'wl_encodings_new' is missing in '$DB_NAME'."
  suggest_import_data
  exit 1
fi

echo "[check] Verifying imported row counts..."
# 表存在还不够；如果是空表，评测同样跑不起来。
MATHLIB_COUNT=$(psql_in_container -d "$DB_NAME" -tAc "SELECT COUNT(*) FROM mathlib_filtered;")
WL_COUNT=$(psql_in_container -d "$DB_NAME" -tAc "SELECT COUNT(*) FROM wl_encodings_new;")
MATHLIB_COUNT=$(echo "$MATHLIB_COUNT" | xargs)
WL_COUNT=$(echo "$WL_COUNT" | xargs)

if [ "${MATHLIB_COUNT:-0}" -eq 0 ]; then
  echo "[ERROR] Table 'mathlib_filtered' is empty."
  suggest_import_data
  exit 1
fi

if [ "${WL_COUNT:-0}" -eq 0 ]; then
  echo "[ERROR] Table 'wl_encodings_new' is empty."
  suggest_import_data
  exit 1
fi

echo "[check] Verifying Python dependencies through uv..."
# 依赖检查放在 uv 环境里做，确保后续 `uv run` 不会临时爆炸。
if ! (
  cd "$REPO_ROOT/tbps-be"
  uv run python - <<'PY'
import psycopg2
import tqdm
import zss
print("python dependencies ok")
PY
) >/dev/null; then
  echo "[ERROR] Python dependencies could not be resolved through uv."
  echo "        Enter the project shell first: nix develop"
  echo "        Then retry the command."
  exit 1
fi

echo "[check] Verifying evaluation entrypoint imports..."
# 用 `--help` 做轻量导入检查，避免真正评测时才发现入口损坏。
if ! (
  cd "$REPO_ROOT/tbps-be"
  uv run python evaluate_mathlib.py --help >/dev/null
) ; then
  echo "[ERROR] Evaluation entrypoint could not be imported."
  echo "        Make sure dependencies are available, then retry."
  exit 1
fi

echo "[ok] Environment looks ready."
echo "     mathlib_filtered rows: $MATHLIB_COUNT"
echo "     wl_encodings_new rows: $WL_COUNT"
