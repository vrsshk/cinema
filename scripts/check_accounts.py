"""One minute without other requests from this IP. Creates two test accounts."""
import secrets
from smoke import call, admin


def check():
    email = "signup-" + secrets.token_hex(7) + "@example.org"
    password = secrets.token_hex(16)
    auth = email + ":" + password
    data = dict(email=email, password=password)
    path = "booking/register"
    call(path, "POST", dict(data, role="admin"), 422)
    call(path, "POST", dict(data, email="ADMIN@cinema.local"), 400)
    result = call(path, "POST", data, 201)
    if result != {"role": "buyer", "email": email}:
        raise RuntimeError("Неверный профиль")
    call(path, "POST", dict(email=email.upper(), password=secrets.token_hex(16)), 409)
    profile = call("booking/me", account=auth)
    if profile != result:
        raise RuntimeError("Изменились права")
    call("booking/users", "POST", dict(data, role="admin"), 403, auth)
    viewer = "view-" + email
    call("booking/users", "POST", dict(data, email=viewer, role="viewer"), account=admin)
    call(path, "POST", dict(data, email=viewer), 409)
    call("booking/bookings", account=viewer + ":" + password, expected=403)
    call("booking/bookings", expected=401)
    print("OK — регистрация, повтор, роли и запрет анонимного доступа")


if __name__ == "__main__":
    check()
