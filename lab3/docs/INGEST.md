# Приймання
sensor_id містить до 64 літер ASCII, цифр, дефісів або підкреслень. sensor_type визначає одиницю value — temperature (C), humidity (%) або light (lx). location містить широту від −90 до 90 і довготу від −180 до 180. measured_at задає час UTC.

```bash
curl -X POST "$URL/measurements" -H "x-api-key: $KEY" -H "Content-Type: application/json" -d '{"sensor_id":"temperature-01","sensor_type":"temperature","value":21.5,"unit":"C","location":{"lat":49.84,"lon":24.03},"measured_at":"2026-12-16T12:00:00Z"}'
```

202 з message_id підтверджує прийняття чергою. Некоректний JSON або поле дає 400, помилковий ключ 403. Завдяки черзі приймач не очікує запису SQL, а коротка недоступність БД допускає повтор.
