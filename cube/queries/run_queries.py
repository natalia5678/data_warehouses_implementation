#!/usr/bin/env python3
"""Runs every saved Cube query (cube/queries/q*.json) through the Cube REST API and saves the results.

The same JSON can be pasted into Cube Playground (http://localhost:4000 -> Playground -> "JSON Query" / the query editor)
for the presentation. The script only proves that each query works on the loaded warehouse.

    python cube/queries/run_queries.py                    # all queries
    python cube/queries/run_queries.py q09                # only the queries whose file name starts with q09

Output: cube/queries/results/<query>.json  (rows returned by Cube + the SQL Cube generated)
Exit code 1 if a query fails or returns no rows. Standard library only; Cube must run in dev mode (docker-compose.yml).
"""
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

API = "http://localhost:4000/cubejs-api/v1"
HERE = Path(__file__).resolve().parent
OUT = HERE / "results"


def call(endpoint, query):
    """POST a query; Cube answers 'Continue wait' while it is still computing - ask again."""
    body = json.dumps({"query": query}).encode()
    for _ in range(60):
        req = urllib.request.Request(f"{API}/{endpoint}", data=body, headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                data = json.load(r)
        except urllib.error.HTTPError as e:
            data = json.load(e)
        if data.get("error") == "Continue wait":
            time.sleep(1)
            continue
        return data
    return {"error": "timeout waiting for Cube"}


def main():
    prefix = sys.argv[1] if len(sys.argv) > 1 else ""
    files = sorted(p for p in HERE.glob("q*.json") if p.name.startswith(prefix))
    if not files:
        sys.exit(f"No query files matching '{prefix}' in {HERE}")
    OUT.mkdir(exist_ok=True)
    failed = 0
    for f in files:
        query = json.loads(f.read_text(encoding="utf-8"))
        res = call("load", query)
        if "error" in res:
            failed += 1
            print(f"  FAIL  {f.stem}: {res['error']}")
            continue
        rows = res.get("data", [])
        sql = call("sql", query).get("sql", {}).get("sql", [None])[0]
        (OUT / f.name).write_text(json.dumps({"query": query, "rows": rows, "sql": sql}, indent=2), encoding="utf-8")
        status = "ok  " if rows else "EMPTY"
        failed += 0 if rows else 1
        print(f"  {status}  {f.stem}: {len(rows)} rows")
        for r in rows[:6]:
            print("          " + ", ".join(f"{k.split('.')[-1]}={v}" for k, v in r.items()))
    print(f"\n{len(files) - failed}/{len(files)} queries OK, results in {OUT}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
