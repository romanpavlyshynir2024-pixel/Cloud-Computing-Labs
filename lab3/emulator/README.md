# Емулятор
Із каталогу lab3 після встановлення URL та KEY за основною інструкцією виконати python emulator/main.py. Альтернатива для Docker наведена нижче.

```sh
docker build -t iot-demo emulator
docker run --rm -e URL -e KEY iot-demo
```

TEMPERATURE_MS, HUMIDITY_MS, LIGHT_MS задають інтервали від 20 до 100 мс. Типові значення 80, 90 і 100. SECONDS_RUN за замовчуванням 300, для демонстрації 300–600. Наприкінці sent показує кількість HTTP 202, errors — відмови, пропуски та мережеві помилки.
