#!/usr/bin/env bash
set -eu -o pipefail

./scripts/check-env.sh
./scripts/build-lean.sh

(cd tbps-be && \
uv run python evaluate_mathlib.py "$@")
