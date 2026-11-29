import 'app_state.dart';

/// Тексты интерфейса на двух языках.
const Map<String, Map<String, String>> _texts = {
  'title': {'uz': 'Taksi', 'ru': 'Такси'},
  'phone': {'uz': 'Telefon raqam', 'ru': 'Номер телефона'},
  'server': {'uz': 'Server manzili', 'ru': 'Адрес сервера'},
  'login': {'uz': 'Kirish', 'ru': 'Войти'},
  'logout': {'uz': 'Chiqish', 'ru': 'Выйти'},
  'fill_all': {'uz': "Hamma maydonlarni to'ldiring", 'ru': 'Заполните все поля'},
  'where_from': {'uz': 'Qayerdan olib ketamiz?', 'ru': 'Откуда вас забрать?'},
  'where_to': {'uz': 'Qayerga boramiz?', 'ru': 'Куда едем?'},
  'move_map': {
    'uz': "Xaritani suring, belgi kerakli joyda tursin",
    'ru': 'Двигайте карту, чтобы метка встала в нужное место',
  },
  'landmark': {'uz': "Mo'ljal (ixtiyoriy)", 'ru': 'Ориентир (необязательно)'},
  'from_here': {'uz': 'Shu yerdan', 'ru': 'Отсюда'},
  'to_here': {'uz': 'Shu yerga', 'ru': 'Сюда'},
  'back': {'uz': 'Orqaga', 'ru': 'Назад'},
  'choose_tariff': {'uz': 'Tarifni tanlang', 'ru': 'Выберите тариф'},
  'no_tariffs': {
    'uz': "Bu yo'nalish uchun tarif topilmadi",
    'ru': 'Для этого маршрута нет доступных тарифов',
  },
  'comment': {'uz': 'Haydovchiga izoh', 'ru': 'Комментарий водителю'},
  'order': {'uz': 'Buyurtma berish', 'ru': 'Заказать'},
  'sum': {'uz': "so'm", 'ru': 'сум'},
  'order_n': {'uz': 'Buyurtma №', 'ru': 'Заказ №'},
  'cancel': {'uz': 'Bekor qilish', 'ru': 'Отменить заказ'},
  'cancel_q': {'uz': 'Buyurtmani bekor qilasizmi?', 'ru': 'Отменить заказ?'},
  'yes': {'uz': 'Ha', 'ru': 'Да'},
  'no': {'uz': "Yo'q", 'ru': 'Нет'},
  'new_order': {'uz': 'Yangi buyurtma', 'ru': 'Новый заказ'},
  'car': {'uz': 'Mashina', 'ru': 'Машина'},
  'price': {'uz': 'Narxi', 'ru': 'Стоимость'},
  'st_new_order': {'uz': 'Mashina qidirilmoqda…', 'ru': 'Ищем машину…'},
  'st_driver_assigned': {'uz': "Haydovchi yo'lda", 'ru': 'Водитель едет к вам'},
  'st_car_at_place': {'uz': 'Mashina yetib keldi', 'ru': 'Машина на месте'},
  'st_client_inside': {'uz': "Yo'ldasiz", 'ru': 'Вы в пути'},
  'st_finished': {'uz': 'Safar yakunlandi', 'ru': 'Поездка завершена'},
  'st_aborted': {'uz': 'Buyurtma bekor qilindi', 'ru': 'Заказ отменён'},
  'st_unknown': {'uz': 'Holat yangilanmoqda…', 'ru': 'Обновляем статус…'},
  'brand': {'uz': 'Tarvuz Taxi', 'ru': 'Tarvuz Taxi'},
  'enter_phone': {'uz': 'Telefon raqamingizni kiriting', 'ru': 'Введите номер телефона'},
  'test_note': {
    'uz': 'Sinov versiyasi: faqat ruxsat berilgan raqamlar',
    'ru': 'Тестовая версия: вход только для разрешённых номеров',
  },
  'continue': {'uz': 'Davom etish', 'ru': 'Продолжить'},
  'call_order': {'uz': "Qo'ng'iroq orqali buyurtma: 1057", 'ru': 'Заказ по телефону: 1057'},
  'pickup_here': {'uz': 'Olib ketish joyi — xaritadagi belgi', 'ru': 'Место подачи — метка на карте'},
  'pickup_default': {'uz': 'Xaritadagi nuqta', 'ru': 'Точка на карте'},
  'dest_default': {'uz': 'Xaritadagi manzil', 'ru': 'Адрес на карте'},
  'cash': {'uz': 'Naqd pul', 'ru': 'Наличные'},
  'note': {'uz': 'Izoh', 'ru': 'Комментарий'},
  'save': {'uz': 'Saqlash', 'ru': 'Сохранить'},
  'searching': {'uz': 'Mashina qidirilmoqda', 'ru': 'Ищем машину'},
  'searching_sub': {'uz': 'Odatda 1–2 daqiqa vaqt oladi', 'ru': 'Обычно это занимает 1–2 минуты'},
  'operator': {'uz': 'Operator', 'ru': 'Оператор'},
  'cancel_order': {'uz': 'Buyurtmani bekor qilish', 'ru': 'Отменить заказ'},
  'err_network': {
    'uz': "Server bilan aloqa yo'q",
    'ru': 'Нет связи с сервером',
  },
};

String t(String key) {
  final entry = _texts[key];
  if (entry == null) return key;
  return entry[AppState.instance.lang] ?? entry['ru'] ?? key;
}
