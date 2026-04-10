import argparse
import json
import math
from pathlib import Path


def parse_args():
    parser = argparse.ArgumentParser(
        description="Batch evaluation for theorem retrieval on mathlib_filtered"
    )
    parser.add_argument(
        "--limit",
        type=int,
        default=None,
        help="Only evaluate the first N theorems (default: all)",
    )
    parser.add_argument(
        "--offset",
        type=int,
        default=0,
        help="Skip the first N theorems before evaluation",
    )
    parser.add_argument(
        "--output-file",
        type=str,
        default="evaluation_results.csv",
        help="CSV file to write per-query retrieval results",
    )
    parser.add_argument(
        "--metrics-file",
        type=str,
        default="evaluation_metrics.json",
        help="JSON file to write aggregated metrics",
    )
    parser.add_argument(
        "--verbose-targets",
        action="store_true",
        help="Print detailed retrieval output for every evaluated theorem",
    )
    return parser.parse_args()


def load_targets(limit: int | None, offset: int):
    import psycopg2

    from search_app.WL_embedding.db_utils import DB_CONFIG

    conn = psycopg2.connect(**DB_CONFIG)
    try:
        with conn.cursor() as cur:
            if limit is None:
                cur.execute(
                    """
                    SELECT name, expr_cse_json, statement_str
                    FROM mathlib_filtered
                    WHERE expr_cse_json != 'null'
                    ORDER BY id
                    OFFSET %s
                    """,
                    (offset,),
                )
            else:
                cur.execute(
                    """
                    SELECT name, expr_cse_json, statement_str
                    FROM mathlib_filtered
                    WHERE expr_cse_json != 'null'
                    ORDER BY id
                    LIMIT %s OFFSET %s
                    """,
                    (limit, offset),
                )
            return cur.fetchall()
    finally:
        conn.close()


def normalize_expr_json(expr_json):
    from search_app.myexpr import deserialize_expr

    if expr_json is None or expr_json == "null":
        return None
    if isinstance(expr_json, str):
        expr_json = json.loads(expr_json)
    return deserialize_expr(expr_json)


def compute_metrics(all_ranks):
    total_queries = len(all_ranks)
    k_values = [1, 5, 10]
    metrics = {"total_queries": total_queries}

    if total_queries == 0:
        for k in k_values:
            metrics[f"recall@{k}"] = 0.0
            metrics[f"precision@{k}"] = 0.0
            metrics[f"f1@{k}"] = 0.0
            metrics[f"ndcg@{k}"] = 0.0
        metrics["mrr"] = 0.0
        return metrics

    for k in k_values:
        recall_sum = 0.0
        precision_sum = 0.0
        f1_sum = 0.0
        ndcg_sum = 0.0
        for _, rank in all_ranks:
            if rank <= k:
                recall_sum += 1.0
                precision_sum += 1.0 / k
                f1_sum += 2 * (1.0 / k) / (1 + 1.0 / k)
                ndcg_sum += 1.0 / (math.log2(rank + 1))
        metrics[f"recall@{k}"] = recall_sum / total_queries
        metrics[f"precision@{k}"] = precision_sum / total_queries
        metrics[f"f1@{k}"] = f1_sum / total_queries
        metrics[f"ndcg@{k}"] = ndcg_sum / total_queries

    metrics["mrr"] = sum(1.0 / rank for _, rank in all_ranks) / total_queries
    return metrics


def print_metrics(metrics):
    print("\n=== Retrieval Metrics ===")
    print(f"Total queries: {metrics['total_queries']}")
    for k in [1, 5, 10]:
        print(f"Recall@{k}: {metrics[f'recall@{k}']:.4f}")
        print(f"Precision@{k}: {metrics[f'precision@{k}']:.4f}")
        print(f"F1@{k}: {metrics[f'f1@{k}']:.4f}")
        print(f"nDCG@{k}: {metrics[f'ndcg@{k}']:.4f}")
    print(f"MRR: {metrics['mrr']:.4f}")


def reset_output_file(path: Path):
    if path.exists():
        path.unlink()


def main():
    args = parse_args()

    from tqdm import tqdm

    from search_app.process_single import process_single_prop

    output_path = Path(args.output_file)
    metrics_path = Path(args.metrics_file)

    reset_output_file(output_path)
    if metrics_path.exists():
        metrics_path.unlink()

    targets = load_targets(args.limit, args.offset)
    print(f"Loaded {len(targets)} target theorems from mathlib_filtered.")

    all_ranks = []
    for index, (target_name, expr_cse_json, statement_str) in enumerate(
        tqdm(targets, desc="Evaluating", unit="thm"), start=1
    ):
        target_expr = normalize_expr_json(expr_cse_json)
        if target_expr is None:
            continue

        if args.verbose_targets:
            print(f"[{index}/{len(targets)}] Evaluating {target_name}")
            print(statement_str[:120])

        target_rank = process_single_prop(
            target_name,
            target_expr,
            str(output_path),
            verbose=args.verbose_targets,
        )
        all_ranks.append((target_name, target_rank))

    metrics = compute_metrics(all_ranks)
    metrics_path.write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    print_metrics(metrics)
    print(f"\nSaved per-query results to {output_path}")
    print(f"Saved aggregated metrics to {metrics_path}")


if __name__ == "__main__":
    main()
