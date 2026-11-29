"""Проверка посредника на заглушке TM API.

Заглушка проверяет подпись так же, как Такси-Мастер: MD5(параметры + ключ).
"""
import hashlib
import json
import os
import tempfile

os.environ["TM_SECRET"] = "test-secret"
os.environ["JWT_SECRET"] = "x" * 40
os.environ["ALLOWED_PHONES"] = "998998998525"
os.environ["TARIFF_IDS"] = "46,3"
os.environ["TARIFF_LABELS"] = "46=Ekonom|spark"
os.environ["DB_PATH"] = os.path.join(tempfile.mkdtemp(), "orders.db")

import httpx  # noqa: E402
import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402
from app.tm import TMClient  # noqa: E402

SECRET = "test-secret"
calls: list[tuple[str, object]] = []


def fake_tm(request: httpx.Request) -> httpx.Response:
    name = request.url.path.rsplit("/", 1)[-1]
    signed = request.url.query.decode() if request.method == "GET" else request.content.decode()
    expected = hashlib.md5((signed + SECRET).encode()).hexdigest()
    if request.headers.get("Signature") != expected:
        return httpx.Response(200, json={"code": 2, "descr": "Signature error", "data": {}})

    def ok(data):
        return httpx.Response(200, json={"code": 0, "descr": "OK", "data": data})

    if name == "ping":
        return ok({})
    if name == "get_tariffs_list":
        return ok({"tariffs": [
            {"id": 2, "name": "Старт день", "is_active": False},
            {"id": 3, "name": "Комфорт день", "is_active": True},
            {"id": 46, "name": "Бўка", "is_active": True},
        ]})
    if name == "calc_order_cost2":
        body = json.loads(request.content)
        calls.append((name, body))
        return ok({"sum": 6800 if body["tariff_id"] == 46 else 9000})
    if name == "create_order2":
        calls.append((name, json.loads(request.content)))
        return ok({"order_id": 225686})
    if name == "get_order_state":
        assert request.url.params["order_id"] == "225686"
        return ok({"order_id": 225686, "state_id": 7, "state_kind": "driver_assigned",
                   "car_mark": "Chevrolet", "car_model": "Cobalt", "car_color": "белый",
                   "car_number": "01A123BC", "total_sum": 6800,
                   "crew_coords": {"lat": 40.81, "lon": 69.2}})
    if name == "change_order_state":
        calls.append((name, request.content.decode()))
        return ok({"order_id": 225686, "new_state": 34})
    return httpx.Response(200, json={"code": 1, "descr": "Unknown", "data": {}})


@pytest.fixture()
def client():
    app.state.tm = TMClient("127.0.0.1", 9089, SECRET, "auto",
                            transport=httpx.MockTransport(fake_tm))
    calls.clear()
    with TestClient(app) as c:
        yield c
    app.state.tm = None


def auth(client) -> dict[str, str]:
    token = client.post("/api/login", json={"phone": "+998 99 899-85-25"}).json()["token"]
    return {"Authorization": f"Bearer {token}"}


ROUTE = {"src": {"lat": 40.811848, "lon": 69.205452, "text": "Bozor"},
         "dst": {"lat": 40.82, "lon": 69.2}}


def test_login_only_for_allowed_numbers(client):
    assert client.post("/api/login", json={"phone": "998901112233"}).status_code == 403
    assert client.post("/api/login", json={"phone": "998998998525"}).status_code == 200


def test_everything_needs_token(client):
    assert client.post("/api/quote", json=ROUTE).status_code == 401
    assert client.post("/api/orders", json={**ROUTE, "tariff_id": 46}).status_code == 401
    assert client.get("/api/orders/225686").status_code == 401


def test_health_checks_signature(client):
    assert client.get("/api/health").json() == {"ok": True}


def test_quote_returns_allowed_active_tariffs(client):
    r = client.post("/api/quote", json=ROUTE, headers=auth(client))
    assert r.status_code == 200
    assert r.json()["tariffs"] == [
        {"tariff_id": 46, "name": "Ekonom", "car": "spark", "sum": 6800},
        {"tariff_id": 3, "name": "Комфорт день", "car": "", "sum": 9000},
    ]
    assert calls[0][1]["analyze_route"] is True
    assert calls[0][1]["phone"] == "998998998525"


def test_order_lifecycle(client):
    headers = auth(client)
    r = client.post("/api/orders", json={**ROUTE, "tariff_id": 46, "comment": "у ворот"},
                    headers=headers)
    assert r.json() == {"order_id": 225686}
    sent = calls[-1][1]
    assert sent["phone"] == "998998998525"
    assert sent["crew_group_id"] == 2 and sent["is_prior"] is False
    assert sent["addresses"][0] == {"address": "Bozor", "lat": 40.811848, "lon": 69.205452}
    assert sent["addresses"][1]["address"] == "Точка на карте (назначение)"
    assert sent["comment"] == "[Приложение] у ворот"

    status = client.get("/api/orders/225686", headers=headers).json()
    assert status["state_kind"] == "driver_assigned"
    assert status["car"] == "белый Chevrolet Cobalt"
    assert status["car_number"] == "01A123BC"
    assert status["crew"] == {"lat": 40.81, "lon": 69.2}

    assert client.post("/api/orders/225686/cancel", headers=headers).json() == {"ok": True}
    assert calls[-1] == ("change_order_state", "order_id=225686&new_state=34")


def test_foreign_tariff_and_foreign_order_rejected(client):
    headers = auth(client)
    assert client.post("/api/orders", json={**ROUTE, "tariff_id": 5},
                       headers=headers).status_code == 400
    # заказ, который создавал не этот номер
    assert client.get("/api/orders/999", headers=headers).status_code == 404
    assert client.post("/api/orders/999/cancel", headers=headers).status_code == 404


def test_wrong_secret_is_reported(client):
    app.state.tm = TMClient("127.0.0.1", 9089, "wrong", "https",
                            transport=httpx.MockTransport(fake_tm))
    assert client.get("/api/health").status_code == 502


def test_health_explains_unreachable_tm(client):
    def dead(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("connection refused")

    app.state.tm = TMClient("127.0.0.1", 9089, SECRET, "auto",
                            transport=httpx.MockTransport(dead))
    r = client.get("/api/health")
    assert r.status_code == 503
    assert r.json()["ok"] is False and "ConnectError" in r.json()["reason"]


def test_falls_back_to_http_when_https_answer_is_not_json(client):
    def mixed(request: httpx.Request) -> httpx.Response:
        if request.url.scheme == "https":
            return httpx.Response(400, text="Bad Request")
        return fake_tm(request)

    app.state.tm = TMClient("127.0.0.1", 9089, SECRET, "auto",
                            transport=httpx.MockTransport(mixed))
    assert client.get("/api/health").json() == {"ok": True}
