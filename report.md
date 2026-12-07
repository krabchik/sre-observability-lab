# Архитектура

Добавлена метрика `backend_checkout_outcome_total` (CounterVec) с лейблом `outcome`

Значения лейбла:
- `paid` - оплата прошла, заказ успешен
- `card_declined` - бизнес отказ, банк отклонил карту
- `out_of_stock` - не хватило остатков, заказ не создан
- `technical` - технический сбой, агрегированы `issuer_timeout`, `issuer_unavailable`, `db_unavailable`, `payment_service_unavailable`
- `invalid_request` - клиентские ошибки (405, 401, 400)

Метрика объявлена в `backend/internal/obs/business_metrics.go`

Инкремент делается в хендлере `POST /api/orders` через `defer`. Так гарантируется ровно один инкремент на запрос и нельзя забыть ветку `return`

Технические причины агрегируются в `technical` в функции `toCheckoutOutcome`. Детали (какой именно таймаут) смотрим в трейсе и логе по `request_id`. Кардинальность не растет

Клиентские ошибки (`method_not_allowed`, `unauthenticated`, `empty_or_invalid_cart`) помечены как `invalid_request` и исключены из алертов. Иначе спам или сломанный фронт скрывает ошибки платежей

`out_of_stock` считается как исход checkout, потому что с точки зрения бизнеса покупка не состоялась. Попадает в общий знаменатель как реальная попытка оформления заказа. Старая метрика `orders_blocked_by_stock_total` оставлена как детальная

Гистограмма `backend_checkout_duration_seconds` с тем же лейблом `outcome`. Бакеты `[0.1, 0.25, 0.5, 1.0, 2.5, 5.0]` выбраны под профиль checkout: до 0.5с нормальный путь с БД и вызовом payment, больше 1с уже заметно, больше 2.5с риск брошенной корзины, 5с таймаут клиента. Гистограмма отделяет медленные но успешные заказы от медленно падающих

На бэкенде issuer_timeout от payment-сервиса после исчерпания ретраев и срабатывания circuit breaker возвращается как payment_service_unavailable. Поэтому в метрике обе причины агрегируются в technical. Исходная причина issuer_timeout видна только в трейсе на спане bank.authorize

# Команды

Поднять стенд

```
$ docker compose up --build -d
```

Проверить метрику в сыром виде

```
$ curl -s localhost:8081/metrics | grep checkout_outcome
# HELP backend_checkout_outcome_total Исходы оплаты по причинам
# TYPE backend_checkout_outcome_total counter
backend_checkout_outcome_total{outcome="card_declined"} 50276
backend_checkout_outcome_total{outcome="invalid_request"} 20654
backend_checkout_outcome_total{outcome="out_of_stock"} 11829
backend_checkout_outcome_total{outcome="paid"} 28015
backend_checkout_outcome_total{outcome="technical"} 53394

$ curl -s localhost:8081/metrics | grep checkout_duration
# HELP backend_checkout_duration_seconds Длительность оформления заказа в секундах
# TYPE backend_checkout_duration_seconds histogram
backend_checkout_duration_seconds_bucket{outcome="card_declined",le="0.1"} 41058
backend_checkout_duration_seconds_bucket{outcome="card_declined",le="0.25"} 41525
backend_checkout_duration_seconds_bucket{outcome="card_declined",le="0.5"} 41604
backend_checkout_duration_seconds_bucket{outcome="card_declined",le="1"} 46381
backend_checkout_duration_seconds_bucket{outcome="card_declined",le="2.5"} 49416
backend_checkout_duration_seconds_bucket{outcome="card_declined",le="5"} 49974
backend_checkout_duration_seconds_bucket{outcome="card_declined",le="+Inf"} 50276
backend_checkout_duration_seconds_sum{outcome="card_declined"} 11800.599730657943
backend_checkout_duration_seconds_count{outcome="card_declined"} 50276
backend_checkout_duration_seconds_bucket{outcome="invalid_request",le="0.1"} 20654
backend_checkout_duration_seconds_bucket{outcome="invalid_request",le="0.25"} 20654
backend_checkout_duration_seconds_bucket{outcome="invalid_request",le="0.5"} 20654
backend_checkout_duration_seconds_bucket{outcome="invalid_request",le="1"} 20654
backend_checkout_duration_seconds_bucket{outcome="invalid_request",le="2.5"} 20654
backend_checkout_duration_seconds_bucket{outcome="invalid_request",le="5"} 20654
backend_checkout_duration_seconds_bucket{outcome="invalid_request",le="+Inf"} 20654
backend_checkout_duration_seconds_sum{outcome="invalid_request"} 1.9505509250000002
backend_checkout_duration_seconds_count{outcome="invalid_request"} 20654
backend_checkout_duration_seconds_bucket{outcome="out_of_stock",le="0.1"} 11829
backend_checkout_duration_seconds_bucket{outcome="out_of_stock",le="0.25"} 11829
backend_checkout_duration_seconds_bucket{outcome="out_of_stock",le="0.5"} 11829
backend_checkout_duration_seconds_bucket{outcome="out_of_stock",le="1"} 11829
backend_checkout_duration_seconds_bucket{outcome="out_of_stock",le="2.5"} 11829
backend_checkout_duration_seconds_bucket{outcome="out_of_stock",le="5"} 11829
backend_checkout_duration_seconds_bucket{outcome="out_of_stock",le="+Inf"} 11829
backend_checkout_duration_seconds_sum{outcome="out_of_stock"} 8.6134143
backend_checkout_duration_seconds_count{outcome="out_of_stock"} 11829
backend_checkout_duration_seconds_bucket{outcome="paid",le="0.1"} 431
backend_checkout_duration_seconds_bucket{outcome="paid",le="0.25"} 3860
backend_checkout_duration_seconds_bucket{outcome="paid",le="0.5"} 4664
backend_checkout_duration_seconds_bucket{outcome="paid",le="1"} 13759
backend_checkout_duration_seconds_bucket{outcome="paid",le="2.5"} 27487
backend_checkout_duration_seconds_bucket{outcome="paid",le="5"} 28015
backend_checkout_duration_seconds_bucket{outcome="paid",le="+Inf"} 28016
backend_checkout_duration_seconds_sum{outcome="paid"} 23836.387319641035
backend_checkout_duration_seconds_count{outcome="paid"} 28016
backend_checkout_duration_seconds_bucket{outcome="technical",le="0.1"} 46365
backend_checkout_duration_seconds_bucket{outcome="technical",le="0.25"} 46564
backend_checkout_duration_seconds_bucket{outcome="technical",le="0.5"} 47071
backend_checkout_duration_seconds_bucket{outcome="technical",le="1"} 51762
backend_checkout_duration_seconds_bucket{outcome="technical",le="2.5"} 53035
backend_checkout_duration_seconds_bucket{outcome="technical",le="5"} 53388
backend_checkout_duration_seconds_bucket{outcome="technical",le="+Inf"} 53394
backend_checkout_duration_seconds_sum{outcome="technical"} 6122.160903563111
backend_checkout_duration_seconds_count{outcome="technical"} 53394
```

Проверить через VictoriaMetrics

```
$ curl -sG 'http://localhost:8428/api/v1/query' \
  --data-urlencode 'query=sum by (outcome) (increase(backend_checkout_outcome_total[5m]))'
```

Посмотреть p95 в vmui

```
histogram_quantile(0.95, sum by (le, outcome) (rate(backend_checkout_duration_seconds_bucket[5m])))
```

Получить токен сессии

```
$ TOKEN=$(curl -s -X POST http://localhost:8080/api/session \
  -H 'Content-Type: application/json' \
  -d '{"name":"admin"}' | jq -r '.token')
```

Сделать checkout с явным `request_id`

```
$ RID="manual-$(date +%s)"
$ curl -s -X POST http://localhost:8080/api/orders \
  -H "X-Session-Token: $TOKEN" \
  -H "X-Request-ID: $RID" \
  -H 'Content-Type: application/json' \
  -d '{"items":[{"product_id":1,"quantity":1}]}' | jq
```

Сломать payment

```
$ curl -X POST 'http://localhost:8083/admin/chaos?stage=bank&fail_rate=1.0&fail_kind=issuer_timeout'
```

Сбросить chaos

```
$ curl -X POST 'http://localhost:8083/admin/chaos?fail_rate=0'
```

Найти лог по `request_id`

```
$ curl -sG 'http://localhost:9428/select/logsql/query' \
  --data-urlencode "query=request_id=\"$RID\""
```

Трейс смотреть в Grafana Explore через датасорс Tempo по `request_id`. Лог в Grafana Explore через датасорс VictoriaLogs

# Сценарии

Получаем токен:

```
$ curl -s -X POST localhost:8081/api/session \
  -H 'Content-Type: application/json' \
  -d '{"name":"admin"}' | jq -r .token
cab6c624aaaa1b4ac8819d884ad1f161b84e61898436527a
```

## Сценарий 1

В админке все значения по умолчанию

Делаем заказ:

```
$ curl --location 'http://localhost:8081/api/orders' \
--header 'X-Session-Token: cab6c624aaaa1b4ac8819d884ad1f161b84e61898436527a' \
--header 'Content-Type: application/json' \
--data '{
    "items":
        [
            {
                "product_id":2,
                "quantity":1
            }
        ]
}' | jq
{
  "order": {
    "id": 141841,
    "user_id": 1,
    "status": "paid",
    "total_cents": 89900,
    "payment_id": "pay_82c8e304",
    "items": [
      {
        "product_id": 2,
        "name": "Toil Repellent Spray",
        "quantity": 1,
        "price_cents": 89900
      }
    ],
    "created_at": "2026-12-07T15:24:25.168176Z"
  }
}
```

![рост paid](screenshots/sc1.png)

![спан payment.request](screenshots/sc2.png)

![лог checkout succeeded](screenshots/sc3.png)

![алерты выключены](screenshots/sc4.png)

## Сценарий 2

Включаем технический сбой в payment:

```
$ curl -X POST 'http://localhost:8083/admin/chaos' \
  -H 'Content-Type: application/json' \
  -d '{"stage":"bank","fail_rate":1.0,"fail_kind":"issuer_timeout"}'
{"fail_rate":1,"latency_ms":0,"stage":"bank","fail_kind":"issuer_timeout"}
```

Делаем заказ:

```
$ curl --location 'http://localhost:8081/api/orders' \
--header 'X-Session-Token: cab6c624aaaa1b4ac8819d884ad1f161b84e61898436527a' \
--header 'Content-Type: application/json' \
--data '{
    "items":
        [
            {
                "product_id":2,
                "quantity":1
            }
        ]
}' | jq
{
  "order": {
    "id": 141842,
    "user_id": 1,
    "status": "failed",
    "total_cents": 89900,
    "failure_reason": "payment_service_unavailable",
    "items": [
      {
        "product_id": 2,
        "name": "Toil Repellent Spray",
        "quantity": 1,
        "price_cents": 89900
      }
    ],
    "created_at": "2026-12-07T15:31:58.247282Z"
  }
}
```

Ждем 1-2 минуты чтобы алерт перешел в firing

![рост technical](screenshots/sc5.png)

![спан payment.request с ошибкой](screenshots/sc6.png)

![лог payment service degraded](screenshots/sc7.png)

![алерт CheckoutTechnicalFailures](screenshots/sc8.png)

![письмо CheckoutTechnicalFailures](screenshots/sc9.png)

![алерт CheckoutTechnicalFailures зарезолвился](screenshots/sc9-2.png)

## Сценарий 3

Включаем бизнес отказ в payment:

```
$ curl -X POST 'http://localhost:8083/admin/chaos' \
  -H 'Content-Type: application/json' \
  -d '{"fail_kind":"card_declined"}'
{"fail_rate":1,"latency_ms":0,"stage":"bank","fail_kind":"card_declined"}
```

Делаем заказ:

```
$ curl --location 'http://localhost:8081/api/orders' \
--header 'X-Session-Token: cab6c624aaaa1b4ac8819d884ad1f161b84e61898436527a' \
--header 'Content-Type: application/json' \
--data '{
    "items":
        [
            {
                "product_id":2,
                "quantity":1
            }
        ]
}' | jq
{
  "order": {
    "id": 142586,
    "user_id": 1,
    "status": "failed",
    "total_cents": 89900,
    "failure_reason": "card_declined",
    "items": [
      {
        "product_id": 2,
        "name": "Toil Repellent Spray",
        "quantity": 1,
        "price_cents": 89900
      }
    ],
    "created_at": "2026-12-07T15:49:30.199998Z"
  }
}
```

Проверяем что breaker не открылся:

```
$ curl -s http://localhost:8081/healthz
ok, recommendations_cb=closed, payment_cb=closed
```

![рост card_declined](screenshots/sc10.png)

![спан payment.request с card_declined](screenshots/sc11.png)

![лог card_declined](screenshots/sc12.png)

![алерт CheckoutTechnicalFailures не firing](screenshots/sc13.png)

![письмо HighCardDeclineRate](screenshots/sc13-2.png)

## Сценарий 4

Выключаем chaos:

```
$ curl -X POST 'http://localhost:8083/admin/chaos' \
  -H 'Content-Type: application/json' \
  -d '{"fail_rate":0}'
{"fail_rate":0,"latency_ms":0,"stage":"bank","fail_kind":"card_declined"}
```

Делаем 2 заказа чтобы `paid` пошел вверх:

```
$ curl --location 'http://localhost:8081/api/orders' \
--header 'X-Session-Token: cab6c624aaaa1b4ac8819d884ad1f161b84e61898436527a' \
--header 'Content-Type: application/json' \
--data '{"items":[{"product_id":2,"quantity":1}]}' | jq
{
  "order": {
    "id": 184905,
    "user_id": 1,
    "status": "paid",
    "total_cents": 89900,
    "payment_id": "pay_5168620c",
    "items": [
      {
        "product_id": 2,
        "name": "Toil Repellent Spray",
        "quantity": 1,
        "price_cents": 89900
      }
    ],
    "created_at": "2026-12-07T16:08:05.114781Z"
  }
}

$ curl --location 'http://localhost:8081/api/orders' \
--header 'X-Session-Token: cab6c624aaaa1b4ac8819d884ad1f161b84e61898436527a' \
--header 'Content-Type: application/json' \
--data '{"items":[{"product_id":2,"quantity":1}]}' | jq
{
  "order": {
    "id": 184906,
    "user_id": 1,
    "status": "paid",
    "total_cents": 89900,
    "payment_id": "pay_e4945490",
    "items": [
      {
        "product_id": 2,
        "name": "Toil Repellent Spray",
        "quantity": 1,
        "price_cents": 89900
      }
    ],
    "created_at": "2026-12-07T16:08:33.152222Z"
  }
}
```

Оба заказа вернули `status: paid`

![алерты выключены](screenshots/sc14.png)

![письмо HighCardDeclineRate зарезолвился](screenshots/sc15.png)

# Алерты

| Правило | Симптом | Порог | for | Severity | Маршрут |
|---|---|---|---|---|---|
| CheckoutTechnicalFailures | Доля технических сбоев растет | больше 5% | 1m | critical | page |
| CheckoutZeroPurchases | Нет покупок при наличии трафика | - | 0m | critical | page |
| HighCardDeclineRate | Доля бизнес отказов растет | больше 30% | 10m | warning | ticket |

Обоснование

`CheckoutTechnicalFailures` - считает процентное соотношение. Знаменатель исключает `invalid_request`, чтобы спам не скрывал проблемы. `for: 1m` отсекает единичные ошибки, но не дает проблеме накопиться. `severity: critical` потому что это внутренняя проблема

`CheckoutZeroPurchases` - 2 минуты без `paid` при наличии реальных попыток. Условие проверяет, что есть именно валидные запроса, а не клиентские ошибки. `for: 0m` потому что симптом уже реализовался, ждать нечего

`HighCardDeclineRate` - `card_declined` отдельно от `technical`. Это бизнес отказ, банк отклонил карту. `BusinessDecline.IsSuccessful` возвращает true, breaker не открывается, HTTP 402. Дежурного будить не нужно, поэтому `severity: warning` и `for: 10m` (нужна продолжительность, т.к. это в целом отклонение карты это нормальная ситуация)

Ингибирование в `alertmanager/alertmanager.yml`: `CheckoutTechnicalFailures` подавляет `HighCardDeclineRate`, чтобы при техническом сбое не отвелкать на менее значимый симптом

Маршрутизация в `alertmanager/alertmanager.yml`: `severity=critical` идет в `oncall-webhook` с темой `[PAGE]`, `severity=warning` идет в `ticket-webhook` с темой `[TICKET]`. `group_by: [alertname, service, severity]`, чтобы group_wait и repeat_interval отличались по каналам

# Вывод

Технический сбой (`issuer_timeout`): клиент получает 402, заказ в БД со статусом failed, деньги не списаны, склад разрезервирован, breaker открывается, `technical` растет, `CheckoutTechnicalFailures` срабатывает как page

Бизнес отказ (`card_declined`): клиент получает 402, заказ в БД со статусом failed, деньги не списаны, склад разрезервирован, breaker не открывается (closed), `card_declined` растет, технический алерт не срабатывает, только `HighCardDeclineRate` как warning

SLI по оплате - доля успешных checkout от реальных попыток. Техсбои и `card_declined` одинаково уменьшают SLI, но причины разные

# Runbook

Что проверять при `CheckoutTechnicalFailures`:

- посмотреть в vmui какой `outcome` растет
- в Grafana Explore через Tempo найти ошибки `payment.request` за последние 5 минут
- в Grafana Explore через VictoriaLogs найти `checkout failed: payment service degraded`, посмотреть поле `error`
- проверить `curl localhost:8083/healthz`
- проверить логи `docker compose logs payment`
- проверить логи `docker compose logs postgres`

Что делать:

- если payment недоступен, перезапустить `docker compose restart payment`
- если БД недоступна, проверить `docker compose logs postgres`, свободное место на диске, сеть

Чего не делать:

- не перезапускать backend, это не поможет если проблема в payment или БД

Эскалация:

- если за 5 минут не восстановилось, писать в канал инцидентов и звать дежурных платежной команды

Что проверять при CheckoutZeroPurchases:

- посмотреть в vmui, какие исходы растут
- если растет technical, идти по инструкции выше
- если растет card_declined, идти по инструкции для HighCardDeclineRate
- проверить живость payment и БД

Что проверять при HighCardDeclineRate:

- cвязаться с платежным шлюзом
- проверить, не идет ли тестовый трафик
- если тренд длиться больше часа, писать тикет в платежную команду
