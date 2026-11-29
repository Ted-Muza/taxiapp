"""Клиент к TM API (Common API) Такси-Мастера.

Подпись: заголовок Signature = MD5(строка параметров + секретный ключ).
Для GET строка параметров — это query string, для POST — тело запроса.
"""
import hashlib
import json
from typing import Any
from urllib.parse import urlencode

import httpx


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
        # TM API работает на самоподписанном сертификате, а ходим мы к нему
        # только по локальному адресу, поэтому проверку сертификата отключаем.
        self._http = httpx.AsyncClient(verify=False, timeout=15.0, transport=transport)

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
            except httpx.HTTPError as exc:  # нет связи или не тот протокол
                last_error = exc
                continue
            # запоминаем протокол, который сработал
            self._schemes = [scheme]
            try:
                payload = resp.json()
            except ValueError as exc:
                raise TMUnavailable(f"Непонятный ответ TM API: {resp.text[:200]}") from exc
            code = int(payload.get("code", -1))
            if code != 0:
                raise TMError(code, str(payload.get("descr", "")))
            return payload.get("data") or {}
        raise TMUnavailable(f"TM API не отвечает: {last_error}")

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
                        dst: tuple[float, float]) -> dict[str, Any]:
        return await self.post_json("calc_order_cost2", {
            "tariff_id": tariff_id,
            "source_time": source_time,
            "source_lat": src[0], "source_lon": src[1],
            "dest_lat": dst[0], "dest_lon": dst[1],
            "phone": phone,
            "crew_group_id": crew_group_id,
            "analyze_route": True,
        })

    async def create_order(self, *, tariff_id: int, crew_group_id: int, phone: str,
                           source_time: str, addresses: list[dict[str, Any]],
                           comment: str) -> int:
        data = await self.post_json("create_order2", {
            "source_time": source_time,
            "server_time_offset": 0,
            "is_prior": False,
            "check_duplicate": True,
            "phone": phone,
            "phone_to_dial": phone,
            "comment": comment,
            "crew_group_id": crew_group_id,
            "tariff_id": tariff_id,
            "addresses": addresses,
        })
        return int(data["order_id"])

    async def order_state(self, order_id: int) -> dict[str, Any]:
        return await self.get("get_order_state", {"order_id": order_id})

    async def change_state(self, order_id: int, new_state: int) -> None:
        await self.post_form("change_order_state",
                             {"order_id": order_id, "new_state": new_state})
