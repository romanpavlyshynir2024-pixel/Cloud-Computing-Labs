# Навантаження FlightLab
У корені встановити python -m pip install httpx PyJWT. Локально запустити docker compose up -d --build, потім python loadtest/run.py. Для вимкнення кешу перед запуском Compose у PowerShell задати $env:CACHE_ENABLED="0". Перезапустити API між режимами.

Для AWS після apply використати PowerShell з доступом ssm:GetParameter до ключа JWT. Скрипт генерує JWT на 15 хвилин у пам’яті. Запускати тільки для власного тестового середовища.

```powershell
$env:URL=terraform -chdir=infra output -raw load_url
$env:USERS="30"
python loadtest/run.py
```

Перед першим прогоном виконати terraform -chdir=infra apply -var="cache_enabled=false", перед другим повторити з true. В обох випадках дочекатись стабільності ECS. Після кожного тесту на FlightLabScale перевірити DesiredTaskCount = RunningTaskCount = 1. Тест створює записи у навчальній БД.
