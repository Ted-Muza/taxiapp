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


def _test_users(value: str) -> dict[str, str]:
    """'998901234567:parol,998...:parol2' -> {'998901234567': 'parol', ...}"""
    result: dict[str, str] = {}
    for part in value.split(","):
        phone, sep, password = part.strip().partition(":")
        phone = "".join(ch for ch in phone if ch.isdigit())
        if sep and phone and password:
            result[phone] = password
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
    # Логические атрибуты, которые ставятся на каждый заказ из приложения, чтобы
    # водитель видел метку в TMDriver (43 = «Заказ из приложения»). Пусто = не ставить.
    order_attribute_ids: list[int] = _ints(os.getenv("ORDER_ATTRIBUTE_IDS", "43"))

    # Вход. Если список не пуст — пускаем только эти номера (закрытый тест).
    # Пустой список = войти может любой, кто подтвердил номер кодом из СМС.
    allowed_phones: set[str] = {
        normalize_phone(p) for p in os.getenv("ALLOWED_PHONES", "").split(",") if p.strip()
    }

    # Тестовые пользователи: входят по паролю вместо СМС
    test_users: dict[str, str] = _test_users(os.getenv("TEST_USERS", ""))

    # СМС с кодом входа: "" (выключено) | tm | eskiz
    sms_provider: str = os.getenv("SMS_PROVIDER", "").strip().lower()
    sms_text: str = os.getenv("SMS_TEXT", "Kodni hech kimga bermang! Tarvuz Taxi mobil ilovasiga kirish uchun tasdiqlash kodi: {code}")
    eskiz_email: str = os.getenv("ESKIZ_EMAIL", "")
    eskiz_password: str = os.getenv("ESKIZ_PASSWORD", "")
    eskiz_from: str = os.getenv("ESKIZ_FROM", "4546")

    # Общий предел запросов с одного адреса в минуту
    # Расстояние для цены: по прямой × коэффициент извилистости дорог.
    # ROUTE_FACTOR=0 — пусть Такси-Мастер сам прокладывает маршрут по своей карте.
    route_factor: float = float(os.getenv("ROUTE_FACTOR", "1.3"))
    ip_limit_per_min: int = int(os.getenv("IP_LIMIT_PER_MIN", "400"))

    # Что показывать клиенту про водителя
    show_driver_name: bool = os.getenv("SHOW_DRIVER_NAME", "true").lower() == "true"
    show_driver_phone: bool = os.getenv("SHOW_DRIVER_PHONE", "false").lower() == "true"

    # Посредник стоит за туннелем или обратным прокси (адрес клиента берём из заголовка)
    trust_proxy: bool = os.getenv("TRUST_PROXY", "false").lower() == "true"

    # Токены приложения
    jwt_secret: str = os.getenv("JWT_SECRET", "")
    token_days: int = int(os.getenv("TOKEN_DAYS", "30"))

    db_path: str = os.getenv("DB_PATH", str(BASE_DIR / "orders.db"))

    # Папка с картой (uzbekistan.pmtiles)
    maps_dir: str = os.getenv("MAPS_DIR", str(BASE_DIR / "maps"))

    # Файл с контактами поддержки, акциями и новостями
    content_file: str = os.getenv("CONTENT_FILE", str(BASE_DIR / "content.json"))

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
        weak = [p for p, pw in self.test_users.items() if len(pw) < 8]
        if weak:
            raise RuntimeError("TEST_USERS: пароль должен быть не короче 8 символов")
        if self.sms_provider == "eskiz" and not (self.eskiz_email and self.eskiz_password):
            raise RuntimeError("Для SMS_PROVIDER=eskiz заполните ESKIZ_EMAIL и ESKIZ_PASSWORD")

    def phone_allowed(self, phone: str) -> bool:
        if phone in self.test_users:
            return True
        return not self.allowed_phones or phone in self.allowed_phones


settings = Settings()
