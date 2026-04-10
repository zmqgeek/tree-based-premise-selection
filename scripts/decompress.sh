#!/usr/bin/env bash
set -eu -o pipefail

# 先删掉旧的解压结果，再把 data/ 下的 .sql.xz 全部解开。
(cd data && fd --no-ignore -e sql -x rm)
(cd data && fd -e xz -x xz --decompress --keep)
