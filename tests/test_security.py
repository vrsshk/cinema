import os
import sys
import unittest
from pathlib import Path
from unittest.mock import patch
from fastapi import FastAPI
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "services"))
from edge import main
from booking.accounts import install, ADMIN

class Gateway(unittest.TestCase):
    def setUp(self):
        main.windows.clear()
        self.client = TestClient(main.app, headers={"x-real-ip":"127.0.0.1"})

    def test_limit(self):
        for i in range(10):
            self.assertEqual(self.client.get("/hello").status_code, 200)
        self.assertEqual(self.client.get("/hello").status_code, 429)
        self.assertTrue(main.admit("elsewhere", 10))
        self.assertTrue(main.admit("127.0.0.1", main.time.monotonic()+60))

    def test_filters(self):
        self.assertEqual(self.client.get("/hello", headers={"x-real-ip":"192.0.2.1"}).status_code,403)
        self.assertEqual(self.client.put("/hello").status_code,405)
        self.assertEqual(self.client.post("/api/booking/bookings",content="abc").status_code,415)
        self.assertEqual(self.client.get("/api/catalog/metrics").status_code,403)
        self.assertIn("cinema_blocks_total",self.client.get("/metrics").text)

    def test_proxy(self):
        async def service(client, method, url, headers, content):
            self.assertEqual(url,"http://balance:8080/sessions")
            self.assertNotIn("authorization",headers)
            return main.httpx.Response(200,json=[1],headers={"X-Replica":"catalog"})
        with patch.object(main.httpx.AsyncClient,"request",service):
            response=self.client.get("/api/catalog/sessions",auth=("test","test"))
            self.assertEqual(response.json(),[1])
            self.assertEqual(response.headers["x-replica"],"catalog")


class Roles(unittest.TestCase):
    def test_signup(self):
        from contextlib import nullcontext
        from unittest.mock import MagicMock
        app = FastAPI()
        conn = MagicMock()
        install(app, lambda: nullcontext(conn))
        client = TestClient(app)
        data = dict(email="Buyer@example.org", password="random-test-pass")
        for change, code in [({"role":"admin"},422), ({"email":ADMIN.upper()},400),
                             ({"password":"short"},400), ({"email":"bad"},400)]:
            self.assertEqual(client.post("/register",json={**data,**change}).status_code,code)
        conn.execute.assert_not_called()
        response = client.post("/register", json=data)
        self.assertEqual(response.status_code,201)
        self.assertEqual(response.json(),dict(email="buyer@example.org",role="buyer"))
        conn.execute.return_value.fetchone.return_value = None
        self.assertEqual(client.post("/register", json=data).status_code,409)

    def test_roles(self):
        from contextlib import nullcontext
        from unittest.mock import MagicMock
        app=FastAPI()
        conn=MagicMock()
        buyer=install(app,lambda:nullcontext(conn))
        from fastapi import Depends
        @app.get("/purchase")
        def purchase(email=Depends(buyer)):
            return email
        client=TestClient(app)
        data=dict(email="test@example.org",password="test-only-secret",role="viewer")
        login=(data["email"],data["password"])
        self.assertEqual(client.get("/purchase").status_code,401)
        with patch.dict(os.environ,ADMIN_PASSWORD="local-test"):
            self.assertEqual(client.post("/users",auth=(ADMIN,"local-test"),json=data).status_code,200)
        email, role, salt, hashed=conn.execute.call_args.args[1]
        row=dict(role=role,salt=salt,hash=hashed)
        conn.execute.return_value.fetchone.return_value=row
        self.assertNotEqual(hashed,login[1].encode())
        self.assertEqual(client.get("/purchase",auth=(email,"wrong")).status_code,401)
        self.assertEqual(client.get("/purchase",auth=login).status_code,403)
        row["role"]="buyer"
        self.assertEqual(client.get("/purchase",auth=login).json(),email)
        self.assertEqual(client.post("/users",auth=login,json=data).status_code,403)

if __name__=="__main__":
    unittest.main()
