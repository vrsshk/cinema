import hashlib
import hmac
import os
import re
import secrets
from typing import Literal

from fastapi import Depends, HTTPException
from fastapi.security import HTTPBasic, HTTPBasicCredentials
from pydantic import BaseModel, SecretStr

security = HTTPBasic(auto_error=False)
ADMIN = "admin@cinema.local"


class Registration(BaseModel):
    model_config = {"extra": "forbid"}
    email: str
    password: SecretStr


class Account(Registration):
    role: Literal["viewer", "buyer", "admin"]


def digest(password, salt):
    return hashlib.pbkdf2_hmac("sha256", password.encode(), salt, 600000)


def install(app, db):
    def identify(creds: HTTPBasicCredentials = Depends(security)):
        if not creds:
            raise HTTPException(401, "Войдите в систему")
        email = creds.username.strip().lower()
        if email == ADMIN:
            if hmac.compare_digest(creds.password, os.environ["ADMIN_PASSWORD"]):
                return {"email": email, "role": "admin"}
        else:
            with db() as conn:
                row = conn.execute("SELECT * FROM cinema_users WHERE email=%s", (email,)).fetchone()
            if row and hmac.compare_digest(row["hash"], digest(creds.password, row["salt"])):
                return {"email": email, "role": row["role"]}
        raise HTTPException(401, "Неверные учётные данные")

    def buyer(user=Depends(identify)):
        if user["role"] == "viewer":
            raise HTTPException(403, "Требуется роль покупателя")
        return user["email"]

    @app.get("/me")
    def profile(user=Depends(identify)):
        return user

    def validate(data):
        email = data.email.strip().lower()
        password = data.password.get_secret_value()
        if email == ADMIN or not re.fullmatch(r"[a-z0-9._+-]{1,64}@[a-z0-9.-]{1,100}", email):
            raise HTTPException(400, "Недопустимый адрес")
        if not re.fullmatch(r"[!-~]{12,128}", password):
            raise HTTPException(400, "Пароль должен содержать 12–128 печатных ASCII-символов без пробелов")
        salt = secrets.token_bytes(16)
        return email, salt, digest(password, salt)

    @app.post("/register", status_code=201)
    def register(data: Registration):
        email, salt, hashed = validate(data)
        # Не присваиваем новому пользователю старые брони без учётной записи.
        with db() as conn:
            row = conn.execute("""INSERT INTO cinema_users(email, role, salt, hash)
                SELECT %s, 'buyer', %s, %s
                WHERE NOT EXISTS (SELECT 1 FROM bookings WHERE lower(trim(customer_email))=%s)
                ON CONFLICT(email) DO NOTHING RETURNING email""",
                (email, salt, hashed, email)).fetchone()
        if not row:
            raise HTTPException(409, "Адрес уже используется. Войдите или обратитесь к администратору.")
        return {"email": email, "role": "buyer"}

    @app.post("/users")
    def save(data: Account, user=Depends(identify)):
        if user["role"] != "admin":
            raise HTTPException(403, "Требуется администратор")
        email, salt, hashed = validate(data)
        with db() as conn:
            conn.execute("""INSERT INTO cinema_users(email, role, salt, hash) VALUES (%s,%s,%s,%s)
                ON CONFLICT(email) DO UPDATE SET role=excluded.role, salt=excluded.salt, hash=excluded.hash""",
                         (email, data.role, salt, hashed))
        return {"email": email, "role": data.role}

    return buyer
