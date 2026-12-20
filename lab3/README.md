# ЛР №3 • Телеметрія IoT
Павлишин Роман Романович, ІР-32. Три датчики надсилають JSON через API Gateway. Lambda приймає події, SQS буферизує, обробник перевіряє діапазони та записує в Aurora PostgreSQL. Історію повертає окрема Lambda.

Публічна адреса приймача очікує розгортання. З каталогу lab3 після налаштування бюджету ЛР №1 виконати у PowerShell наведені команди. Aurora тарифікується навіть при простої з мінімумом 0,5 ACU.

```powershell
terraform -chdir=terraform init
terraform -chdir=terraform validate
terraform -chdir=terraform apply
$env:URL=terraform -chdir=terraform output -raw url
$env:KEY=terraform -chdir=terraform output -raw key
"$env:URL/measurements"
python -m pip install httpx
python emulator/main.py
Invoke-RestMethod "$env:URL/sensors/temperature-01/history?limit=5" -Headers @{"x-api-key"=$env:KEY}
```

Вказати надруковану адресу в README після запуску. Ключ зберігати локально. Після перевірки terraform -chdir=terraform destroy видаляє також дані.

[Емулятор](emulator/README.md) · [Архітектура](docs/ARCHITECTURE.md) · [Приймання](docs/INGEST.md) · [Обробка](docs/PROCESSING.md) · [Дані](docs/DATA.md) · [DLQ](docs/DLQ.md). Код Lambda у functions/api.py, ресурси у terraform/main.tf.

Локальний тест local_test.py використовує HTTP, PostgreSQL, тимчасову таблицю та програмні замінники SQS і RDS Data API. Потрібні httpx, psycopg[binary] та TEST_DSN із підключенням до тестової PostgreSQL. За 2 с отримано 67 подій трьох типів без помилок передавання. Після додавання дубля й одного некоректного повідомлення з 69 елементів збережено 67 рядків. Історія температури містила 25 записів у зворотному порядку.

## Додаткові локальні перевірки

За тих самих умов, що для local_test.py, виконати python iot.py для 15-секундного тесту та python validation.py для восьми перевірок API. Результати збережено у файлах iot.txt і validation.txt.

## Контрольний запуск у Windows
Команда py iot.py за 15 секунд передала 506 вимірювань без помилок. У тимчасовій таблиці PostgreSQL перевірено 177 показів температури, 177 показів вологості та 152 покази освітленості. Обробник позначив 5 аномалій вологості. До тестового пакета додано один дублікат і один порожній об’єкт bad. Лише bad повернуто для повторної обробки.

[Результат запуску](docs/windows-iot.png) · [Перевірка API та Terraform](docs/windows-terraform.png)

[Стан PostgreSQL у Docker та перевірка готовності](docs/postgres.png)
