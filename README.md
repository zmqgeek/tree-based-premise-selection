# Tree-Based Premise Selection for Lean4

This repository has been slimmed down to the evaluation pipeline only.

What remains:

- Lean expression parsing via `tbps-be/Lean_tool`
- PostgreSQL data import
- Core theorem retrieval code in `tbps-be/search_app`
- Batch evaluation over `mathlib_filtered`, with retrieval metrics output
- Optional CLI for single-expression retrieval

Removed from the runnable path:

- Web frontend
- FastAPI server
- Web-only scripts

## Setup

### 1. Enter the development shell

```sh
nix develop
```

All commands below are expected to run inside the `nix develop` shell.

### 2. Pull LFS data

```sh
git lfs pull
```

### 3. Initialize the database and import bundled data

```sh
./scripts/import-data.sh
```

This starts PostgreSQL through Docker, decompresses the bundled SQL dumps, and imports:

- `mathlib_filtered`
- `wl_encodings_new`

## Main Evaluation Workflow

Build the Lean helper and run batch retrieval evaluation on the imported `mathlib_filtered` table:

```sh
./scripts/run-eval.sh
```

This runs:

1. `./scripts/check-env.sh`
2. `lake build` in `tbps-be/Lean_tool`
3. `tbps-be/evaluate_mathlib.py`

Outputs are written in `tbps-be/`:

- `evaluation_results.csv`: per-query retrieval results
- `evaluation_metrics.json`: aggregated metrics such as `Recall@1/5/10`, `Precision@1/5/10`, `F1@1/5/10`, `nDCG@1/5/10`, and `MRR`

### Useful evaluation options

Run only part of the dataset:

```sh
./scripts/run-eval.sh --limit 100
./scripts/run-eval.sh --offset 500 --limit 100
```

Enable detailed per-theorem retrieval logs:

```sh
./scripts/run-eval.sh --verbose-targets
```

Write to custom output paths:

```sh
./scripts/run-eval.sh \
  --output-file my_results.csv \
  --metrics-file my_metrics.json
```

## Optional: Single-Expression CLI

For ad hoc retrieval on one Lean expression:

```sh
./scripts/run-cli.sh
```

You can then enter an expression such as:

```text
∀ (a b : Nat), a + b = b + a
```

## Optional: Environment Check Only

To verify commands, Docker, PostgreSQL, imported tables, and Python dependencies before running evaluation:

```sh
./scripts/check-env.sh
```

## Important Files

- `scripts/import-data.sh`: initialize PostgreSQL and import bundled SQL
- `scripts/check-env.sh`: verify commands, database state, and Python dependencies
- `scripts/build-lean.sh`: build the Lean helper executable
- `scripts/run-eval.sh`: main batch-evaluation entrypoint
- `tbps-be/evaluate_mathlib.py`: loops over `mathlib_filtered` and computes retrieval metrics
- `tbps-be/search_app/process_single.py`: core retrieval logic
- `tbps-be/search_app/WL/db_utils.py`: WL filtering and database access
- `tbps-be/Lean_tool`: Lean-side parser / exporter
