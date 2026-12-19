"""Run against the HTTPS entry point from a quiet IP. Uses one free seat."""
import base64
import json
import os
import ssl
import time
from urllib.request import Request, urlopen
from urllib.error import HTTPError

base = "https://localhost:" + os.getenv("GATEWAY_PORT", "8443")
context = ssl.create_default_context(cafile="tls/server.crt")
admin = "admin@cinema.local:" + os.environ["ADMIN_PASSWORD"]


def call(path, method="GET", data=None, expected=200, account=None):
    headers = {"Content-Type": "application/json"}
    if account:
        headers["Authorization"] = "Basic " + base64.b64encode(account.encode()).decode()
    request = Request(base + "/api/" + path, method=method, headers=headers,
                      data=json.dumps(data).encode() if data is not None else None)
    try:
        response = urlopen(request, context=context, timeout=50)
    except HTTPError as exc:
        response = exc
    with response:
        print(method, path, response.status)
        if response.status != expected:
            raise RuntimeError(response.read().decode()[:250])
        return json.load(response)


if __name__ == "__main__":
    import secrets
    email = "test-" + secrets.token_hex(5) + "@example.org"
    password = secrets.token_hex(16)
    buyer = email + ":" + password
    call("booking/users", "POST", dict(email=email,password=password,role="buyer"), account=admin)
    session = call("catalog/sessions")[0]["id"]
    seats = call(f"booking/sessions/{session}/seats")
    taken = {(t["row"], t["seat"]) for t in seats["taken"]}
    row, seat = next((r, s) for r in range(1, seats["rows"]+1)
                     for s in range(1, seats["seats_per_row"]+1) if (r,s) not in taken)
    item = dict(session_id=session, row=row, seat=seat, customer_name="Smoke test")
    path = "booking/bookings"
    first = call(path, "POST", item, 201, buyer)["id"]
    call(f"{path}/{first}", "DELETE", expected=404, account=admin)
    call(f"{path}/{first}", "DELETE", account=buyer)
    second = call(path, "POST", item, 201, buyer)["id"]
    call(f"{path}/{second}/pay", "POST", account=buyer)
    for delay in (2, 5):
        time.sleep(delay)
        rows = call(path, account=buyer)
        if any(b["id"] == second and b["ticket_code"] for b in rows):
            print("OK: получен билет, чужая отмена запрещена")
            break
    else:
        raise RuntimeError("Нет билета от notifier")
