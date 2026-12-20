# Ізоляція помилок
Після трьох отримань без успішної обробки SQS переміщує подію до iot-dead, де вона зберігається до 14 днів. Видимість основної черги відновлюється через 180 секунд. Для перевірки з lab3 у PowerShell надіслати порожній об’єкт прямо в тестову чергу, запустити емулятор і перевірити історію справних подій.

```powershell
aws sqs send-message --region eu-central-1 --queue-url (terraform -chdir=terraform output -raw queue) --message-body '{}'
aws sqs receive-message --region eu-central-1 --queue-url (terraform -chdir=terraform output -raw dead) --wait-time-seconds 10
```

Другу команду виконати після повторів, орієнтовно через 9–10 хвилин. Оператор порівнює ID з журналом Lambda, виправляє причину та повторно надсилає валідні дані. Локально перевірено вибір невдалого ID. Переміщення між чергами AWS потребує хмарної демонстрації.
