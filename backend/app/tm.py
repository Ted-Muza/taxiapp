"""Клиент к TM API (Common API) Такси-Мастера.

Подпись: заголовок Signature = MD5(строка параметров + секретный ключ).
Для GET строка параметров — это query string, для POST — тело запроса.
"""
import hashlib
import json
import logging
import ssl
from typing import Any
from urllib.parse import urlencode

import httpx


log = logging.getLogger("tm")


def _legacy_ssl_context() -> ssl.SSLContext:
    """TM API работает на самоподписанном сертификате и может предлагать
    только старые версии TLS. Ходим мы к нему по локальному адресу,
    поэтому проверку сертификата отключаем и разрешаем старые протоколы."""
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    try:
        ctx.minimum_version = ssl.TLSVersion.TLSv1
        ctx.set_ciphers("ALL:@SECLEVEL=0")
        ctx.options |= getattr(ssl, "OP_LEGACY_SERVER_CONNECT", 0x4)
    except (ValueError, ssl.SSLError):
        pass  # эта сборка OpenSSL не умеет старые протоколы — пробуем как есть
    return ctx


class TMError(Exception):
    """Такси-Мастер ответил кодом, отличным от 0."""

    def __init__(self, code: int, descr: str):
        super().__init__(f"TM API code={code}: {descr}")
        self.code = code
        self.descr = descr


class TMUnavailable(Exception):
    """Такси-Мастер не отвечает."""


class TMClient:
    def __init__(self, host: str, port: int, secret: str, scheme: str = "auto",
                 transport: httpx.AsyncBaseTransport | None = None):
        self._host = host
        self._port = port
        self._secret = secret
        self._schemes = ["https", "http"] if scheme == "auto" else [scheme]
        # trust_env=False: не ходить к локальному TM API через системный прокси.
        self._http = httpx.AsyncClient(verify=_legacy_ssl_context(), timeout=15.0,
                                       transport=transport, trust_env=False)

    async def close(self) -> None:
        await self._http.aclose()

    def _sign(self, params: str) -> str:
        return hashlib.md5((params + self._secret).encode("utf-8")).hexdigest()

    def _url(self, scheme: str, method: str) -> str:
        return f"{scheme}://{self._host}:{self._port}/common_api/1.0/{method}"

    async def _send(self, http_method: str, method: str, *, query: str = "",
                    body: str = "", content_type: str = "") -> dict[str, Any]:
        signed = query if http_method == "GET" else body
        headers = {"Signature": self._sign(signed)}
        if content_type:
            headers["Content-Type"] = content_type

        last_error: Exception | None = None
        for scheme in list(self._schemes):
            url = self._url(scheme, method) + (f"?{query}" if query else "")
            try:
                resp = await self._http.request(
                    http_method, url, headers=headers,
                    content=body.encode("utf-8") if body else None,
                )
            except (httpx.HTTPError, ssl.SSLError, OSError) as exc:
                # нет связи или не тот протокол — пробуем следующий
                last_error = exc
                log.warning("TM API %s: %s: %s", scheme, type(exc).__name__, exc)
                continue
            try:
                payload = resp.json()
            except ValueError:
                last_error = ValueError(
                    f"{scheme}: HTTP {resp.status_code}, ответ не JSON: {resp.text[:120]!r}")
                log.warning("TM API %s", last_error)
                continue
            # запоминаем протокол, который сработал
            self._schemes = [scheme]
            code = int(payload.get("code", -1))
            if code != 0:
                raise TMError(code, str(payload.get("descr", "")))
            return payload.get("data") or {}
        raise TMUnavailable(
            f"{type(last_error).__name__}: {last_error}" if last_error else "нет ответа")

    async def get(self, method: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
        query = urlencode(params or {})
        return await self._send("GET", method, query=query)

    async def post_json(self, method: str, data: dict[str, Any]) -> dict[str, Any]:
        body = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
        return await self._send("POST", method, body=body, content_type="application/json")

    async def post_form(self, method: str, data: dict[str, Any]) -> dict[str, Any]:
        body = urlencode(data)
        return await self._send("POST", method, body=body,
                                content_type="application/x-www-form-urlencoded")

    # ---- Запросы, которые нужны приложению ----

    async def ping(self) -> None:
        await self.get("ping")

    async def tariffs(self) -> list[dict[str, Any]]:
        data = await self.get("get_tariffs_list")
        return data.get("tariffs", [])

    async def calc_cost(self, *, tariff_id: int, crew_group_id: int, phone: str,
                        source_time: str, src: tuple[float, float],
                        dst: tuple[float, float], distance_km: float | None = None) -> dict[str, Any]:
        """Цена по тарифу. Если [distance_km] задан, Такси-Мастер считает по нашему
        расстоянию: его собственная прокладка маршрута у нас не настроена и даёт 0 км."""
        body: dict[str, Any] = {
            "tariff_id": tariff_id,
            "source_time": source_time,
            "source_lat": src[0], "source_lon": src[1],
            "dest_lat": dst[0], "dest_lon": dst[1],
            "phone": phone,
            "crew_group_id": crew_group_id,
            "analyze_route": distance_km is None,
        }
        if distance_km is not None:
            body["distance_city"] = round(distance_km, 2)
            body["distance_country"] = 0
        return await self.post_json("calc_order_cost2", body)

    async def create_order(self, *, tariff_id: int, crew_group_id: int, phone: str,
                           customer: str, source_time: str, addresses: list[dict[str, Any]],
                           comment: str, attribute_ids: list[int] | None = None) -> int:
        """[attribute_ids] — логические атрибуты заказа (метка для водителя в TMDriver).
        Если Такси-Мастер не принял заказ с атрибутами, создаём его без них:
        заказ клиента важнее метки."""
        order: dict[str, Any] = {
            "source_time": source_time,
            "server_time_offset": 0,
            "is_prior": False,
            "check_duplicate": True,
            "phone": phone,
            "phone_to_dial": phone,
            "customer": customer,
            "comment": comment,
            "crew_group_id": crew_group_id,
            "tariff_id": tariff_id,
            "addresses": addresses,
        }
        if attribute_ids:
            marked = {**order, "attribute_values": [
                {"id": attr_id, "bool_value": True} for attr_id in attribute_ids]}
            try:
                data = await self.post_json("create_order2", marked)
                return int(data["order_id"])
            except TMError as exc:
                # Ошибка = заказ не создан, поэтому повтор не даст дубля.
                log.warning("Заказ с атрибутами %s не принят (%s) — создаём без них",
                            attribute_ids, exc)
        data = await self.post_json("create_order2", order)
        return int(data["order_id"])

    async def send_sms(self, phone: str, message: str) -> None:
        await self.post_form("send_sms", {"phone": phone, "message": message})

    async def order_state(self, order_id: int) -> dict[str, Any]:
        return await self.get("get_order_state", {"order_id": order_id})

    async def change_state(self, order_id: int, new_state: int) -> None:
        await self.post_form("change_order_state",
                             {"order_id": order_id, "new_state": new_state})

    async def order_states(self) -> list[dict[str, Any]]:
        data = await self.get("get_order_states_list")
        return data.get("order_states", [])

    async def addresses_like(self, text: str, limit: int = 10) -> list[dict[str, Any]]:
        data = await self.get("get_addresses_like2", {
            "get_streets": "true", "get_points": "true", "get_houses": "true",
            "address": text, "max_addresses_count": limit,
        })
        return data.get("addresses", [])

    async def nearest_address(self, lat: float, lon: float, radius: int = 200) -> dict[str, Any]:
        return await self.get("find_nearest_address",
                              {"lat": lat, "lon": lon, "radius": radius})

    async def driver_info(self, driver_id: int) -> dict[str, Any]:
        return await self.get("get_driver_info", {"driver_id": driver_id})

    async def crews_coords(self) -> list[dict[str, Any]]:
        data = await self.get("get_crews_coords")
        return data.get("crews_coords", [])

    async def current_orders(self, phone: str) -> list[dict[str, Any]]:
        data = await self.get("get_current_orders", {"phone": phone})
        return data.get("orders", [])

    async def finished_orders(self, phone: str, start: str, finish: str) -> list[dict[str, Any]]:
        data = await self.get("get_finished_orders",
                              {"start_time": start, "finish_time": finish, "phone": phone})
        return data.get("orders", [])

    async def analyze_phone(self, phone: str) -> dict[str, Any]:
        return await self.get("analyze_phone", {"phone": phone, "search_in_clients": "true"})

    async def client_info(self, client_id: int) -> dict[str, Any]:
        return await self.get("get_client_info", {"client_id": client_id})

    async def save_feedback(self, *, phone: str, order_id: int, rating: int, text: str) -> None:
        await self.post_json("save_client_feed_back", {
            "phone": phone, "rating": rating, "text": text, "order_id": order_id})
