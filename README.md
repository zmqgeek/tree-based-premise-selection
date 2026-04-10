# Tree-Based Premise Selection for Lean4

This repository is the evaluation-focused version of TBPS.

It keeps the pieces needed to:

- parse Lean expressions with the bundled Lean tool,
- import the packaged PostgreSQL data,
- run theorem retrieval over `mathlib_filtered`,
- report retrieval metrics for batch evaluation,
- optionally query the retriever from a CLI.

It does **not** include the old web frontend or FastAPI service in the runnable path anymore.

## What This Repo Does

The main workflow is:

1. start PostgreSQL with Docker,
2. import the bundled SQL dumps,
3. build the Lean helper in `tbps-be/Lean_tool`,
4. run retrieval over the database,
5. write per-query results and aggregate metrics.

If you only need the shortest path, use the commands in [Quick Start](#quick-start).

## Repository Layout

- `scripts/import-data.sh`: start PostgreSQL, decompress bundled dumps, and import SQL
- `scripts/check-env.sh`: verify Docker, Lean, Python dependencies, and database state
- `scripts/build-lean.sh`: build the Lean helper with `lake`
- `scripts/run-eval.sh`: main batch-evaluation entrypoint
- `scripts/run-cli.sh`: optional single-expression retrieval entrypoint
- `tbps-be/evaluate_mathlib.py`: batch evaluation driver
- `tbps-be/search_app/process_single.py`: core retrieval logic
- `tbps-be/search_app/WL/`: WL filtering helpers
- `tbps-be/search_app/WL_embedding/`: database and embedding helpers
- `tbps-be/Lean_tool/`: Lean-side parser/exporter used by the retriever

## Requirements

Run this project inside the provided Nix development shell.

Outside that shell, commands such as `uv`, `lake`, and parts of the Lean toolchain may be missing.

The evaluation pipeline also expects:

- Docker to be installed and running,
- Git LFS assets to be available,
- the bundled SQL dumps under `data/`.

## Quick Start

From the repository root:

```sh
nix develop
git lfs pull
./scripts/import-data.sh
./scripts/run-eval.sh
```

That is the main supported path.

If everything succeeds, the evaluation outputs are written under `tbps-be/`.

## Step-by-Step Setup

### 1. Enter the development shell

```sh
nix develop
```

All commands below assume you are still inside that shell.

### 2. Pull the bundled data

```sh
git lfs pull
```

This fetches the SQL dump files used by `import-data.sh`.

### 3. Initialize PostgreSQL and import the data

```sh
./scripts/import-data.sh
```

This script will:

1. start PostgreSQL with Docker Compose,
2. create the `mathlib_db` database if needed,
3. decompress the packaged `.sql.xz` files,
4. import the SQL dumps into PostgreSQL.

The imported database is expected to contain at least:

- `mathlib_filtered`
- `wl_encodings_new`

### 4. Run the batch evaluation

```sh
./scripts/run-eval.sh
```

This script automatically runs:

1. `./scripts/check-env.sh`
2. `./scripts/build-lean.sh`
3. `uv run python evaluate_mathlib.py`

## Outputs

By default, `./scripts/run-eval.sh` writes these files inside `tbps-be/`:

- `evaluation_results.csv`: one row per evaluated theorem/query
- `evaluation_metrics.json`: aggregate metrics

The printed metrics include:

- `Recall@1`, `Recall@5`, `Recall@10`
- `Precision@1`, `Precision@5`, `Precision@10`
- `F1@1`, `F1@5`, `F1@10`
- `nDCG@1`, `nDCG@5`, `nDCG@10`
- `MRR`

## Common Commands

### Run the full evaluation

```sh
./scripts/run-eval.sh
```

### Evaluate only part of the dataset

```sh
./scripts/run-eval.sh --limit 100
./scripts/run-eval.sh --offset 500 --limit 100
```

### Enable detailed logs for each target theorem

```sh
./scripts/run-eval.sh --verbose-targets
```

### Write outputs to custom files

```sh
./scripts/run-eval.sh \
  --output-file my_results.csv \
  --metrics-file my_metrics.json
```

### Run only the environment checks

```sh
./scripts/check-env.sh
```

### Use the optional single-expression CLI

```sh
./scripts/run-cli.sh
```

Example input:

```text
∀ (a b : Nat), a + b = b + a
```

## How the Checks Help

`./scripts/check-env.sh` is meant to fail early with actionable messages.

It checks:

- required commands such as `docker`, `lake`, and `uv`,
- Lean tool files in `tbps-be/Lean_tool`,
- whether Docker is running,
- whether the `tbps-postgres` container exists and is running,
- whether `mathlib_db` exists,
- whether `mathlib_filtered` and `wl_encodings_new` exist and are non-empty,
- whether Python dependencies resolve under `uv`,
- whether the evaluation entrypoint can be imported.

If one of these checks fails, the script tells you whether the next step should be:

- `nix develop`
- `git lfs pull`
- `./scripts/init-db.sh`
- `./scripts/import-data.sh`

## Troubleshooting

### `uv: command not found`

You are probably outside the Nix shell.

Run:

```sh
nix develop
```

### SQL dumps are missing

The Git LFS files have likely not been pulled yet.

Run:

```sh
git lfs pull
```

### PostgreSQL container does not exist or is not running

For a fresh setup, run:

```sh
./scripts/import-data.sh
```

If you only need to restart the database container, run:

```sh
./scripts/init-db.sh
```

### Required tables are missing or empty

The database was not fully imported.

Run:

```sh
git lfs pull
./scripts/import-data.sh
```

### Evaluation starts but fails later

Run the environment checker first:

```sh
./scripts/check-env.sh
```

Then try a very small smoke test:

```sh
./scripts/run-eval.sh --limit 1
```

## CI

The GitHub Actions workflow in `.github/workflows/ci.yaml` is aligned with this evaluation-only layout.

It now verifies the same path that a local user is expected to run:

1. pull Git LFS assets,
2. import the bundled database dumps,
3. run `./scripts/check-env.sh`,
4. run `./scripts/run-eval.sh --limit 1`.

## Notes

- This repository assumes local Docker access for PostgreSQL.
- The evaluation pipeline uses the bundled Lean helper rather than a removed web API.
- The optional CLI is still available, but the primary supported workflow is batch evaluation.
