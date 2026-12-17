"""Проверка посредника на заглушке TM API.

Заглушка проверяет подпись так же, как Такси-Мастер: MD5(параметры + ключ).
"""
import hashlib
import json
import os
import tempfile

os.environ["TM_SECRET"] = "test-secret"
os.environ["JWT_SECRET"] = "x" * 40
os.environ["ALLOWED_PHONES"] = "998998998525,998901234567"
os.environ["TEST_USERS"] = "998998998525:test-parol-1"
os.environ["SMS_PROVIDER"] = "tm"
os.environ["TARIFF_IDS"] = "46,3"
os.environ["TARIFF_LABELS"] = "46=Ekonom|spark"
os.environ["DB_PATH"] = os.path.join(tempfile.mkdtemp(), "orders.db")

import httpx  # noqa: E402
import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402
from app.tm import TMClient  # noqa: E402
from app.config import settings  # noqa: E402

SECRET = "test-secret"
calls: list[tuple[str, object]] = []


flags: dict[str, str] = {}


def fake_tm(request: httpx.Request) -> httpx.Response:
    name = request.url.path.rsplit("/", 1)[-1]
    signed = request.url.query.decode() if request.method == "GET" else request.content.decode()
    expected = hashlib.md5((signed + SECRET).encode()).hexdigest()
    if request.headers.get("Signature") != expected:
        return httpx.Response(200, json={"code": 2, "descr": "Signature error", "data": {}})

    def ok(data):
        return httpx.Response(200, json={"code": 0, "descr": "OK", "data": data})

    if name == "send_sms":
        calls.append((name, request.content.decode()))
        return ok({})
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
        if flags.get("create") == "timeout":
            raise httpx.ReadTimeout("TM is slow", request=request)
        if flags.get("create") == "duplicate":
            return httpx.Response(200, json={"code": 102, "descr": "Duplicate order", "data": {}})
        return ok({"order_id": 225686})
    if name == "get_order_state":
        if request.url.params["order_id"] != "225686":
            return httpx.Response(200, json={"code": 100, "descr": "Order not found", "data": {}})
        return ok({"order_id": 225686, "state_id": 7, "state_kind": "driver_assigned",
                   "car_mark": "Chevrolet", "car_model": "Cobalt", "car_color": "белый",
                   "car_number": "01A123BC", "total_sum": 6800, "driver_id": 7,
                   "phone": "998998998525", "source": "Bozor", "destination": "Shifoxona",
                   "source_lat": 40.8118, "source_lon": 69.2055,
                   "start_time": "20261203013000",
                   "crew_coords": {"lat": 40.81, "lon": 69.2}})
    if name == "get_order_states_list":
        return ok({"order_states": [{"id": 4, "name": "Выполнен", "state_type": "finished"},
                                    {"id": 34, "name": "Клиент отказался", "state_type": "aborted"}]})
    if name == "get_addresses_like2":
        assert request.url.params["address"] == "shif"
        return ok({"addresses": [
            {"point": "Tuman shifoxonasi", "street": "Mustaqillik", "house": "12", "city": "Bo'ka",
             "coords": {"lat": 40.82, "lon": 69.2}},
            {"street": "Shifokorlar", "house": "", "city": "Bo'ka", "coords": {"lat": 0, "lon": 0}},
        ]})
    if name == "find_nearest_address":
        return ok({"street": "Navoiy", "house": "5", "city": "Bo'ka",
                   "coords": {"lat": 40.81, "lon": 69.2}})
    if name == "get_driver_info":
        return ok({"driver_id": 7, "name": "Karimov Akmal Rustamovich",
                   "mobile_phone": "998901112233"})
    if name == "get_crews_coords":
        return ok({"crews_coords": [
            {"crew_id": 1, "lat": 40.812, "lon": 69.206, "direction": 90, "state_kind": "waiting"},
            {"crew_id": 2, "lat": 40.813, "lon": 69.207, "direction": 0, "state_kind": "on_order"},
            {"crew_id": 3, "lat": 41.3, "lon": 69.3, "direction": 0, "state_kind": "waiting"},
        ]})
    if name == "get_current_orders":
        return ok({"orders": [{"order_id": 777, "is_prior": False}]})
    if name == "get_finished_orders":
        assert request.url.params["phone"] == "998998998525"
        return ok({"orders": [
            {"id": 100, "state_id": 4, "finish_time": "20261128220509", "source": "SQB BANK",
             "destination": "Bozor", "total_sum": 6800},
            {"id": 101, "state_id": 34, "finish_time": "20261129101500", "source": "Uy",
             "destination": "", "total_sum": 0},
        ]})
    if name == "analyze_phone":
        return ok({"phone_type": "client", "id": 55})
    if name == "get_client_info":
        return ok({"client_id": 55, "name": "muzaffar aka", "bonus_balance": 5433.3})
    if name == "save_client_feed_back":
        calls.append((name, json.loads(request.content)))
        return ok({})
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
    token = client.post("/api/login/verify", json={
        "phone": "+998 99 899-85-25", "name": "Ali", "code": "test-parol-1"}).json()["token"]
    return {"Authorization": f"Bearer {token}"}


ROUTE = {"src": {"lat": 40.811848, "lon": 69.205452, "text": "Bozor"},
         "dst": {"lat": 40.82, "lon": 69.2}}


def test_login_only_for_allowed_numbers(client):
    r = client.post("/api/login/start", json={"phone": "998901112233", "name": "Ali"})
    assert r.status_code == 403
    r = client.post("/api/login/start", json={"phone": "998998998525", "name": "Ali"})
    assert r.json() == {"method": "password"}


def test_test_user_needs_right_password(client):
    body = {"phone": "998998998525", "name": "Ali", "code": "wrong-parol"}
    assert client.post("/api/login/verify", json=body).status_code == 401
    body["code"] = "test-parol-1"
    assert client.post("/api/login/verify", json=body).status_code == 200


def sms_code() -> str:
    from urllib.parse import parse_qs
    text = parse_qs([c for c in calls if c[0] == "send_sms"][-1][1])["message"][0]
    return text.rsplit(" ", 1)[-1]


def test_sms_login(client):
    who = {"phone": "998901234567", "name": "Vali"}
    assert client.post("/api/login/start", json=who).json()["method"] == "sms"
    code = sms_code()
    assert len(code) == 6 and code.isdigit()
    wrong = "000000" if code != "000000" else "111111"
    assert client.post("/api/login/verify", json={**who, "code": wrong}).status_code == 401
    r = client.post("/api/login/verify", json={**who, "code": code})
    assert r.status_code == 200 and r.json()["phone"] == "998901234567"
    # код одноразовый
    assert client.post("/api/login/verify", json={**who, "code": code}).status_code == 401


def test_sms_code_dies_after_five_wrong_tries(client):
    who = {"phone": "998901234567", "name": "Vali"}
    client.post("/api/login/start", json=who)
    code = sms_code()
    wrong = "000000" if code != "000000" else "111111"
    for _ in range(5):
        assert client.post("/api/login/verify", json={**who, "code": wrong}).status_code == 401
    assert client.post("/api/login/verify", json={**who, "code": code}).status_code == 401


def test_sms_requests_are_limited_per_phone(client):
    who = {"phone": "998901234567", "name": "Vali"}
    codes = [client.post("/api/login/start", json=who).status_code for _ in range(4)]
    assert codes == [200, 200, 200, 429]


def test_ip_limit(client):
    codes = {client.get("/api/health").status_code for _ in range(settings.ip_limit_per_min + 5)}
    assert 429 in codes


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
        {"tariff_id": 46, "name": "Ekonom", "car": "spark", "sum": 6800, "min": False},
        {"tariff_id": 3, "name": "Комфорт день", "car": "", "sum": 9000, "min": False},
    ]
    # расстояние считаем сами: ~1 км по прямой × 1,3
    assert calls[0][1]["analyze_route"] is False
    assert 1.0 < calls[0][1]["distance_city"] < 1.6
    assert r.json()["distance_km"] == calls[0][1]["distance_city"]
    assert calls[0][1]["phone"] == "998998998525"


def test_quote_without_destination(client):
    # «Ketdik»: пункта B нет — цена подачи по нулевому расстоянию
    r = client.post("/api/quote", json={"src": ROUTE["src"]}, headers=auth(client))
    assert r.status_code == 200
    assert r.json()["open"] is True
    assert all(t["min"] is True for t in r.json()["tariffs"])
    assert calls[0][1]["distance_city"] == 0
    assert calls[0][1]["dest_lat"] == ROUTE["src"]["lat"]


def test_order_without_destination(client):
    r = client.post("/api/orders", json={"src": ROUTE["src"], "tariff_id": 46},
                    headers=auth(client))
    assert r.json() == {"order_id": 225686}
    sent = calls[-1][1]
    assert len(sent["addresses"]) == 1
    assert "Без адреса назначения" in sent["comment"]


def test_far_trip_costs_more_distance(client):
    far = {"src": ROUTE["src"], "dst": {"lat": 41.3, "lon": 69.28}}  # ~55 км
    client.post("/api/quote", json=far, headers=auth(client))
    assert calls[0][1]["distance_city"] > 60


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
    assert sent["comment"].startswith("[Приложение] Ali. Цена в приложении: 6800 сум, ~")
    assert sent["comment"].endswith("км. у ворот")
    assert sent["customer"] == "Ali"

    status = client.get("/api/orders/225686", headers=headers).json()
    assert status["state_kind"] == "driver_assigned"
    assert status["car"] == "белый Chevrolet Cobalt"
    assert status["car_number"] == "01A123BC"
    assert status["crew"] == {"lat": 40.81, "lon": 69.2}
    # детали поездки: тариф из нашего заказа, точка подачи
    assert status["tariff"] == "Ekonom"
    assert status["from_point"] == {"lat": 40.8118, "lon": 69.2055}
    assert status["to_point"] is None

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


def test_address_search_and_reverse(client):
    headers = auth(client)
    r = client.get("/api/addresses", params={"q": "shif"}, headers=headers).json()
    # адрес без координат отброшен
    assert r["items"] == [{"title": "Tuman shifoxonasi", "sub": "Mustaqillik 12, Bo'ka",
                           "lat": 40.82, "lon": 69.2}]
    r = client.get("/api/reverse", params={"lat": 40.81, "lon": 69.2}, headers=headers).json()
    assert r == {"title": "Navoiy 5"}
    assert client.get("/api/addresses", params={"q": "shif"}).status_code == 401


def test_cars_nearby_only_free_and_close(client):
    r = client.get("/api/cars", params={"lat": 40.8118, "lon": 69.2055}, headers=auth(client))
    cars = r.json()["cars"]
    assert len(cars) == 1
    car = cars[0]
    assert (car["lat"], car["lon"], car["direction"]) == (40.812, 69.206, 90)
    # ключ машины постоянный, но это не номер экипажа
    assert len(car["id"]) == 12 and car["id"].isalnum()
    again = client.get("/api/cars", params={"lat": 40.8118, "lon": 69.2055}, headers=auth(client))
    assert again.json()["cars"][0]["id"] == car["id"]


def test_status_has_driver_name_eta_but_hides_phone(client):
    headers = auth(client)
    client.post("/api/orders", json={**ROUTE, "tariff_id": 46}, headers=headers)
    s = client.get("/api/orders/225686", headers=headers).json()
    assert s["driver_name"] == "Akmal"      # только имя, без фамилии
    assert s["driver_phone"] == ""          # телефон водителя по умолчанию скрыт
    assert s["eta_min"] >= 1
    assert s["from"] == "Bozor" and s["to"] == "Shifoxona"


def test_phone_order_is_visible_in_app(client):
    headers = auth(client)
    assert client.get("/api/orders/active", headers=headers).json() == {"order_id": 777}
    # заказ 225686 создан не через приложение, но номер в нём совпадает
    assert client.get("/api/orders/225686", headers=headers).status_code == 200


def test_history_profile_and_review(client):
    headers = auth(client)
    items = client.get("/api/history", headers=headers).json()["items"]
    assert [i["order_id"] for i in items] == [101, 100]          # новые сверху
    assert items[1] == {"order_id": 100, "time": "2026-11-28T22:05:09", "from": "SQB BANK",
                        "to": "Bozor", "sum": 6800, "finished": True}
    assert items[0]["finished"] is False
    me = client.get("/api/me", headers=headers).json()
    assert me == {"phone": "998998998525", "name": "Ali", "bonus": 5433.3}
    r = client.post("/api/orders/100/review", json={"rating": 5, "text": "Rahmat"}, headers=headers)
    assert r.json() == {"ok": True}
    assert calls[-1] == ("save_client_feed_back", {"phone": "998998998525", "rating": 5,
                                                   "text": "Rahmat", "order_id": 100})
    assert client.post("/api/orders/100/review", json={"rating": 9}, headers=headers).status_code == 422


def test_order_spam_is_limited(client):
    headers = auth(client)
    codes = [client.post("/api/orders", json={**ROUTE, "tariff_id": 46}, headers=headers).status_code
             for _ in range(6)]
    assert codes == [200] * 5 + [429]


def test_login_requires_name(client):
    r = client.post("/api/login/start", json={"phone": "998998998525"})
    assert r.status_code == 422
    r = client.post("/api/login/start", json={"phone": "998998998525", "name": "  \n "})
    assert r.status_code == 422


def test_name_is_cleaned_and_kept(client):
    r = client.post("/api/login/verify", json={"phone": "998998998525", "name": "  Muza   aka ",
                                               "code": "test-parol-1"})
    assert r.json()["name"] == "Muza aka"
    head = {"Authorization": f"Bearer {r.json()['token']}"}
    assert client.get("/api/me", headers=head).json()["name"] == "Muza aka"
    assert client.post("/api/me/name", json={"name": " Muzaffar "}, headers=head).json() == {
        "name": "Muzaffar"}
    assert client.get("/api/me", headers=head).json()["name"] == "Muzaffar"


def test_saved_addresses(client):
    head = auth(client)
    assert client.get("/api/me/addresses", headers=head).json() == {"items": []}
    home = {"kind": "home", "title": "Bo'ka, Markaz", "lat": 41.1, "lon": 69.2}
    assert len(client.post("/api/me/addresses", json=home, headers=head).json()["items"]) == 1
    home["title"] = "Yangi uy"
    items = client.post("/api/me/addresses", json=home, headers=head).json()["items"]
    assert [i["title"] for i in items] == ["Yangi uy"]  # дом только один
    fav = {"kind": "fav", "title": "Bozor", "lat": 41.2, "lon": 69.3}
    client.post("/api/me/addresses", json=fav, headers=head)
    items = client.post("/api/me/addresses", json=fav, headers=head).json()["items"]
    assert [i["kind"] for i in items] == ["home", "fav"]  # повтор не плодится
    bad = {"kind": "x", "title": "q", "lat": 1, "lon": 1}
    assert client.post("/api/me/addresses", json=bad, headers=head).status_code == 422
    fav_id = items[1]["id"]
    after = client.delete(f"/api/me/addresses/{fav_id}", headers=head).json()["items"]
    assert [i["kind"] for i in after] == ["home"]


def test_saved_addresses_are_private(client):
    head = auth(client)
    client.post("/api/me/addresses", headers=head,
                json={"kind": "fav", "title": "Moe", "lat": 1, "lon": 1})
    assert client.get("/api/me/addresses").status_code in (401, 403)


def test_info_comes_from_content_file(client):
    head = auth(client)
    data = client.get("/api/info", headers=head).json()
    assert set(data) == {"support", "promos", "news"}
    assert "telegram" in data["support"]
    assert client.get("/api/info").status_code in (401, 403)


def test_map_file_is_served_in_pieces_without_login(client):
    from pathlib import Path
    from app.config import settings
    (Path(settings.maps_dir) / "t.pmtiles").write_bytes(b"0123456789")
    r = client.get("/maps/t.pmtiles", headers={"Range": "bytes=2-5"})
    assert r.status_code == 206 and r.content == b"2345"
    for _ in range(200):  # карта не упирается в общий предел запросов
        assert client.get("/maps/t.pmtiles", headers={"Range": "bytes=0-1"}).status_code == 206


def test_saved_address_has_own_name(client):
    head = auth(client)
    items = client.post("/api/me/addresses", headers=head, json={
        "kind": "fav", "title": "Bo'ka, Navoiy 5", "name": "  Onamning   uyi ", "lat": 41, "lon": 69,
    }).json()["items"]
    mine = [i for i in items if i["title"] == "Bo'ka, Navoiy 5"]
    assert mine and mine[0]["name"] == "Onamning uyi"


def test_delete_account_and_pages(client):
    head = auth(client)
    client.post("/api/me/addresses", headers=head,
                json={"kind": "home", "title": "Uy", "lat": 1, "lon": 1})
    assert client.delete("/api/me", headers=head).json() == {"ok": True}
    assert client.get("/api/me/addresses", headers=head).json()["items"] == []
    assert client.delete("/api/me").status_code in (401, 403)
    for path in ("/privacy", "/delete-account"):
        r = client.get(path)
        assert r.status_code == 200 and "Tarvuz" in r.text


# ---------- вход через сессию Tarvuz Go (суперапп) ----------


def go_reply(status: int, body: dict):
    """Подменяет ответ Tarvuz Go на GET /clients/me."""
    real = httpx.AsyncClient

    def factory(*args, **kwargs):
        def handler(request: httpx.Request) -> httpx.Response:
            assert request.url.path.endswith("/clients/me")
            assert request.headers["Authorization"] == "Bearer go-session-token-123"
            return httpx.Response(status, json=body)
        kwargs["transport"] = httpx.MockTransport(handler)
        return real(*args, **kwargs)
    return factory


def test_login_tarvuz_gives_taxi_token(client, monkeypatch):
    monkeypatch.setattr("app.main.httpx.AsyncClient",
                        go_reply(200, {"id": "c1", "phone": "+998901234567", "firstName": "Muza", "lastName": None}))
    r = client.post("/api/login/tarvuz", json={"go_token": "go-session-token-123"})
    assert r.status_code == 200, r.text
    assert r.json()["phone"] == "998901234567"
    assert r.json()["name"] == "Muza"
    me = client.get("/api/me", headers={"Authorization": f"Bearer {r.json()['token']}"})
    assert me.status_code == 200


def test_login_tarvuz_rejects_dead_session(client, monkeypatch):
    monkeypatch.setattr("app.main.httpx.AsyncClient", go_reply(401, {"message": "Unauthorized"}))
    r = client.post("/api/login/tarvuz", json={"go_token": "go-session-token-123"})
    assert r.status_code == 401


def test_login_tarvuz_respects_allow_list(client, monkeypatch):
    monkeypatch.setattr("app.main.httpx.AsyncClient",
                        go_reply(200, {"id": "c2", "phone": "+998911111111", "name": "X"}))
    r = client.post("/api/login/tarvuz", json={"go_token": "go-session-token-123"})
    assert r.status_code == 403


def test_order_found_when_tm_answers_too_late(client):
    """TM создал заказ, но ответ не дошёл: приложение всё равно получает заказ."""
    for mode in ("timeout", "duplicate"):
        flags["create"] = mode
        try:
            r = client.post("/api/orders", json={**ROUTE, "tariff_id": 46}, headers=auth(client))
        finally:
            flags.clear()
        assert r.status_code == 200, (mode, r.text)
        assert r.json() == {"order_id": 777}


def test_stall_log_is_local_only(client):
    assert client.get("/api/debug/stalls", headers={"cf-connecting-ip": "1.2.3.4"}).status_code == 404
