# Історія
Єдина таблиця measurements має sensor_id text, measured_at timestamptz, sensor_type text, value double precision, unit text, lat і lon double precision, anomaly boolean. Спільні поля дозволяють один запит для всіх типів. Первинний ключ (sensor_id, measured_at) створює B-tree для діапазону й зворотного сканування. Межі включні, limit від 1 до 500.

```bash
curl -H "x-api-key: $KEY" "$URL/sensors/temperature-01/history?from=2026-12-16T11:59:00Z&to=2026-12-16T12:01:00Z&limit=1"
```

Приклад відповіді після обробки події з INGEST.md

```json
[{"sensor_id":"temperature-01","sensor_type":"temperature","value":21.5,"unit":"C","location":{"lat":49.84,"lon":24.03},"measured_at":"2026-12-16T12:00:00+00:00","anomaly":false}]
```

Lambda викликає RDS Data API через IAM з ARN кластера й секрету Secrets Manager. При прямому підключенні паралельні виклики могли б вичерпати ліміт SQL-з’єднань. Data API керує підключеннями, а обробник має до п’яти паралельних викликів від SQS.
