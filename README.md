# Tree-Based Premise Selection for Lean4

## 项目说明

这是一个**面向评测流程**整理过的 TBPS 仓库。

当前仓库保留的主线能力是：

- 使用 `tbps-be/Lean_tool` 解析 Lean 表达式；
- 使用 Docker + PostgreSQL 导入打包好的数据；
- 基于 `mathlib_filtered` 和 `wl_encodings_new` 做定理检索；
- 运行批量评测并输出检索指标；
- 可选地通过 CLI 对单条表达式做检索。

已经从可运行主线里移除的内容：

- 旧的 Web 前端；
- 旧的 FastAPI 服务端；
- 与 Web 相关的运行脚本。

如果你只想尽快跑通，请直接看下面的[快速开始](#快速开始)。

## 这套流程在做什么

整个项目现在的主流程可以概括成 5 步：

1. 启动 PostgreSQL；
2. 导入仓库内打包好的 SQL 数据；
3. 编译 Lean 侧表达式解析工具；
4. 对数据库中的定理做检索评测；
5. 输出逐条结果和汇总指标。

也就是说，这个仓库现在更像一个**可复现实验与评测管线**，而不是一个在线服务。

## 目录概览

- `scripts/import-data.sh`：启动数据库、解压 SQL、导入数据
- `scripts/check-env.sh`：检查环境、数据库、依赖是否齐全
- `scripts/build-lean.sh`：编译 Lean 解析工具
- `scripts/run-eval.sh`：批量评测主入口
- `scripts/run-cli.sh`：单条表达式检索入口
- `tbps-be/evaluate_mathlib.py`：批量评测驱动脚本
- `tbps-be/search_app/process_single.py`：检索主流程
- `tbps-be/search_app/WL/`：WL 粗筛相关逻辑
- `tbps-be/search_app/WL_embedding/`：数据库/WL 编码工具
- `tbps-be/Lean_tool/`：Lean 端解析与导出逻辑

## 环境要求

建议只在仓库提供的 `nix develop` 环境中运行。

因为这个项目依赖：

- `uv`
- `lake`
- `elan`
- `git-lfs`
- `docker`

如果不在 Nix shell 里，这些命令和它们依赖的动态库很容易对不上。

此外还需要：

- Docker 正常运行；
- Git LFS 文件已拉取；
- 仓库中的 `data/` 目录存在打包好的 SQL dump。

## 快速开始

在仓库根目录执行：

```sh
nix develop
git lfs pull
./scripts/import-data.sh
./scripts/run-eval.sh
```

这就是当前仓库最推荐、也最稳定的运行路径。

如果一切正常，最终结果会写到 `tbps-be/` 目录下。

## 详细使用流程

### 1. 进入开发环境

```sh
nix develop
```

后面的命令默认都假设你已经在这个 shell 里。

### 2. 拉取 Git LFS 数据

```sh
git lfs pull
```

这一步会把仓库里通过 Git LFS 管理的大文件拉下来，主要是：

- `data/mathlib_filtered_backup0515.sql.xz`
- `data/wl_encodings_new_backup0515.sql.xz`

### 3. 初始化数据库并导入数据

```sh
./scripts/import-data.sh
```

这个脚本会自动做三件事：

1. 调用 `./scripts/init-db.sh` 启动 PostgreSQL；
2. 调用 `./scripts/decompress.sh` 解压 SQL 压缩包；
3. 逐个执行 `.sql` 文件，把数据导入数据库。

导入后，数据库 `mathlib_db` 中至少应包含两张核心表：

- `mathlib_filtered`
- `wl_encodings_new`

### 4. 运行批量评测

```sh
./scripts/run-eval.sh
```

这个脚本内部会顺序执行：

1. `./scripts/check-env.sh`
2. `./scripts/build-lean.sh`
3. `uv run python evaluate_mathlib.py`

也就是说，它不仅负责评测，还会先帮你挡掉常见环境问题。

## 输出文件

默认情况下，`./scripts/run-eval.sh` 会在 `tbps-be/` 目录下生成两个文件：

- `evaluation_results.csv`：逐条查询的检索结果
- `evaluation_metrics.json`：汇总指标

终端上也会同步打印聚合指标，例如：

- `Recall@1`, `Recall@5`, `Recall@10`
- `Precision@1`, `Precision@5`, `Precision@10`
- `F1@1`, `F1@5`, `F1@10`
- `nDCG@1`, `nDCG@5`, `nDCG@10`
- `MRR`

## 常用命令

### 跑完整批量评测

```sh
./scripts/run-eval.sh
```

### 只评测一部分数据

```sh
./scripts/run-eval.sh --limit 100
./scripts/run-eval.sh --offset 500 --limit 100
```

### 打印每条目标定理的详细日志

```sh
./scripts/run-eval.sh --verbose-targets
```

### 自定义输出文件名

```sh
./scripts/run-eval.sh \
  --output-file my_results.csv \
  --metrics-file my_metrics.json
```

### 只做环境检查

```sh
./scripts/check-env.sh
```

### 运行单条表达式 CLI

```sh
./scripts/run-cli.sh
```

示例输入：

```text
∀ (a b : Nat), a + b = b + a
```

## `check-env.sh` 会检查什么

`./scripts/check-env.sh` 的目标是：**在真正开跑之前尽早报错，而且报得尽量具体。**

它当前会检查：

- `docker`、`lake`、`uv` 这些命令是否存在；
- Lean 工具的关键文件是否存在；
- Docker daemon 是否可用；
- `tbps-postgres` 容器是否存在、是否在运行；
- `mathlib_db` 数据库是否存在；
- `mathlib_filtered`、`wl_encodings_new` 两张表是否存在；
- 这两张表是不是空表；
- Python 依赖能否在 `uv` 环境中正确导入；
- `evaluate_mathlib.py` 入口是否能正常加载。

如果失败，它会尽量告诉你下一步该跑哪条命令，比如：

- `nix develop`
- `git lfs pull`
- `./scripts/init-db.sh`
- `./scripts/import-data.sh`

## 常见问题

### 1. `uv: command not found`

通常说明你不在 Nix shell 里。

先执行：

```sh
nix develop
```

### 2. SQL dump 不存在

通常是 Git LFS 文件还没拉下来。

执行：

```sh
git lfs pull
```

### 3. PostgreSQL 容器不存在或没启动

如果是第一次初始化，执行：

```sh
./scripts/import-data.sh
```

如果只是数据库容器停了，执行：

```sh
./scripts/init-db.sh
```

### 4. 表不存在或是空的

通常说明数据库没有导完整。

重新执行：

```sh
git lfs pull
./scripts/import-data.sh
```

### 5. 评测开跑后中途失败

建议先做一次轻量检查：

```sh
./scripts/check-env.sh
./scripts/run-eval.sh --limit 1
```

这样能更快定位问题是在环境、Lean、数据库，还是评测逻辑本身。

## 检索主线代码怎么读

如果你想理解这个仓库的检索逻辑，推荐按下面顺序看：

1. `tbps-be/Lean_tool/Mathlib_Construction.lean`  
   负责把 Lean 输入解析成 `YourExpr` JSON。

2. `tbps-be/search_app/myexpr.py`  
   定义 Python 侧表达式结构，以及序列化/简化逻辑。

3. `tbps-be/search_app/WL/db_utils.py`  
   用 WL 编码从数据库里做第一轮候选粗筛。

4. `tbps-be/search_app/compute/zss_compute.py`  
   负责树编辑距离、常量重合度、软结构匹配等结构打分。

5. `tbps-be/search_app/process_single.py`  
   把粗筛和精排串起来，得到最终排名。

6. `tbps-be/evaluate_mathlib.py`  
   对整批目标定理运行上述流程并汇总指标。

## CI 说明

GitHub Actions 的 workflow 在 `.github/workflows/ci.yaml`。

它现在验证的是和本地一致的“评测主线”：

1. 拉取 Git LFS 资源；
2. 导入数据库；
3. 做环境检查；
4. 跑一个 `--limit 1` 的最小评测烟雾测试。

也就是说，CI 不再测试已经删除的 Web 路径。

## 备注

- 当前仓库默认假设你有本地 Docker 权限。
- 主要支持的工作流是**批量评测**，不是在线服务。
- CLI 仍然保留，适合手工输入一条表达式做快速试验。
- 很多源码文件已经补了中文注释，建议结合源码一起看 README，会更快进入状态。
