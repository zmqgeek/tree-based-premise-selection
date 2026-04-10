#!/usr/bin/env bash
set -eu -o pipefail

# 编译 Lean 侧的表达式解析工具。
cd tbps-be/Lean_tool && lake build
