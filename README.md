# FlightLab • Лабораторні роботи №1–3

**Павлишин Роман Романович · ІР-32 · №13**

| Робота | Звіт | Матеріали |
|---|---|---|
| №1. REST API авіарейсів | [Word](Lab_1_Pavlyshyn.docx) | [Код першої версії](https://github.com/romanpavlyshynir2024-pixel/Cloud-Computing-Labs/tree/5d81368) |
| №2. Масштабування та кешування | [Word](Lab_2_Pavlyshyn.docx) | [Обидва 10-хвилинні прогони](docs/LOADTEST.md) |
| №3. Телеметрія IoT | [Word](lab3/Lab_3_Pavlyshyn.docx) | [Емулятор, функції та Terraform](lab3/README.md) |

У корені міститься спільний API першої та другої робіт із кешуванням.  ЛР №2 — [масштабування](docs/AUTOSCALING.md), [тест](docs/LOADTEST.md), [сповіщення](docs/ALERTS.md), [кеш](docs/CACHE.md). Перевірки проведені локально. Результати AWS потребують розгортання.

Розгортання REST API в AWS. Навчальний сервіс зберігає номер рейсу, аеропорти відправлення й прибуття. Приклад рейсу FL132 з Варшави (WAW) до Франкфурта (FRA) є умовним. Пошук повертає до 100 останніх записів.

Публічна адреса — з’явиться після розгортання та запуску `python setup_repo.py`.

## 1. Локальна перевірка

Розпакуй ZIP, відкрий PowerShell у каталозі з цим README. Запусти Docker Desktop у режимі Linux containers.

```powershell
docker compose up -d --build
docker compose ps
```

Відкрий [Swagger UI](http://127.0.0.1:8000/docs). У POST /demo-token натисни **Try it out → Execute**. Скопіюй значення token без лапок, натисни **Authorize**, встав лише токен. У POST /flights надішли приклад нижче. Очікуваний код — 201.

```json
{"number":"FL132","origin":"WAW","destination":"FRA"}
```

Відкрий [список рейсів](http://127.0.0.1:8000/flights?origin=WAW), запам’ятай id. Виконай обидві команди й онови список після старту API.

```powershell
docker compose down
docker compose up -d
```

Той самий id підтверджує збереження у volume pgdata. Для видалення отримай новий токен, виконай DELETE /flights/{flight_id} з цим id. Відповідь 204 означає успіх. Після Logout повтори POST з коректним тілом та перевір 401. Однакові коди аеропортів із чинним JWT дають 422.

| Маршрут | Призначення | Доступ |
|---|---|---|
| GET / | Версія та commit | Відкритий |
| GET /health | Перевірка SQL-з’єднання | Відкритий |
| GET /flights?origin=WAW | Пошук за аеропортом вильоту | Відкритий |
| POST /flights | Додати рейс | JWT editor |
| DELETE /flights/{flight_id} | Видалити рейс | JWT editor |
| POST /demo-token | Видати JWT на 15 хвилин | Тільки локальний режим |
| GET /docs, /openapi.json | Swagger UI та схема | Відкритий |

Compose прив’язаний до 127.0.0.1. Для одноразового навчального середовища PostgreSQL довіряє контейнерам ізольованої мережі private. Не підключай до неї сторонні контейнери. У хмарі діють окремий пароль і TLS до БД. Публічний ALB використовує HTTP. Не передавай через нього токени чи персональні дані. Для віддаленого запису через API потрібен HTTPS із сертифікатом і довірений видавець JWT. Для демонстрації запису без передачі секретів через інтернет є demo.py.

## 2. Підготовка GitHub та AWS

Потрібні Python 3.12 (команда python), Git, GitHub CLI, Terraform 1.12.2, AWS CLI v2 та Docker Desktop. Використовуй окремий навчальний AWS-акаунт із доступом до VPC, EC2, ECR, ECS, ELB, RDS, IAM, SSM, Budgets, SNS та CloudWatch і створення службових ролей. Увімкни MFA власника, увійди під окремою IAM-ідентичністю з тимчасовими обліковими даними. Перевір обліковий запис командою нижче. Не використовуй root.

**Витрати.** NAT Gateway, балансувальник, публічні IPv4, RDS та Fargate можуть тарифікуватися навіть без запитів. Перевір умови свого акаунта перед apply. Першим ресурсом створюється місячний бюджет 5 USD зі сповіщенням після перевищення 50%. Бюджет не зупиняє ресурси, дані про витрати надходять із затримкою.

```powershell
aws sts get-caller-identity
gh auth login
gh auth setup-git
python configure.py
terraform -chdir=infra init
terraform -chdir=infra fmt -check
terraform -chdir=infra validate
terraform -chdir=infra plan
terraform -chdir=infra apply
```

Під час configure.py введи email. Перевір план до підтвердження. Скрипт використовує стандартний [формат OIDC GitHub](https://docs.github.com/en/actions/reference/security/oidc) для нових репозиторіїв. Для старого формату без ID додай `"legacy_subject": true` у JSON зі змінними перед apply. Регіон — eu-central-1. При першому apply Terraform викликає bootstrap.py для створення й публікації початкового образу. AWS CLI та Terraform мають працювати в одному акаунті. Розраховано на чистий акаунт без наявного GitHub OIDC provider.

Підтвердь підписку SNS у листі AWS. Збережи локальний state до видалення інфраструктури. Він містить секрети. Не публікуй state, tfvars, файли плану та ключі. Перевір git status перед комітом.

```powershell
python setup_repo.py
python demo.py
git add .
git status --short
git commit -m "Deploy FlightLab to AWS"
git push -u origin main
gh run list
gh repo view --web
```

setup_repo.py оновлює цей README та дві змінні Actions — PUBLIC_URL і AWS_ROLE_ARN. demo.py запускає приватне одноразове завдання Fargate із командою python app.py. Воно додає рейс у RDS через ту саму функцію запису. Скрипт читає результат через ALB. Потрібні права RunTask, DescribeTasks, DescribeServices і PassRole. Кожен запуск додає один запис.

## 3. Архітектура та захист

```mermaid
flowchart TD
  U[Користувач] -->|HTTP 80| A[Application Load Balancer]
  A -->|8000| F[FastAPI на ECS Fargate]
  F -->|5432| D[(Приватна RDS PostgreSQL)]
  G[GitHub Actions] -->|OIDC| R[Роль AWS]
  R --> E[Приватний ECR]
  E --> F
  F --> L[CloudWatch]
  L --> S[SNS та email]
```

У двох зонах є по три підмережі. Публічні обслуговують ALB, приватні — Fargate із виходом через NAT, ізольовані — RDS без інтернет-маршруту. Один NAT і одне постійне завдання зменшують кількість ресурсів, але залишають точки відмови. Security groups пропускають до API лише ALB, до SQL лише API.

1. Покажи адресу /, /docs, /health і /flights. Запусти python demo.py, онови /flights і покажи новий id.
2. В app.py зміни VERSION з 1.0.0 на 1.0.1. Виконай команди нижче.
3. У GitHub Actions відкрий новий запуск. Після його завершення онови / і звір поле commit з git rev-parse HEAD. Образ отримує тег SHA та рухомий тег active. ECS примусово запускає нове розгортання, workflow звіряє фактичний SHA.
4. Покажи в CloudWatch дашборд FlightLab, групу /ecs/flightlab і тривогу flightlab-no-healthy-targets. У RDS перевір Publicly accessible = No. Для здачі надай викладачу доступ до приватного репозиторію та посилання на нього.

```powershell
git add app.py
git commit -m "Show version 1.0.1"
git push
gh run list
git rev-parse HEAD
```

## 4. Завершення

Дочекайся завершення Actions і демонстраційного завдання. Видалення знищить навчальну БД без фінального знімка. Перевір акаунт і план видалення. Після destroy перевір відсутність ресурсів лабораторної в AWS, особливо NAT, EIP, ALB, RDS та ECS. Репозиторій залишається для оцінювання.

```powershell
gh variable delete AWS_ROLE_ARN
gh variable delete PUBLIC_URL
terraform -chdir=infra destroy
terraform -chdir=infra state list
docker compose down
```

## Файли

| Файл | Вміст |
|---|---|
| app.py, requirements.txt, test_api.py | API, залежності та тести |
| Dockerfile, compose.yaml | Контейнер і локальна БД |
| infra/network.tf | Бюджет, VPC, маршрути, групи безпеки, ALB |
| infra/service.tf | SSM, RDS, ECR, ECS, журнали |
| infra/github.tf, infra/monitoring.tf | Довіра OIDC, права, метрики та алерт |
| infra/versions.tf, infra/.terraform.lock.hcl | Провайдери та зафіксовані версії |
| configure.py, bootstrap.py, setup_repo.py, demo.py | Налаштування, перша збірка, публікація адреси й демонстрація |
| .github/workflows/deploy.yml | Перевірки та CD |

## Додаткова перевірка

У loadtest/bench.py використано 40-секундний режим для SMOKE=1, USERS=4. Результати run0.json та run1.json відповідають CACHE_ENABLED=0 та 1. Для кожного запуску використано окрему порожню тестову БД.
