"""Отправка СМС с кодом входа.

SMS_PROVIDER в .env:
  (пусто) — СМС не подключены, войти могут только тестовые пользователи;
  tm      — через Такси-Мастер (запрос send_sms, нужен настроенный СМС-сервер в ТМ);
  eskiz   — через Eskiz.uz (нужны ESKIZ_EMAIL и ESKIZ_PASSWORD).
"""
import time

import httpx

from .config import settings
from .tm import TMClient


class SmsError(Exception):
    pass


_eskiz_token: tuple[str, float] = ("", 0.0)


async def _eskiz_login(http: httpx.AsyncClient) -> str:
    global _eskiz_token
    if _eskiz_token[0] and time.monotonic() < _eskiz_token[1]:
        return _eskiz_token[0]
    r = await http.post("https://notify.eskiz.uz/api/auth/login",
                        data={"email": settings.eskiz_email,
                              "password": settings.eskiz_password})
    if r.status_code != 200:
        raise SmsError(f"Eskiz: вход не удался ({r.status_code}): {r.text[:300]}")
    token = r.json()["data"]["token"]
    _eskiz_token = (token, time.monotonic() + 20 * 24 * 3600)
    return token


async def _send_eskiz(phone: str, text: str) -> None:
    global _eskiz_token
    async with httpx.AsyncClient(timeout=15) as http:
        for attempt in (1, 2):
            token = await _eskiz_login(http)
            r = await http.post("https://notify.eskiz.uz/api/message/sms/send",
                                headers={"Authorization": f"Bearer {token}"},
                                data={"mobile_phone": phone, "message": text,
                                      "from": settings.eskiz_from})
            if r.status_code == 401 and attempt == 1:
                _eskiz_token = ("", 0.0)  # токен устарел — берём новый
                continue
            if r.status_code != 200:
                raise SmsError(f"Eskiz: СМС не отправлено ({r.status_code}): {r.text[:300]}")
            return


def enabled() -> bool:
    return settings.sms_provider in ("tm", "eskiz")


async def send_code(tm: TMClient, phone: str, code: str) -> None:
    text = settings.sms_text.replace("{code}", code)
    try:
        if settings.sms_provider == "tm":
            await tm.send_sms(phone, text)
        elif settings.sms_provider == "eskiz":
            await _send_eskiz(phone, text)
        else:
            raise SmsError("СМС не подключены")
    except SmsError:
        raise
    except Exception as exc:  # сеть, ответ не того вида, отказ Такси-Мастера
        raise SmsError(str(exc)) from exc
