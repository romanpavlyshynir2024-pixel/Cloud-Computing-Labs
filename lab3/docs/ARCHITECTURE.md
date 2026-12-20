# Потік телеметрії
```mermaid
flowchart TD
 E[Три датчики] -->|POST| G[API Gateway]
 G --> I[Lambda ingest]
 I --> Q[SQS]
 Q --> P[Lambda process]
 Q -->|Три невдалі спроби| D[DLQ]
 P -->|Data API| A[(Aurora PostgreSQL)]
 C[Клієнт] -->|GET| G
 G --> H[Lambda history]
 H -->|Data API| A
 H -->|JSON через шлюз| C
```
Шлюз маршрутизує HTTP-запити. Ingest перевіряє ключ і структуру. Черга згладжує піки. Process позначає аномалії, Aurora зберігає історію, history фільтрує за датчиком і часом. DLQ ізолює несправні події.
