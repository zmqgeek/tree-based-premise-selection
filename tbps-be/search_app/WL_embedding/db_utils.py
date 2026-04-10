"""数据库访问辅助函数。

这部分主要服务于 WL 编码的预处理和评测时的数据读取。
"""

import psycopg2
import json

DB_CONFIG = {
    "host": "127.0.0.1",
    "port": 8923,
    "database": "mathlib_db",
    "user": "postgres",
    "password": "password",
}


def connect_to_db(config=DB_CONFIG):
    """按默认配置连接本地 PostgreSQL。"""
    try:
        conn = psycopg2.connect(**config)
        return conn
    except Exception as e:
        print(f"Failed to connect to database: {e}")
        return None


def fetch_theorems_batch(conn, table_name, offset, batch_size):
    """按批拉取 theorem 名称和表达式 JSON。"""
    try:
        cur = conn.cursor()
        query = f"""
            SELECT name, expr_cse_json
            FROM {table_name}
            WHERE expr_cse_json != 'null'
            ORDER BY name
            LIMIT %s OFFSET %s
        """
        cur.execute(query, (batch_size, offset))
        theorems = cur.fetchall()
        cur.close()
        return theorems
    except Exception as e:
        print(f"Batch extraction theorem failed (offset {offset}): {e}")
        return []


def create_wl_table(conn):
    """创建存储 WL 编码的旧表结构。"""
    try:
        cur = conn.cursor()
        cur.execute(
            """
            CREATE TABLE IF NOT EXISTS wl_encodings (
                theorem_name VARCHAR PRIMARY KEY,
                wl_encoding JSONB,
                tree_depth INTEGER
            )
        """
        )
        conn.commit()
        print("Successfully created the wl_encodings table")
        cur.close()
    except Exception as e:
        print(f"Create table failed: {e}")


def store_wl_encoding(conn, theorem_name, wl_encoding, tree_depth):
    """把单条 theorem 的 WL 编码写入数据库。"""
    try:
        cur = conn.cursor()
        serialized_encoding = json.dumps(wl_encoding)
        cur.execute(
            """
            INSERT INTO wl_encodings (theorem_name, wl_encoding, tree_depth)
            VALUES (%s, %s, %s)
            ON CONFLICT (theorem_name) DO UPDATE SET wl_encoding = %s, tree_depth = %s
        """,
            (
                theorem_name,
                serialized_encoding,
                tree_depth,
                serialized_encoding,
                tree_depth,
            ),
        )
        conn.commit()
        cur.close()
    except Exception as e:
        print(f"WL encoding of storage theorem {theorem_name} failed: {e}")
