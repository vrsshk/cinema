"""Confirm GELF delivery for each Compose service and inspect alert history."""
import json
import subprocess
import sys


def search(index, body):
    result = subprocess.run(
        ["docker", "exec", "-i", "cinema-elasticsearch", "curl", "-fsS",
         "-H", "Content-Type: application/json", "--data-binary", "@-",
         f"http://localhost:9200/cinema-{index}-*/_search?allow_no_indices=true"],
        input=json.dumps(body), text=True, capture_output=True, check=True)
    return json.loads(result.stdout)


services = set(subprocess.check_output(
    ["docker", "compose", "config", "--services"], text=True).split())
buckets = search("container", {"size": 0, "aggs": {
    "tags": {"terms": {"field": "tag.keyword", "size": 100}}}})["aggregations"]["tags"]["buckets"]
received = {b["key"] for b in buckets}
print(f"ELK: {len(services & received)}/{len(services)} сервисов за время хранения журналов")
if services - received:
    print("Нет событий:", *sorted(services - received))

events = search("notification", {"size": 100, "_source": ["alarm", "severity", "status"],
    "sort": [{"@timestamp": {"order": "desc", "unmapped_type": "date"}}]})["hits"]["hits"]
states = {(e["_source"].get("alarm", "-"), e["_source"].get("severity", "-"),
           e["_source"].get("status", "-")) for e in events}
for state in sorted(states):
    print(*state)
if "--alerts" in sys.argv:
    expected = {("CinemaServiceDown", "critical", "firing"),
                ("CinemaSecurityWarning", "warning", "firing")}
    if expected - states:
        sys.exit("Проведите проверки WAF и сбоя catalog2, см. docs/final.md")
if services - received:
    sys.exit("Повторите после появления логов всех сервисов")
