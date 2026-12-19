import time
from fastapi.responses import Response
from prometheus_client import Counter, Histogram, generate_latest, CONTENT_TYPE_LATEST


def instrument(app):
    requests = Counter("cinema_requests", "Completed HTTP requests", ["status"])
    for code in (401,403,405,415,429):
        requests.labels(str(code))
    latency = Histogram("cinema_duration_seconds", "HTTP latency")

    @app.get("/metrics", include_in_schema=False)
    def metrics():
        return Response(generate_latest(), headers={"Content-Type": CONTENT_TYPE_LATEST})

    @app.middleware("http")
    async def record(request, call_next):
        if request.url.path == "/metrics":
            return await call_next(request)
        start = time.monotonic()
        status = 500
        try:
            response = await call_next(request)
            status = response.status_code
            return response
        finally:
            requests.labels(str(status)).inc()
            latency.observe(time.monotonic() - start)
