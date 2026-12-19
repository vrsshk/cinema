"""Run from the internal edge container. Bounded demo, dedicated catalog endpoint."""
import sys
import collections
import concurrent.futures
import json
import time
import urllib.request


PODS = "--pods" in sys.argv
URL = "http://10.77.18.5:8080/hello" if PODS else "http://balance:8080/sessions"


def once(_):
    start = time.perf_counter()
    try:
        with urllib.request.urlopen(URL, timeout=5) as r:
            assert json.load(r)
            return r.headers["X-Replica"], time.perf_counter() - start
    except Exception:
        return "error", time.perf_counter() - start


if __name__ == "__main__":
    start = time.perf_counter()
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        results = list(pool.map(once, range(200)))
    elapsed = time.perf_counter() - start
    counts = collections.Counter(k for k, _ in results)
    times = sorted(t for _, t in results)
    print(json.dumps(dict(requests=len(results), concurrency=8, distribution=counts,
                          rps=round(len(results)/elapsed, 1), p95_ms=round(times[189]*1000, 2))))
    expected = {"front-a", "front-b"} if PODS else {"catalog", "catalog2"}
    if set(counts) != expected:
        raise SystemExit("Expected both replicas and zero errors")
