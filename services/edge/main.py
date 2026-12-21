"""One worker: one sliding window per source address. Only nginx may reach /."""
import ipaddress
import os
import re
import time
from collections import deque
from urllib.parse import unquote

import httpx
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse, Response
from prometheus_client import Counter
from telemetry import instrument

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
instrument(app)

denied = Counter("cinema_blocks", "Requests rejected at perimeter", ["reason"])
blocked = [ipaddress.ip_network(x.strip()) for x in os.environ.get("DENY_CIDRS", "192.0.2.0/24").split(",") if x.strip()]
windows = {}
routes = [
    (r"/(?:index\.html|app\.js|style\.css)?", "front", ""),
    (r"/front/hello", "front", "/front"),
    (r"/api/catalog/(?:hello|movies|sessions(?:/\d+)?)", "balance:8080", "/api/catalog"),
    (r"/api/booking/(?:hello|me|register|users|sessions/\d+/seats|bookings(?:/\d+(?:/pay)?)?)", "booking:8000", "/api/booking"),
    (r"/api/notifier/hello", "notifier:8000", "/api/notifier"),
]


def admit(ip, now):
    if ip not in windows and len(windows) >= 10000:
        for key in list(windows):
            if windows[key][-1] <= now - 60:
                del windows[key]
        if len(windows) >= 10000:
            return False
    times = windows.setdefault(ip, deque())
    while times and times[0] <= now - 60:
        times.popleft()
    if len(times) >= 10:
        return False
    times.append(now)
    return True


def reject(reason, status, ip):
    denied.labels(reason).inc()
    print(f"SECURITY_BLOCK reason={reason} ip={ip}", flush=True)
    headers = {"Retry-After": "60"} if status == 429 else {}
    return JSONResponse({"detail": reason}, status, headers=headers)


@app.api_route("/{path:path}", methods=["GET","POST","DELETE","PUT","PATCH","OPTIONS","HEAD","TRACE"])
async def proxy(request: Request, path: str):
    ip = ipaddress.ip_address(request.headers["x-real-ip"])
    if any(ip in net for net in blocked):
        return reject("ACL", 403, ip)
    if not admit(ip, time.monotonic()):
        return reject("Лимит 10 запросов в минуту", 429, ip)
    if request.method not in ("GET", "POST", "DELETE"):
        return reject("Метод запрещён", 405, ip)
    if request.method == "POST" and request.headers.get("content-type","").split(";")[0].strip().lower() != "application/json":
        return reject("Требуется JSON", 415, ip)
    if request.url.query or unquote(path) != path:
        return reject("Недопустимый URI", 403, ip)
    if path == "hello":
        return {"service":"gateway","message":"Привет от gateway"}
    for pattern, host, prefix in routes:
        if re.fullmatch(pattern, "/" + path):
            target = ("/" + path).removeprefix(prefix)
            headers = {k:v for k,v in request.headers.items() if k in ("content-type","authorization") and host == "booking:8000"}
            try:
                async with httpx.AsyncClient(timeout=40, trust_env=False) as client:
                    result = await client.request(request.method, "http://" + host + target,
                                                  headers=headers, content=await request.body())
            except httpx.HTTPError:
                return reject("Сервис недоступен", 502, ip)
            return Response(result.content, result.status_code, headers={
                k:v for k,v in result.headers.items() if k in ("content-type","x-replica")})
    return reject("Путь запрещён", 403, ip)
