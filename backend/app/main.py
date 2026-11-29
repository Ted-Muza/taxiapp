"""Посредник между мобильным приложением и Такси-Мастером.

Приложение знает только этот сервер. Секретный ключ TM API хранится здесь
и в телефон не попадает.
"""
import sqlite3
import time
from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
from typing import Any

import jwt
from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from .config import normalize_phone, settings
from .tm import TMClient, TMError, TMUnavailable

# ---------- база: какой заказ какому номеру принадлежит ----------


def db() -> sqlite3.Connection:
    conn = sqlite3.connect(settings.db_path)
    conn.execute(
        "CREATE TABLE IF NOT EXISTS orders ("
        "order_id INTEGER PRIMARY KEY, phone TEXT NOT NULL, created_at INTEGER NOT NULL)"
    )
    return conn


def save_order(order_id: int, phone: str) -> None:
    with db() as conn:
        conn.execute("INSERT OR REPLACE INTO orders VALUES (?, ?, ?)",
                     (order_id, phone, int(time.time())))


def order_owner(order_id: int) -> str | None:
    with db() as conn:
        row = conn.execute("SELECT phone FROM orders WHERE order_id = ?",
                           (order_id,)).fetchone()
    return row[0] if row else None


# ---------- приложение ----------


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings.check()
    if getattr(app.state, "tm", None) is None:
        app.state.tm = TMClient(settings.tm_host, settings.tm_port,
                                settings.tm_secret, settings.tm_scheme)
    yield
    await app.state.tm.close()


app = FastAPI(title="Taxi app backend", lifespan=lifespan)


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


# ---------- вход ----------


class LoginIn(BaseModel):
    phone: str = Field(min_length=7, max_length=30)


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
    if phone not in settings.allowed_phones:
        raise HTTPException(status_code=401, detail="Номер не допущен к тесту")
    return phone


@app.post("/api/login")
async def login(body: LoginIn):
    phone = normalize_phone(body.phone)
    if phone not in settings.allowed_phones:
        raise HTTPException(status_code=403, detail="Этот номер не допущен к тесту")
    return {"token": make_token(phone), "phone": phone}


# ---------- тарифы и цена ----------


class Point(BaseModel):
    lat: float = Field(ge=-90, le=90)
    lon: float = Field(ge=-180, le=180)
    text: str = Field(default="", max_length=200)


class QuoteIn(BaseModel):
    src: Point
    dst: Point


def now_tm() -> str:
    """Время в формате Такси-Мастера. Посредник стоит на том же компьютере,
    поэтому местное время совпадает с временем сервера ТМ."""
    return datetime.now().strftime("%Y%m%d%H%M%S")


async def allowed_tariffs(client: TMClient) -> list[dict[str, Any]]:
    by_id = {t["id"]: t for t in await client.tariffs()}
    return [by_id[i] for i in settings.tariff_ids
            if i in by_id and by_id[i].get("is_active", True)]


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


@app.post("/api/quote")
async def quote(body: QuoteIn, phone: str = Depends(current_phone),
                client: TMClient = Depends(tm)):
    """Цена поездки по каждому разрешённому тарифу."""
    result = []
    for tariff in await allowed_tariffs(client):
        try:
            cost = await client.calc_cost(
                tariff_id=tariff["id"], crew_group_id=settings.crew_group_id,
                phone=phone, source_time=now_tm(),
                src=(body.src.lat, body.src.lon), dst=(body.dst.lat, body.dst.lon),
            )
        except TMError:
            continue  # тариф не считается для этого маршрута — не показываем
        label, car = settings.tariff_labels.get(tariff["id"], ("", ""))
        result.append({"tariff_id": tariff["id"],
                       "name": label or tariff["name"].strip(),
                       "car": car, "sum": cost.get("sum")})
    return {"tariffs": result}


# ---------- заказы ----------


class OrderIn(BaseModel):
    src: Point
    dst: Point
    tariff_id: int
    comment: str = Field(default="", max_length=300)


def address(point: Point, fallback: str) -> dict[str, Any]:
    return {"address": point.text.strip() or fallback, "lat": point.lat, "lon": point.lon}


@app.post("/api/orders")
async def create_order(body: OrderIn, phone: str = Depends(current_phone),
                       client: TMClient = Depends(tm)):
    if body.tariff_id not in settings.tariff_ids:
        raise HTTPException(status_code=400, detail="Тариф недоступен")
    order_id = await client.create_order(
        tariff_id=body.tariff_id, crew_group_id=settings.crew_group_id,
        phone=phone, source_time=now_tm(),
        addresses=[address(body.src, "Точка на карте (подача)"),
                   address(body.dst, "Точка на карте (назначение)")],
        comment=("[Приложение] " + body.comment).strip(),
    )
    save_order(order_id, phone)
    return {"order_id": order_id}


def own_order(order_id: int, phone: str) -> None:
    if order_owner(order_id) != phone:
        raise HTTPException(status_code=404, detail="Заказ не найден")


def crew_point(raw: Any) -> dict[str, float] | None:
    """crew_coords приходит объектом или массивом из одного объекта."""
    if isinstance(raw, list):
        raw = raw[0] if raw else None
    if isinstance(raw, dict) and raw.get("lat") and raw.get("lon"):
        return {"lat": float(raw["lat"]), "lon": float(raw["lon"])}
    return None


@app.get("/api/orders/{order_id}")
async def order_status(order_id: int, phone: str = Depends(current_phone),
                       client: TMClient = Depends(tm)):
    own_order(order_id, phone)
    s = await client.order_state(order_id)
    car = " ".join(str(s.get(k, "")).strip()
                   for k in ("car_color", "car_mark", "car_model")).strip()
    return {
        "order_id": order_id,
        "state_id": s.get("state_id"),
        "state_kind": s.get("state_kind"),
        "car": car,
        "car_number": s.get("car_number") or "",
        "crew": crew_point(s.get("crew_coords")),
        "sum": s.get("total_sum") or s.get("sum"),
    }


@app.post("/api/orders/{order_id}/cancel")
async def cancel_order(order_id: int, phone: str = Depends(current_phone),
                       client: TMClient = Depends(tm)):
    own_order(order_id, phone)
    await client.change_state(order_id, settings.cancel_state_id)
    return {"ok": True}
