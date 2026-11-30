"""Настройки посредника. Все значения берутся из файла .env рядом с run.bat."""
import os
from pathlib import Path

from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")


def _ints(value: str) -> list[int]:
    return [int(x) for x in value.replace(";", ",").split(",") if x.strip()]


def _labels(value: str) -> dict[int, tuple[str, str]]:
    """'46=Ekonom|spark,3=Komfort|cobalt' -> {46: ('Ekonom', 'spark'), 3: ('Komfort', 'cobalt')}"""
    result: dict[int, tuple[str, str]] = {}
    for part in value.split(","):
        if "=" not in part:
            continue
        tariff_id, label = part.split("=", 1)
        name, _, car = label.partition("|")
        result[int(tariff_id.strip())] = (name.strip(), car.strip())
    return result


def normalize_phone(raw: str) -> str:
    """Оставляет только цифры: '+998 99 899-85-25' -> '998998998525'."""
    return "".join(ch for ch in raw if ch.isdigit())


class Settings:
    # Такси-Мастер
    tm_host: str = os.getenv("TM_HOST", "127.0.0.1")
    tm_port: int = int(os.getenv("TM_PORT", "9089"))
    tm_scheme: str = os.getenv("TM_SCHEME", "auto")  # auto | https | http
    tm_secret: str = os.getenv("TM_SECRET", "")

    # Что разрешено клиенту
    tariff_ids: list[int] = _ints(os.getenv("TARIFF_IDS", "46"))
    # Как тариф называется в приложении и какая машина на карточке
    tariff_labels: dict[int, tuple[str, str]] = _labels(os.getenv("TARIFF_LABELS", ""))
    crew_group_id: int = int(os.getenv("CREW_GROUP_ID", "2"))
    cancel_state_id: int = int(os.getenv("CANCEL_STATE_ID", "34"))

    # Вход: в тестовой версии пускаем только номера из списка
    allowed_phones: set[str] = {
        normalize_phone(p) for p in os.getenv("ALLOWED_PHONES", "").split(",") if p.strip()
    }

    # Что показывать клиенту про водителя
    show_driver_name: bool = os.getenv("SHOW_DRIVER_NAME", "true").lower() == "true"
    show_driver_phone: bool = os.getenv("SHOW_DRIVER_PHONE", "false").lower() == "true"

    # Посредник стоит за туннелем или обратным прокси (адрес клиента берём из заголовка)
    trust_proxy: bool = os.getenv("TRUST_PROXY", "false").lower() == "true"

    # Токены приложения
    jwt_secret: str = os.getenv("JWT_SECRET", "")
    token_days: int = int(os.getenv("TOKEN_DAYS", "30"))

    db_path: str = os.getenv("DB_PATH", str(BASE_DIR / "orders.db"))

    def check(self) -> None:
        missing = [
            name
            for name, value in (("TM_SECRET", self.tm_secret), ("JWT_SECRET", self.jwt_secret))
            if not value
        ]
        if missing:
            raise RuntimeError("В файле .env не заполнено: " + ", ".join(missing))
        if len(self.jwt_secret) < 32:
            raise RuntimeError("JWT_SECRET должен быть не короче 32 символов")


settings = Settings()
