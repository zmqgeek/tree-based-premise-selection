#!/usr/bin/env bash
set -eu -o pipefail

# 批量评测入口：
# 先检查环境，再编译 Lean 工具，最后运行 Python 评测脚本。
./scripts/check-env.sh
./scripts/build-lean.sh

(cd tbps-be && \
uv run python evaluate_mathlib.py "$@")
