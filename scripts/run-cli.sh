#!/usr/bin/env bash
set -eu -o pipefail

# CLI 入口：
# 先检查环境，再编译 Lean 工具，最后进入单条表达式检索。
./scripts/check-env.sh
./scripts/build-lean.sh

(cd tbps-be && \
uv run python -m search_app.main_new)
