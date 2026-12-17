"""Посредник между мобильным приложением и Такси-Мастером.

Приложение знает только этот сервер. Секретный ключ TM API хранится здесь
и в телефон не попадает.
"""
import hashlib
import logging
import asyncio
import hmac
import json
import math
import os
import secrets
import sqlite3
import sys
import threading
import time
import traceback
from collections import defaultdict, deque
from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

import httpx
import jwt
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request
from fastapi.responses import HTMLResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from . import sms
from .config import normalize_phone, settings
from .tm import TMClient, TMError, TMUnavailable

# ---------- база: какой заказ какому номеру принадлежит ----------


_schema_ready: set[str] = set()
# владелец заказа в памяти: статус заказа опрашивается каждые 3 секунды,
# и ходить за этим на диск каждый раз незачем
_owners: dict[int, str] = {}


def db() -> sqlite3.Connection:
    conn = sqlite3.connect(settings.db_path)
    if settings.db_path in _schema_ready:
        return conn
    conn.execute(
        "CREATE TABLE IF NOT EXISTS orders ("
        "order_id INTEGER PRIMARY KEY, phone TEXT NOT NULL, created_at INTEGER NOT NULL)"
    )
    conn.execute(
        "CREATE TABLE IF NOT EXISTS clients ("
        "phone TEXT PRIMARY KEY, name TEXT NOT NULL, updated_at INTEGER NOT NULL)"
    )
    conn.execute(
        "CREATE TABLE IF NOT EXISTS saved_addresses ("
        "id INTEGER PRIMARY KEY AUTOINCREMENT, phone TEXT NOT NULL, kind TEXT NOT NULL, "
        "title TEXT NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL, created_at INTEGER NOT NULL)"
    )
    ocols = {r[1] for r in conn.execute("PRAGMA table_info(orders)")}
    if "tariff_id" not in ocols:  # тариф заказа для экрана «детали поездки»
        conn.execute("ALTER TABLE orders ADD COLUMN tariff_id INTEGER")
    cols = {r[1] for r in conn.execute("PRAGMA table_info(saved_addresses)")}
    if "name" not in cols:  # своё название адреса («Onamning uyi»), появилось позже
        conn.execute("ALTER TABLE saved_addresses ADD COLUMN name TEXT NOT NULL DEFAULT ''")
    _schema_ready.add(settings.db_path)
    return conn


def save_client(phone: str, name: str) -> None:
    with db() as conn:
        conn.execute("INSERT OR REPLACE INTO clients VALUES (?, ?, ?)",
                     (phone, name, int(time.time())))


def client_name(phone: str) -> str:
    with db() as conn:
        row = conn.execute("SELECT name FROM clients WHERE phone = ?", (phone,)).fetchone()
    return row[0] if row else ""


def save_order(order_id: int, phone: str, tariff_id: int | None = None) -> None:
    """Запоминает владельца заказа; тариф не затираем, если его не передали."""
    if tariff_id is None and _owners.get(order_id) == phone:
        return  # уже записано — повторный опрос статуса на диск не пишет
    _owners[order_id] = phone
    with db() as conn:
        conn.execute(
            "INSERT INTO orders (order_id, phone, created_at, tariff_id) VALUES (?, ?, ?, ?) "
            "ON CONFLICT(order_id) DO UPDATE SET phone = excluded.phone, "
            "tariff_id = COALESCE(excluded.tariff_id, orders.tariff_id)",
            (order_id, phone, int(time.time()), tariff_id))


def order_tariff(order_id: int) -> int | None:
    with db() as conn:
        row = conn.execute("SELECT tariff_id FROM orders WHERE order_id = ?",
                           (order_id,)).fetchone()
    return row[0] if row and row[0] is not None else None


def point(lat: Any, lon: Any) -> dict[str, float] | None:
    try:
        la, lo = float(lat), float(lon)
    except (TypeError, ValueError):
        return None
    return {"lat": la, "lon": lo} if la and lo else None


def order_owner(order_id: int) -> str | None:
    known = _owners.get(order_id)
    if known is not None:
        return known
    with db() as conn:
        row = conn.execute("SELECT phone FROM orders WHERE order_id = ?",
                           (order_id,)).fetchone()
    if row:
        _owners[order_id] = row[0]
    return row[0] if row else None


# ---------- защита от перебора и спама ----------

_hits: dict[str, deque[float]] = defaultdict(deque)


def rate_limit(key: str, limit: int, window_sec: int) -> None:
    now = time.monotonic()
    q = _hits[key]
    while q and now - q[0] > window_sec:
        q.popleft()
    if len(q) >= limit:
        raise HTTPException(status_code=429, detail="Слишком много запросов, попробуйте позже")
    q.append(now)


def client_ip(request: Request) -> str:
    if settings.trust_proxy:
        forwarded = (request.headers.get("cf-connecting-ip")
                     or request.headers.get("x-forwarded-for", "").split(",")[0].strip())
        if forwarded:
            return forwarded
    return request.client.host if request.client else "unknown"


# ---------- приложение ----------


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings.check()
    if getattr(app.state, "tm", None) is None:
        app.state.tm = TMClient(settings.tm_host, settings.tm_port,
                                settings.tm_secret, settings.tm_scheme)
    app.state.cache = {}
    _hits.clear()
    _codes.clear()
    _owners.clear()
    _schema_ready.clear()
    stop = threading.Event()
    beat = asyncio.create_task(_heartbeat())
    threading.Thread(target=_watchdog, args=(threading.get_ident(), stop),
                     name="stall-watchdog", daemon=True).start()
    yield
    stop.set()
    beat.cancel()
    await app.state.tm.close()


# ---------- сторож зависаний ----------
# Сервер обслуживает все запросы в одном потоке. Если какая-то операция надолго
# его занимает, в это время не отвечает никто. Сторож замечает такие паузы и
# записывает, на какой строке кода сервер стоял, — чтобы найти причину.

_beat = [time.monotonic()]
_stalls: deque[dict[str, Any]] = deque(maxlen=40)


async def _heartbeat() -> None:
    while True:
        _beat[0] = time.monotonic()
        await asyncio.sleep(0.2)


def _watchdog(loop_thread: int, stop: threading.Event) -> None:
    current: dict[str, Any] | None = None
    while not stop.wait(0.25):
        lag = time.monotonic() - _beat[0]
        if lag < 1.0:
            current = None
            continue
        if current is None:
            frame = sys._current_frames().get(loop_thread)
            stack = "".join(traceback.format_stack(frame)[-14:]) if frame else ""
            current = {"at": datetime.now().isoformat(timespec="seconds"),
                       "sec": round(lag, 1), "stack": stack}
            _stalls.append(current)
            logging.getLogger("uvicorn.error").warning("Сервер завис: %s", stack)
        else:
            current["sec"] = round(lag, 1)


log = logging.getLogger("uvicorn.error")

app = FastAPI(title="Tarvuz Taxi backend", lifespan=lifespan)

# Карта для приложения: файл uzbekistan.pmtiles лежит в папке maps рядом с .env.
# Это публичные данные OpenStreetMap, поэтому отдаём без входа. Читается кусками (Range).
_maps_dir = Path(settings.maps_dir)
_maps_dir.mkdir(parents=True, exist_ok=True)
app.mount("/maps", StaticFiles(directory=str(_maps_dir)), name="maps")


@app.middleware("http")
async def ip_limit(request: Request, call_next):
    """Общий предел на адрес: приложение столько не шлёт, а перебор и боты упираются."""
    if request.url.path.startswith("/maps/") or request.url.path in ("/privacy", "/delete-account"):
        return await call_next(request)  # карта читается кусками, много мелких запросов
    try:
        rate_limit("ip:" + client_ip(request), settings.ip_limit_per_min, 60)
    except HTTPException as exc:
        return JSONResponse(status_code=429, content={"detail": exc.detail},
                            headers={"Retry-After": "60"})
    return await call_next(request)


def tm(request: Request) -> TMClient:
    return request.app.state.tm


@app.exception_handler(TMUnavailable)
async def tm_unavailable(_: Request, exc: TMUnavailable):
    return JSONResponse(status_code=503, content={"detail": "Сервис временно недоступен"})


@app.exception_handler(TMError)
async def tm_error(_: Request, exc: TMError):
    return JSONResponse(status_code=502,
                        content={"detail": "Такси-Мастер отклонил запрос",
                                 "tm_code": exc.code, "tm_descr": exc.descr})


async def cached(request: Request, key: str, ttl: float, loader):
    """Небольшой кэш, чтобы не дёргать Такси-Мастер на каждый запрос приложения."""
    cache: dict[str, tuple[float, Any]] = request.app.state.cache
    hit = cache.get(key)
    if hit and time.monotonic() - hit[0] < ttl:
        return hit[1]
    value = await loader()
    cache[key] = (time.monotonic(), value)
    return value


# ---------- вход ----------


class LoginStartIn(BaseModel):
    phone: str = Field(min_length=7, max_length=30)
    name: str = Field(min_length=2, max_length=60)


class LoginVerifyIn(LoginStartIn):
    code: str = Field(min_length=4, max_length=100)


CODE_TTL_SEC = 300
CODE_ATTEMPTS = 5
# телефон -> (хэш кода, когда истекает, сколько попыток осталось)
_codes: dict[str, tuple[str, float, int]] = {}


def code_hash(phone: str, code: str) -> str:
    return hmac.new(settings.jwt_secret.encode(), f"{phone}:{code}".encode(),
                    hashlib.sha256).hexdigest()


def clean_name(raw: str) -> str:
    """Имя клиента: без управляющих символов и лишних пробелов."""
    name = " ".join("".join(ch for ch in raw if ch.isprintable()).split())
    if len(name) < 2:
        raise HTTPException(status_code=422, detail="Введите имя")
    return name


def make_token(phone: str) -> str:
    exp = datetime.now(timezone.utc) + timedelta(days=settings.token_days)
    return jwt.encode({"sub": phone, "exp": exp}, settings.jwt_secret, algorithm="HS256")


def current_phone(authorization: str = Header(default="")) -> str:
    token = authorization.removeprefix("Bearer ").strip()
    try:
        payload = jwt.decode(token, settings.jwt_secret, algorithms=["HS256"])
    except jwt.PyJWTError as exc:
        raise HTTPException(status_code=401, detail="Нужно войти заново") from exc
    phone = str(payload.get("sub", ""))
    # номер могли убрать из списка уже после выдачи токена
    if not settings.phone_allowed(phone):
        raise HTTPException(status_code=401, detail="Номер не допущен к тесту")
    return phone


def checked_phone(raw: str) -> str:
    phone = normalize_phone(raw)
    if not 9 <= len(phone) <= 15:
        raise HTTPException(status_code=422, detail="Проверьте номер телефона")
    if not settings.phone_allowed(phone):
        raise HTTPException(status_code=403, detail="Этот номер не допущен к тесту")
    return phone


@app.post("/api/login/start")
async def login_start(body: LoginStartIn, request: Request, client: TMClient = Depends(tm)):
    """Шаг 1: имя и номер. Тестовому пользователю — пароль, остальным — код в СМС."""
    rate_limit("login:" + client_ip(request), limit=10, window_sec=60)
    phone = checked_phone(body.phone)
    clean_name(body.name)
    if phone in settings.test_users:
        return {"method": "password"}
    if not sms.enabled():
        raise HTTPException(status_code=503, detail="Вход по СМС пока не подключён")
    rate_limit("sms:" + phone, limit=3, window_sec=600)
    code = f"{secrets.randbelow(1_000_000):06d}"
    try:
        await sms.send_code(client, phone, code)
    except sms.SmsError as exc:
        log.warning("СМС на %s***%s не ушла: %s", phone[:5], phone[-2:], exc)
        raise HTTPException(status_code=502, detail="Не удалось отправить СМС") from exc
    _codes[phone] = (code_hash(phone, code), time.monotonic() + CODE_TTL_SEC, CODE_ATTEMPTS)
    return {"method": "sms", "ttl": CODE_TTL_SEC}


@app.post("/api/login/verify")
async def login_verify(body: LoginVerifyIn, request: Request):
    """Шаг 2: код из СМС или пароль тестового пользователя."""
    rate_limit("verify:" + client_ip(request), limit=10, window_sec=60)
    phone = checked_phone(body.phone)
    name = clean_name(body.name)
    rate_limit("verify:" + phone, limit=10, window_sec=600)
    wrong = HTTPException(status_code=401, detail="Неверный код")
    password = settings.test_users.get(phone)
    if password is not None:
        if not hmac.compare_digest(body.code.encode(), password.encode()):
            raise wrong
    else:
        saved = _codes.get(phone)
        if not saved or time.monotonic() > saved[1]:
            _codes.pop(phone, None)
            raise HTTPException(status_code=401, detail="Код устарел, запросите новый")
        if not hmac.compare_digest(saved[0], code_hash(phone, body.code.strip())):
            left = saved[2] - 1
            if left <= 0:
                _codes.pop(phone, None)
            else:
                _codes[phone] = (saved[0], saved[1], left)
            raise wrong
        _codes.pop(phone, None)
    save_client(phone, name)
    request.app.state.cache.pop(f"me:{phone}", None)
    return {"token": make_token(phone), "phone": phone, "name": name}


class TarvuzLoginIn(BaseModel):
    go_token: str = Field(min_length=10, max_length=4000)


# Сессия Tarvuz Go (суперапп Tarvuz) -> сессия такси. Клиент вводит код из СМС один раз,
# в Tarvuz Go; посредник проверяет его сессию у Tarvuz Go (GET /clients/me) и выдаёт свой токен
# на тот же номер. Секрет Tarvuz Go посреднику не нужен: решает ответ самого Tarvuz Go.
TARVUZ_GO_API = os.getenv("TARVUZ_GO_API", "https://api.tarvuzgo.uz/api/v1").rstrip("/")


@app.post("/api/login/tarvuz")
async def login_tarvuz(body: TarvuzLoginIn, request: Request):
    rate_limit("tarvuz:" + client_ip(request), limit=20, window_sec=60)
    try:
        async with httpx.AsyncClient(timeout=10) as http:
            res = await http.get(f"{TARVUZ_GO_API}/clients/me",
                                 headers={"Authorization": f"Bearer {body.go_token}"})
    except httpx.HTTPError as exc:
        raise HTTPException(status_code=503, detail="Tarvuz Go недоступен, попробуйте позже") from exc
    if res.status_code in (401, 403):
        raise HTTPException(status_code=401, detail="Нужно войти заново")
    if res.status_code != 200:
        raise HTTPException(status_code=503, detail="Tarvuz Go недоступен, попробуйте позже")
    profile = res.json()
    phone = normalize_phone(str(profile.get("phone") or ""))
    if not 9 <= len(phone) <= 15:
        raise HTTPException(status_code=422, detail="В аккаунте нет номера телефона")
    if not settings.phone_allowed(phone):
        raise HTTPException(status_code=403, detail="Этот номер не допущен к тесту")
    # в Tarvuz Go имя хранится как firstName / lastName
    raw_name = profile.get("name") or " ".join(
        str(profile.get(k) or "") for k in ("firstName", "lastName"))
    name = " ".join(str(raw_name).split())[:60]
    if len(name) >= 2:
        save_client(phone, name)
    request.app.state.cache.pop(f"me:{phone}", None)
    return {"token": make_token(phone), "phone": phone, "name": name}


@app.get("/api/debug/stalls")
async def debug_stalls(request: Request):
    """Последние зависания сервера. Только с самого сервера (не через интернет)."""
    outside = request.headers.get("cf-connecting-ip") or request.headers.get("x-forwarded-for")
    host = request.client.host if request.client else ""
    if outside or host not in ("127.0.0.1", "::1"):
        raise HTTPException(status_code=404, detail="Not Found")
    return {"now": datetime.now().isoformat(timespec="seconds"), "stalls": list(_stalls)}


@app.get("/api/health")
async def health(client: TMClient = Depends(tm)):
    """Проверка связи с Такси-Мастером. При сбое показывает причину —
    по ней видно, что чинить (порт, протокол, ключ)."""
    try:
        await client.ping()
    except TMUnavailable as exc:
        return JSONResponse(status_code=503, content={
            "ok": False, "tm": f"{settings.tm_host}:{settings.tm_port}", "reason": str(exc)})
    except TMError as exc:
        return JSONResponse(status_code=502, content={
            "ok": False, "tm_code": exc.code, "tm_descr": exc.descr})
    return {"ok": True}


# ---------- профиль: имя и бонусы ----------


@app.get("/api/me")
async def me(request: Request, phone: str = Depends(current_phone),
             client: TMClient = Depends(tm)):
    async def load() -> dict[str, Any]:
        result: dict[str, Any] = {"phone": phone, "name": client_name(phone), "bonus": 0}
        try:
            found = await client.analyze_phone(phone)
            client_id = found.get("id")
            if client_id and "client" in str(found.get("phone_type", "")).lower():
                info = await client.client_info(int(client_id))
                result["name"] = result["name"] or str(info.get("name") or "").strip()
                result["bonus"] = info.get("bonus_balance") or 0
        except TMError:
            pass  # клиента с таким номером в базе ещё нет
        return result

    return await cached(request, f"me:{phone}", 60, load)


class NameIn(BaseModel):
    name: str = Field(min_length=2, max_length=60)


@app.post("/api/me/name")
async def set_name(body: NameIn, request: Request, phone: str = Depends(current_phone)):
    """Клиент меняет имя в профиле. Оно уходит оператору в следующих заказах."""
    name = clean_name(body.name)
    save_client(phone, name)
    request.app.state.cache.pop(f"me:{phone}", None)
    return {"name": name}


# ---------- любимые адреса: дом, работа, избранное ----------

ADDRESS_KINDS = ("home", "work", "fav")
MAX_FAVORITES = 20


class SavedAddressIn(BaseModel):
    kind: str = Field(pattern="^(home|work|fav)$")
    title: str = Field(min_length=1, max_length=120)
    name: str = Field(default="", max_length=60)
    lat: float = Field(ge=-90, le=90)
    lon: float = Field(ge=-180, le=180)


def saved_list(phone: str) -> list[dict[str, Any]]:
    with db() as conn:
        rows = conn.execute(
            "SELECT id, kind, title, lat, lon, name FROM saved_addresses WHERE phone = ? "
            "ORDER BY id", (phone,)).fetchall()
    return [{"id": r[0], "kind": r[1], "title": r[2], "lat": r[3], "lon": r[4], "name": r[5]}
            for r in rows]


@app.get("/api/me/addresses")
async def my_addresses(phone: str = Depends(current_phone)):
    return {"items": saved_list(phone)}


@app.post("/api/me/addresses")
async def add_address(body: SavedAddressIn, phone: str = Depends(current_phone)):
    """Дом и работа бывают по одному (новый заменяет старый), избранных до 20."""
    title = " ".join(body.title.split())
    name = " ".join(body.name.split())
    if not title:
        raise HTTPException(422, "Пустое название адреса")
    with db() as conn:
        if body.kind in ("home", "work"):
            conn.execute("DELETE FROM saved_addresses WHERE phone = ? AND kind = ?",
                         (phone, body.kind))
        else:
            count = conn.execute(
                "SELECT COUNT(*) FROM saved_addresses WHERE phone = ? AND kind = 'fav'",
                (phone,)).fetchone()[0]
            if count >= MAX_FAVORITES:
                raise HTTPException(400, f"Можно сохранить не больше {MAX_FAVORITES} адресов")
            conn.execute("DELETE FROM saved_addresses WHERE phone = ? AND kind = 'fav' "
                         "AND title = ?", (phone, title))
        conn.execute(
            "INSERT INTO saved_addresses (phone, kind, title, lat, lon, created_at, name) "
            "VALUES (?, ?, ?, ?, ?, ?, ?)",
            (phone, body.kind, title, body.lat, body.lon, int(time.time()), name))
    return {"items": saved_list(phone)}


@app.delete("/api/me/addresses/{address_id}")
async def delete_address(address_id: int, phone: str = Depends(current_phone)):
    with db() as conn:
        conn.execute("DELETE FROM saved_addresses WHERE id = ? AND phone = ?",
                     (address_id, phone))
    return {"items": saved_list(phone)}


# ---------- удаление аккаунта (требование Google Play) ----------


@app.delete("/api/me")
async def delete_me(phone: str = Depends(current_phone)):
    """Стирает всё, что приложение хранит о клиенте: имя, адреса, список его заказов.
    Сами поездки остаются в Такси-Мастере (это журнал диспетчерской, его ведёт фирма)."""
    with db() as conn:
        conn.execute("DELETE FROM saved_addresses WHERE phone = ?", (phone,))
        conn.execute("DELETE FROM clients WHERE phone = ?", (phone,))
        conn.execute("DELETE FROM orders WHERE phone = ?", (phone,))
    return {"ok": True}


_PAGE = """<!doctype html><html lang="uz"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>{title}</title>
<style>body{{font-family:system-ui,sans-serif;max-width:760px;margin:0 auto;padding:24px;
line-height:1.55;color:#101413;background:#FBFAF6}}h1{{color:#0A4F3C}}h2{{color:#0A4F3C;
margin-top:28px}}.r{{color:#E8194B}}hr{{border:0;border-top:1px solid #E6EAE6;margin:32px 0}}</style>
</head><body>{body}</body></html>"""


def _support_line() -> str:
    sup = load_content()["support"]
    parts = [f"telefon: {sup.get('phone') or '1057'}"]
    if sup.get("telegram"):
        parts.append(f"Telegram: {sup['telegram']}")
    return ", ".join(parts)


@app.get("/privacy", response_class=HTMLResponse)
async def privacy():
    contact = _support_line()
    body = f"""
<h1>Tarvuz <span class="r">Taxi</span> — maxfiylik siyosati</h1>
<p>Ushbu hujjat Tarvuz Taxi mobil ilovasi qanday ma'lumotlarni yig'ishi va ulardan qanday foydalanishini tushuntiradi.</p>
<h2>Qanday ma'lumotlar yig'iladi</h2>
<ul><li><b>Ism va telefon raqami</b> — kirish va buyurtmani haydovchiga yetkazish uchun.</li>
<li><b>Joylashuv</b> — ilova ochiq bo'lganda, olib ketish manzilini aniqlash uchun. Orqa fonda joylashuv olinmaydi.</li>
<li><b>Manzillar va buyurtmalar tarixi</b> — siz kiritgan manzillar, saqlangan manzillar (uy, ish, sevimli), buyurtmalar.</li>
<li><b>Izoh va baholar</b> — buyurtmaga yozgan izohingiz va haydovchiga bergan bahoingiz.</li></ul>
<h2>Ma'lumotlardan foydalanish</h2>
<p>Ma'lumotlar faqat taksi buyurtmasini bajarish uchun ishlatiladi: dispetcherlik tizimiga (Taxi Master) va buyurtmani olgan haydovchiga uzatiladi.
Reklama uchun ishlatilmaydi, uchinchi shaxslarga sotilmaydi. Kirish uchun SMS kod SMS-provayder orqali yuboriladi.</p>
<h2>Saqlash va himoya</h2>
<p>Ma'lumotlar bizning serverimizda saqlanadi va internet orqali faqat shifrlangan (HTTPS) ulanishda uzatiladi.</p>
<h2>Hisobni o'chirish</h2>
<p>Ilovada: Profil → Sozlamalar → «Hisobni o'chirish». Yoki <a href="/delete-account">bu sahifadagi</a> yo'l bilan murojaat qiling.</p>
<h2>Aloqa</h2><p>{contact}</p>
<hr>
<h1>Tarvuz <span class="r">Taxi</span> — политика конфиденциальности</h1>
<p><b>Что собираем:</b> имя и номер телефона (вход и передача заказа водителю); местоположение, пока приложение открыто
(чтобы определить адрес подачи, в фоне не собирается); адреса, сохранённые адреса и историю заказов; комментарии и оценки.</p>
<p><b>Зачем:</b> только для выполнения заказа такси — данные передаются в диспетчерскую систему (Taxi Master) и водителю,
принявшему заказ. Для рекламы не используются и третьим лицам не продаются. Код входа отправляется через СМС-провайдера.</p>
<p><b>Хранение:</b> на нашем сервере, передача только по защищённому соединению (HTTPS).</p>
<p><b>Удаление аккаунта:</b> в приложении Профиль → Настройки → «Удалить аккаунт» или по ссылке <a href="/delete-account">/delete-account</a>.</p>
<p><b>Связь:</b> {contact}</p>"""
    return _PAGE.format(title="Tarvuz Taxi — maxfiylik siyosati", body=body)


@app.get("/delete-account", response_class=HTMLResponse)
async def delete_account_page():
    contact = _support_line()
    body = f"""
<h1>Tarvuz <span class="r">Taxi</span> — hisobni o'chirish</h1>
<p><b>Ilovada:</b> Profil → Sozlamalar → «Hisobni o'chirish». Ism, saqlangan manzillar va buyurtmalar ro'yxati darhol o'chiriladi.</p>
<p><b>Ilovasiz:</b> qo'llab-quvvatlash xizmatiga yozing yoki qo'ng'iroq qiling ({contact}) va hisob ochilgan telefon raqamini ayting.
Ma'lumotlar 7 kun ichida o'chiriladi.</p>
<p>Dispetcherlik tizimidagi bajarilgan safarlar yozuvlari qonun va hisob-kitob talablari bo'yicha saqlanib qolishi mumkin.</p>
<hr>
<h1>Удаление аккаунта</h1>
<p><b>В приложении:</b> Профиль → Настройки → «Удалить аккаунт». Имя, сохранённые адреса и список заказов удаляются сразу.</p>
<p><b>Без приложения:</b> напишите или позвоните в поддержку ({contact}) и назовите номер телефона аккаунта. Данные будут удалены в течение 7 дней.</p>
<p>Записи о выполненных поездках в диспетчерской системе могут храниться по требованиям учёта и закона.</p>"""
    return _PAGE.format(title="Tarvuz Taxi — hisobni o'chirish", body=body)


# ---------- поддержка, акции и новости (правятся в файле content.json) ----------


def load_content() -> dict[str, Any]:
    path = Path(settings.content_file)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        data = {}
    if not isinstance(data, dict):
        data = {}
    support = data.get("support") if isinstance(data.get("support"), dict) else {}
    return {
        "support": {k: str(v) for k, v in support.items() if isinstance(v, (str, int))},
        "promos": [x for x in data.get("promos", []) if isinstance(x, dict)][:30],
        "news": [x for x in data.get("news", []) if isinstance(x, dict)][:50],
    }


@app.get("/api/info")
async def info(phone: str = Depends(current_phone)):
    """Каждый раз читаем файл заново: поправил content.json, и приложение уже видит."""
    return load_content()


# ---------- адреса ----------


class Point(BaseModel):
    lat: float = Field(ge=-90, le=90)
    lon: float = Field(ge=-180, le=180)
    text: str = Field(default="", max_length=200)


def address_label(a: dict[str, Any]) -> tuple[str, str]:
    """Название адреса и подпись (город) из ответа Такси-Мастера."""
    point = str(a.get("point") or "").strip()
    street = str(a.get("street") or "").strip()
    house = str(a.get("house") or "").strip()
    line = " ".join(x for x in (street, house) if x)
    title = point or line
    sub_parts = [x for x in (line if point else "", str(a.get("city") or "").strip()) if x]
    return title, ", ".join(sub_parts)


def coords_of(a: dict[str, Any]) -> tuple[float, float] | None:
    c = a.get("coords")
    if isinstance(c, list):
        c = c[0] if c else None
    if isinstance(c, dict) and c.get("lat") and c.get("lon"):
        return float(c["lat"]), float(c["lon"])
    return None


@app.get("/api/addresses")
async def addresses(q: str = Query(min_length=2, max_length=80),
                    phone: str = Depends(current_phone), client: TMClient = Depends(tm)):
    """Подсказки адресов по введённому тексту."""
    rate_limit("addr:" + phone, limit=60, window_sec=60)
    try:
        found = await client.addresses_like(q.strip())
    except TMError:
        found = []
    items = []
    for a in found:
        coords = coords_of(a)
        title, sub = address_label(a)
        if coords and title:
            items.append({"title": title, "sub": sub, "lat": coords[0], "lon": coords[1]})
    return {"items": items}


@app.get("/api/reverse")
async def reverse(lat: float = Query(ge=-90, le=90), lon: float = Query(ge=-180, le=180),
                  phone: str = Depends(current_phone), client: TMClient = Depends(tm)):
    """Адрес по точке на карте. Пустая строка, если рядом ничего не нашлось."""
    rate_limit("rev:" + phone, limit=90, window_sec=60)
    try:
        title, _ = address_label(await client.nearest_address(lat, lon))
    except TMError:
        title = ""
    return {"title": title}


# ---------- машины рядом ----------


def distance_km(a: tuple[float, float], b: tuple[float, float]) -> float:
    lat1, lon1, lat2, lon2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = (math.sin((lat2 - lat1) / 2) ** 2
         + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2)
    return 6371.0 * 2 * math.asin(math.sqrt(h))


@app.get("/api/cars")
async def cars(request: Request, lat: float = Query(ge=-90, le=90),
               lon: float = Query(ge=-180, le=180),
               phone: str = Depends(current_phone), client: TMClient = Depends(tm)):
    """Свободные машины в радиусе 5 км — только координаты, без данных об экипаже."""
    async def load() -> list[dict[str, Any]]:
        try:
            return await client.crews_coords()
        except TMError:
            return []  # код 100: координат нет ни у одного экипажа

    crews = await cached(request, "crews", 1, load)
    result = []
    for c in crews:
        kind = str(c.get("state_kind") or "")
        if kind == "on_order" or "not" in kind or not c.get("lat") or not c.get("lon"):
            continue
        point = (float(c["lat"]), float(c["lon"]))
        if distance_km((lat, lon), point) <= 5:
            # Номер экипажа не отдаём: только неизменный обезличенный ключ,
            # чтобы приложение плавно вело машину от старой точки к новой.
            key = hashlib.sha256(f"{settings.jwt_secret}:{c.get('crew_id')}".encode()).hexdigest()[:12]
            result.append({"id": key, "lat": point[0], "lon": point[1],
                           "direction": c.get("direction") or 0})
    return {"cars": result[:15]}


# ---------- тарифы и цена ----------


class QuoteIn(BaseModel):
    src: Point
    # Без пункта B («Ketdik»): клиент назовёт адрес водителю, показываем цену подачи
    # (минимальную по тарифу) — сумма окончательно считается по таксометру.
    dst: Point | None = None


def now_tm() -> str:
    """Время в формате Такси-Мастера. Посредник стоит на том же компьютере,
    поэтому местное время совпадает с временем сервера ТМ."""
    return datetime.now().strftime("%Y%m%d%H%M%S")


async def allowed_tariffs(request: Request, client: TMClient) -> list[dict[str, Any]]:
    tariffs = await cached(request, "tariffs", 300, client.tariffs)
    by_id = {t["id"]: t for t in tariffs}
    return [by_id[i] for i in settings.tariff_ids
            if i in by_id and by_id[i].get("is_active", True)]


@app.post("/api/quote")
async def quote(body: QuoteIn, request: Request, phone: str = Depends(current_phone),
                client: TMClient = Depends(tm)):
    """Цена поездки по каждому разрешённому тарифу."""
    rate_limit("quote:" + phone, limit=30, window_sec=60)
    open_trip = body.dst is None
    dst = body.dst or body.src
    km = 0.0 if open_trip else road_km(body.src, dst)
    result = []
    for tariff in await allowed_tariffs(request, client):
        try:
            cost = await client.calc_cost(
                tariff_id=tariff["id"], crew_group_id=settings.crew_group_id,
                phone=phone, source_time=now_tm(),
                src=(body.src.lat, body.src.lon), dst=(dst.lat, dst.lon),
                distance_km=km,
            )
        except TMError:
            continue  # тариф не считается для этого маршрута — не показываем
        label, car = settings.tariff_labels.get(tariff["id"], ("", ""))
        result.append({"tariff_id": tariff["id"],
                       "name": label or tariff["name"].strip(),
                       "car": car, "sum": cost.get("sum"), "min": open_trip})
    return {"tariffs": result, "distance_km": km, "open": open_trip}


def road_km(src: "Point", dst: "Point") -> float | None:
    """Примерная длина пути по дорогам; None — считает сам Такси-Мастер."""
    if settings.route_factor <= 0:
        return None
    straight = distance_km((src.lat, src.lon), (dst.lat, dst.lon))
    return round(max(straight * settings.route_factor, 0.5), 2)


# ---------- заказы ----------


class OrderIn(BaseModel):
    src: Point
    dst: Point | None = None  # None — «Ketdik»: адрес клиент скажет водителю
    tariff_id: int
    comment: str = Field(default="", max_length=300)


def address(point: Point, fallback: str) -> dict[str, Any]:
    return {"address": point.text.strip() or fallback, "lat": point.lat, "lon": point.lon}


@app.post("/api/orders")
async def create_order(body: OrderIn, phone: str = Depends(current_phone),
                       client: TMClient = Depends(tm)):
    if body.tariff_id not in settings.tariff_ids:
        raise HTTPException(status_code=400, detail="Тариф недоступен")
    rate_limit("order:" + phone, limit=5, window_sec=600)
    name = client_name(phone)
    # Цена, которую клиент видел в приложении, и расстояние — в комментарий заказа,
    # чтобы диспетчер и водитель видели ту же сумму.
    km = None if body.dst is None else road_km(body.src, body.dst)
    price_note = "Без адреса назначения: клиент скажет водителю, оплата по таксометру." \
        if body.dst is None else ""
    if km is not None and body.dst is not None:
        try:
            # Цена в комментарии — справка для диспетчера; из-за неё заказ не задерживаем.
            cost = await asyncio.wait_for(client.calc_cost(
                tariff_id=body.tariff_id, crew_group_id=settings.crew_group_id,
                phone=phone, source_time=now_tm(),
                src=(body.src.lat, body.src.lon), dst=(body.dst.lat, body.dst.lon),
                distance_km=km), timeout=4)
            if cost.get("sum") is not None:
                price_note = f"Цена в приложении: {cost['sum']} сум, ~{km:g} км."
        except (TMError, TMUnavailable, asyncio.TimeoutError):
            price_note = f"~{km:g} км."
    try:
        order_id = await _create_in_tm(client, body, phone, name, price_note)
    except (TMUnavailable, TMError) as exc:
        # Такси-Мастер мог создать заказ, но ответ не дошёл (долго отвечал), или
        # клиент нажал «Заказать» повторно и TM отклонил дубль. Тогда заказ уже
        # есть — находим его и отдаём приложению вместо ошибки.
        found = await current_order_id(client, phone)
        if found is None:
            raise
        log.warning("Заказ %s найден после сбоя создания (%s: %s)",
                    found, type(exc).__name__, exc)
        order_id = found
    save_order(order_id, phone, body.tariff_id)
    return {"order_id": order_id}


async def current_order_id(client: TMClient, phone: str) -> int | None:
    """Текущий (не предварительный) заказ номера в Такси-Мастере."""
    try:
        orders = await client.current_orders(phone)
    except (TMError, TMUnavailable):
        return None
    for o in orders:
        order_id = o.get("order_id") or o.get("id")
        if order_id and not o.get("is_prior"):
            return int(order_id)
    return None


async def _create_in_tm(client: TMClient, body: "OrderIn", phone: str, name: str,
                        price_note: str) -> int:
    return await client.create_order(
        tariff_id=body.tariff_id, crew_group_id=settings.crew_group_id,
        phone=phone, customer=name, source_time=now_tm(),
        addresses=[address(body.src, "Точка на карте (подача)")]
        + ([address(body.dst, "Точка на карте (назначение)")] if body.dst is not None else []),
        comment=" ".join(x for x in ("[Приложение]", name and f"{name}.",
                                     price_note, body.comment.strip()) if x),
        attribute_ids=settings.order_attribute_ids,
    )


async def own_order(order_id: int, phone: str, client: TMClient) -> dict[str, Any] | None:
    """Проверяет, что заказ принадлежит этому номеру. Заказ, принятый оператором
    по телефону, тоже считается своим — сверяем номер в самом заказе."""
    owner = order_owner(order_id)
    if owner == phone:
        return None
    if owner is None:
        try:
            state = await client.order_state(order_id)
        except TMError:
            state = {}
        if phone and normalize_phone(str(state.get("phone") or "")) == phone:
            save_order(order_id, phone)
            return state
    raise HTTPException(status_code=404, detail="Заказ не найден")


def crew_point(raw: Any) -> dict[str, float] | None:
    """crew_coords приходит объектом или массивом из одного объекта."""
    if isinstance(raw, list):
        raw = raw[0] if raw else None
    if isinstance(raw, dict) and raw.get("lat") and raw.get("lon"):
        return {"lat": float(raw["lat"]), "lon": float(raw["lon"])}
    return None


def eta_minutes(crew: dict[str, float] | None, s: dict[str, Any]) -> int | None:
    """Грубая оценка подачи: расстояние по прямой с запасом 40 % при 25 км/ч."""
    if not crew or not s.get("source_lat") or not s.get("source_lon"):
        return None
    km = distance_km((crew["lat"], crew["lon"]),
                     (float(s["source_lat"]), float(s["source_lon"])))
    return max(1, round(km * 1.4 / 25 * 60))


async def driver_card(request: Request, client: TMClient, driver_id: Any) -> dict[str, str]:
    if not driver_id or not (settings.show_driver_name or settings.show_driver_phone):
        return {"name": "", "phone": ""}

    async def load() -> dict[str, str]:
        try:
            d = await client.driver_info(int(driver_id))
        except TMError:
            return {"name": "", "phone": ""}
        name = str(d.get("name_for_taxophone") or "").strip()
        if not name:  # в базе ФИО целиком — клиенту показываем только имя
            parts = str(d.get("name") or "").split()
            name = parts[1] if len(parts) > 1 else (parts[0] if parts else "")
        phone = str(d.get("mobile_phone") or "").strip()
        for p in d.get("phones") or []:
            if p.get("use_for_call") and p.get("phone"):
                phone = str(p["phone"]).strip()
                break
        return {"name": name if settings.show_driver_name else "",
                "phone": phone if settings.show_driver_phone else ""}

    return await cached(request, f"driver:{driver_id}", 600, load)


@app.get("/api/orders/active")
async def active_order(phone: str = Depends(current_phone), client: TMClient = Depends(tm)):
    """Текущий заказ этого номера, в том числе принятый оператором по телефону."""
    try:
        orders = await client.current_orders(phone)
    except TMError:
        orders = []
    for o in orders:
        order_id = o.get("order_id") or o.get("id")
        if order_id and not o.get("is_prior"):
            save_order(int(order_id), phone)
            return {"order_id": int(order_id)}
    return {"order_id": None}


@app.get("/api/orders/{order_id}")
async def order_status(order_id: int, request: Request, phone: str = Depends(current_phone),
                       client: TMClient = Depends(tm)):
    s = await own_order(order_id, phone, client) or await client.order_state(order_id)
    car = " ".join(str(s.get(k, "")).strip()
                   for k in ("car_color", "car_mark", "car_model")).strip()
    crew = crew_point(s.get("crew_coords"))
    kind = s.get("state_kind")
    driver = await driver_card(request, client, s.get("driver_id"))
    return {
        "order_id": order_id,
        "state_id": s.get("state_id"),
        "state_kind": kind,
        "car": car,
        "car_number": s.get("car_number") or "",
        "crew": crew,
        "eta_min": eta_minutes(crew, s) if kind == "driver_assigned" else None,
        "driver_name": driver["name"],
        "driver_phone": driver["phone"],
        "from": s.get("source") or "",
        "to": s.get("destination") or "",
        "sum": s.get("total_sum") or s.get("sum"),
        # для экрана «детали поездки»
        "tariff": tariff_label(order_tariff(order_id) or s.get("tariff_id"))[0],
        "tariff_car": tariff_label(order_tariff(order_id) or s.get("tariff_id"))[1],
        "created": iso_time(s.get("start_time")),
        "source_time": iso_time(s.get("source_time")),
        "finish_time": iso_time(s.get("finish_time")),
        "from_point": point(s.get("source_lat"), s.get("source_lon")),
        "to_point": point(s.get("destination_lat"), s.get("destination_lon")),
    }


def tariff_label(tariff_id: Any) -> tuple[str, str]:
    """(название тарифа, картинка машины) из TARIFF_LABELS."""
    try:
        tid = int(tariff_id)
    except (TypeError, ValueError):
        return ("", "")
    return settings.tariff_labels.get(tid, ("", ""))


@app.post("/api/orders/{order_id}/cancel")
async def cancel_order(order_id: int, phone: str = Depends(current_phone),
                       client: TMClient = Depends(tm)):
    await own_order(order_id, phone, client)
    await client.change_state(order_id, settings.cancel_state_id)
    return {"ok": True}


class ReviewIn(BaseModel):
    rating: int = Field(ge=1, le=5)
    text: str = Field(default="", max_length=500)


@app.post("/api/orders/{order_id}/review")
async def review(order_id: int, body: ReviewIn, phone: str = Depends(current_phone),
                 client: TMClient = Depends(tm)):
    await own_order(order_id, phone, client)
    rate_limit(f"review:{phone}:{order_id}", limit=2, window_sec=3600)
    await client.save_feedback(phone=phone, order_id=order_id,
                               rating=body.rating, text=body.text.strip())
    return {"ok": True}


# ---------- история поездок ----------


def iso_time(tm_time: Any) -> str:
    """'20261129180002' -> '2026-11-29T18:00:02'"""
    t = str(tm_time or "")
    if len(t) < 14:
        return ""
    return f"{t[0:4]}-{t[4:6]}-{t[6:8]}T{t[8:10]}:{t[10:12]}:{t[12:14]}"


@app.get("/api/history")
async def history(request: Request, phone: str = Depends(current_phone),
                  client: TMClient = Depends(tm)):
    """Последние 30 поездок за 90 дней."""
    rate_limit("hist:" + phone, limit=20, window_sec=60)
    states = await cached(request, "states", 3600, client.order_states)
    finished_ids = {s["id"] for s in states if s.get("state_type") == "finished"}
    now = datetime.now()
    try:
        orders = await client.finished_orders(
            phone, (now - timedelta(days=90)).strftime("%Y%m%d%H%M%S"),
            now.strftime("%Y%m%d%H%M%S"))
    except TMError:
        orders = []
    items = []
    for o in orders:
        order_id = o.get("id") or o.get("order_id")
        if not order_id:
            continue
        save_order(int(order_id), phone)
        items.append({
            "order_id": int(order_id),
            "time": iso_time(o.get("finish_time") or o.get("source_time") or o.get("start_time")),
            "from": o.get("source") or "",
            "to": o.get("destination") or "",
            "sum": o.get("total_sum") or o.get("sum") or 0,
            "finished": o.get("state_id") in finished_ids,
        })
    items.sort(key=lambda x: x["time"], reverse=True)
    return {"items": items[:30]}
