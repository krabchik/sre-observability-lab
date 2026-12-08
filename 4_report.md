# Сценарий

Отказ базы данных. Вручную останавливаем контейнер `postgres`

Радиус воздействия: блокирует все запросы, требующие доступа к БД (авторизация, витрина, оформление заказов)

Стоп критерий: полная недоступность функионала сервиса для пользователей

Безопасный возврат: запуск контейнера БД возвращает систему в исходное состояние (данные не теряются, так как используется volume)

## Что проверяется

Проверяться будет только сценарий оплаты `POST /api/orders`. Он напрямую связан с деньгами и в нём есть что фиксить

Авторизация, получение списка товаров и публикация отзыва корректно возвращают 500 при недоступности БД

![трейс авторизации](screenshots/exp18.png)

![трейс товаров](screenshots/exp21.png)

![трейс отзыва](screenshots/exp20.png)

# Эксперимент

Далее будут приведены скриншоты и логи. В контейнерах не настроена timezone, поэтому время может отличаться на 3 часа

График будет смотреться по метрике, добавленной в 3 задании

```
sum by (outcome) (increase(backend_checkout_outcome_total[5m]))
```

## Исходное состояние

Поднимаем сервисы

```
$ docker compose up -d --build
```

Запускаем нагрузку в отдельном терминале. Для проверки сценария оплаты, пользователь должен быть авторизован. Для этого нужна БД для upsert пользователя. Поэтому нагрузка запускается до начала эксперимента, чтобы скрипт смог получить токен

```
$ bash order-spray.bash
```

Видим успешные платежи

![график paid](screenshots/exp1.png)

## Остановка БД

```
$ date && docker compose stop postgres
Tue Dec  8 12:55:32 MSK 2026
[+] stop 1/1
 ✔ Container sre-postgres Stopped
```

## Наблюдение

Увидел письмо с firing: 12:57:25

![письмо алерт firing](screenshots/exp2.png)

Видим рост ошибок `invalid_request`

![график invalid_request](screenshots/exp3.png)

Проверяем остальные алерты

![алерты с firing](screenshots/exp4.png)

## Митигация

Проверяем логи `backend`. Видим ошибку `hostname resolving error: lookup postgres on 127.0.0.11:53: no such host`

```
$ date && docker compose logs backend --tail=10
Tue Dec  8 12:58:53 MSK 2026
sre-backend  | {"time":"2026-12-08T09:58:37.575782351Z","level":"WARN","msg":"checkout failed: unknown product in cart","service":"backend","trace_id":"174ec94abcc3549b4290f91b539c9e09","span_id":"be439f258fc9ac09","request_id":"unknown","error":"failed to connect to `user=sre database=store`: hostname resolving error: lookup postgres on 127.0.0.11:53: no such host"}
sre-backend  | {"time":"2026-12-08T09:58:37.575906357Z","level":"ERROR","msg":"POST /api/orders -> 400 Bad Request","service":"backend","trace_id":"174ec94abcc3549b4290f91b539c9e09","span_id":"f1d742a743d402f7","request_id":"unknown","method":"POST","route":"/api/orders","path":"/api/orders","status":400,"duration_ms":3291.263043,"remote_addr":"172.19.0.1:41980"}
sre-backend  | {"time":"2026-12-08T09:58:37.59114225Z","level":"INFO","msg":"GET /metrics -> 200 OK","service":"backend","request_id":"unknown","method":"GET","route":"/metrics","path":"/metrics","status":200,"duration_ms":0.813137,"remote_addr":"172.19.0.5:50138"}
sre-backend  | {"time":"2026-12-08T09:58:42.591764787Z","level":"INFO","msg":"GET /metrics -> 200 OK","service":"backend","request_id":"unknown","method":"GET","route":"/metrics","path":"/metrics","status":200,"duration_ms":1.457467,"remote_addr":"172.19.0.5:50138"}
sre-backend  | {"time":"2026-12-08T09:58:42.884480409Z","level":"WARN","msg":"checkout failed: unknown product in cart","service":"backend","trace_id":"9df3595882c281253cb51d00ebf9bf94","span_id":"413d2890070b3d59","request_id":"unknown","error":"failed to connect to `user=sre database=store`: hostname resolving error: lookup postgres on 127.0.0.11:53: no such host"}
sre-backend  | {"time":"2026-12-08T09:58:42.884556713Z","level":"ERROR","msg":"POST /api/orders -> 400 Bad Request","service":"backend","trace_id":"9df3595882c281253cb51d00ebf9bf94","span_id":"2a621cc89f9b9d27","request_id":"unknown","method":"POST","route":"/api/orders","path":"/api/orders","status":400,"duration_ms":3299.787398,"remote_addr":"172.19.0.1:41992"}
sre-backend  | {"time":"2026-12-08T09:58:47.591110524Z","level":"INFO","msg":"GET /metrics -> 200 OK","service":"backend","request_id":"unknown","method":"GET","route":"/metrics","path":"/metrics","status":200,"duration_ms":0.779036,"remote_addr":"172.19.0.5:50138"}
sre-backend  | {"time":"2026-12-08T09:58:48.201642812Z","level":"WARN","msg":"checkout failed: unknown product in cart","service":"backend","trace_id":"7710a4378191bc52a7fca3ff04ecb66a","span_id":"8b197f9806df070c","request_id":"unknown","error":"failed to connect to `user=sre database=store`: hostname resolving error: lookup postgres on 127.0.0.11:53: no such host"}
sre-backend  | {"time":"2026-12-08T09:58:48.201697214Z","level":"ERROR","msg":"POST /api/orders -> 400 Bad Request","service":"backend","trace_id":"7710a4378191bc52a7fca3ff04ecb66a","span_id":"d318c72c265c1001","request_id":"unknown","method":"POST","route":"/api/orders","path":"/api/orders","status":400,"duration_ms":3309.4802259999997,"remote_addr":"172.19.0.1:43760"}
sre-backend  | {"time":"2026-12-08T09:58:52.589567613Z","level":"INFO","msg":"GET /metrics -> 200 OK","service":"backend","request_id":"unknown","method":"GET","route":"/metrics","path":"/metrics","status":200,"duration_ms":0.862239,"remote_addr":"172.19.0.5:50138"}
```

Смотрим трейс. Видно, что всего 3 спана, последний - `orders.price_items`, который оборачивает запрос к БД, хотя он и не красный

![трейс ошибки](screenshots/exp11.png)

Смотрим состояние сервисов. Видим, что postgres отсутствует

```
$ date && docker compose ps
Tue Dec  8 12:59:10 MSK 2026
NAME                  IMAGE                                         COMMAND                  SERVICE           CREATED        STATUS                  PORTS
sre-alertmanager      prom/alertmanager:latest                      "/bin/alertmanager -…"   alertmanager      11 hours ago   Up 11 hours             0.0.0.0:9093->9093/tcp, [::]:9093->9093/tcp
sre-alertreceiver     sre-observability-lab-alertreceiver           "/usr/local/bin/app"     alertreceiver     11 hours ago   Up 11 hours             9119/tcp
sre-backend           sre-observability-lab-backend                 "/usr/local/bin/app"     backend           11 hours ago   Up 13 minutes           0.0.0.0:8081->8081/tcp, [::]:8081->8081/tcp
sre-frontend          sre-observability-lab-frontend                "/docker-entrypoint.…"   frontend          11 hours ago   Up 11 hours             80/tcp
sre-gateway           nginx:1.27-alpine                             "/docker-entrypoint.…"   gateway           11 hours ago   Up 11 hours             0.0.0.0:8080->80/tcp, [::]:8080->80/tcp
sre-grafana           grafana/grafana:latest                        "/run.sh"                grafana           11 hours ago   Up 11 hours             0.0.0.0:3000->3000/tcp, [::]:3000->3000/tcp
sre-mailpit           axllent/mailpit:latest                        "/mailpit"               mailpit           11 hours ago   Up 11 hours (healthy)   0.0.0.0:8025->8025/tcp, [::]:8025->8025/tcp
sre-otel-collector    otel/opentelemetry-collector-contrib:latest   "/otelcol-contrib --…"   otel-collector    11 hours ago   Up 11 hours             0.0.0.0:4317-4318->4317-4318/tcp, [::]:4317-4318->4317-4318/tcp
sre-payment           sre-observability-lab-payment                 "/usr/local/bin/app"     payment           11 hours ago   Up 11 hours             0.0.0.0:8083->8083/tcp, [::]:8083->8083/tcp
sre-recommendations   sre-observability-lab-recommendations         "/usr/local/bin/app"     recommendations   11 hours ago   Up 11 hours             0.0.0.0:8082->8082/tcp, [::]:8082->8082/tcp
sre-tempo             grafana/tempo:latest                          "/tempo -config.file…"   tempo             11 hours ago   Up 11 hours             0.0.0.0:3200->3200/tcp, [::]:3200->3200/tcp, 0.0.0.0:3117->4317/tcp, [::]:3117->4317/tcp, 0.0.0.0:3118->4318/tcp, [::]:3118->4318/tcp
sre-vector            timberio/vector:latest-alpine                 "/usr/local/bin/vect…"   vector            11 hours ago   Up 11 hours             
sre-victorialogs      victoriametrics/victoria-logs:latest          "/victoria-logs-prod…"   victorialogs      11 hours ago   Up 11 hours             0.0.0.0:9428->9428/tcp, [::]:9428->9428/tcp
sre-victoriametrics   victoriametrics/victoria-metrics:latest       "/victoria-metrics-p…"   victoriametrics   11 hours ago   Up 11 hours             0.0.0.0:8428->8428/tcp, [::]:8428->8428/tcp
sre-vmalert           victoriametrics/vmalert:latest                "/vmalert-prod -rule…"   vmalert           11 hours ago   Up 11 hours             0.0.0.0:8880->8880/tcp, [::]:8880->8880/tcp
```

Перезапускаем postgres

```
$ date && docker compose start postgres
Tue Dec  8 12:59:32 MSK 2026
[+] start 1/1
 ✔ Container sre-postgres Started
```

## Проверка успеха

Проверяем состояние контейнера

```
$ date && docker compose ps | grep "postgres"
Tue Dec  8 12:59:48 MSK 2026
sre-postgres          postgres:16-alpine                            "docker-entrypoint.s…"   postgres          11 hours ago   Up 15 seconds (healthy)   0.0.0.0:5432->5432/tcp, [::]:5432->5432/tcp
```

Проверяем логи backend. Ошибок подключения к БД больше нет

```
$ date && docker compose logs backend --tail=10 | grep "postgres"
Tue Dec  8 12:59:55 MSK 2026
```

Увидел письмо с resolved: 13:00:54

![письмо алерт resolved](screenshots/exp5.png)

На графике видно, что рост ошибок сменился ростом успешных оплат

![график paid](screenshots/exp6.png)

Все алерты вернулись в нормальное значение

![алерты](screenshots/exp7.png)

## Ограничения измерений

Времена обнаружения T1 и восстановления T3 зафиксированы вручную по часам, когда увидел письма. Поэтому могут иметь погрешность в несколько секунд по сравнению с временем доставки писем

Также, T1 зависит от параметра `for: 1m` в алерте `HighLatencyBackend` и частоты сбора метрик, поэтому реальный отказ сервиса начался чуть раньше, чем пришло письмо

## Расчет метрик

|Обозначение|Время|Этап|Действие|
|---|---|---|---|
|T0|12:55:32|Инъекция|Остановка БД|
|T1|12:57:25|Обнаружение|Увидел алерт `[TICKET] [FIRING] HighLatencyBackend`|
|T2|12:59:32|Митигация|Запуск БД|
|T3|13:00:54|Восстановление|Увидел алерт `[TICKET] [RESOLVED] HighLatencyBackend`|

MTTD: `T1 - T0 = 1 минута 53 секунды`

Время реакции: `T2 - T1 = 2 минуты 7 секунд`

Время восстановления: `T3 - T1 = 3 минуты 29 секунд`

# Улучшения

В рамках инцидента были выявлены две уязвимости. Обе исправлены в текущем PR

1. Разделение ошибок БД. В `backend/main.go` в хендлере `POST /api/orders` добавлено разделение ошибок. Если `PriceCartItems` возвращает `pgx.ErrNoRows` (товар не найден), отдается HTTP 400 и увеличивается метрика `invalid_request`. При любых других ошибках (сбой БД, DNS) отдается HTTP 500 и метрика `technical`. Теперь технические сбои видны на графиках и поднимают алерт `CheckoutTechnicalFailures`

2. Добавление автоматического перезапуска БД. В `docker-compose.yml` для `postgres` добавлено `restart: unless-stopped` для автоматического перезапуска БД при сбое, что может автоматически устранить сбой в некоторых ситуациях

## Проверка улучшений

В результате улучшений были исправлены метрики (влияет на метрики и алерты). Добавление автоматического перезапуска контейнера в данном случае не влияет на эксперимент, т.к. остановка происходит вручную

Перезапускаем бекенд c фиксом

```
$ docker compose up -d --build backend
```

Запускаем нагрузку в отдельном терминале
```
$ bash order-spray.bash
```

Видим успешные платежи

![график paid](screenshots/exp12.png)

### Остановка БД

```
$ date && docker compose stop postgres
Tue Dec  8 15:14:26 MSK 2026
[+] stop 1/1
 ✔ Container sre-postgres Stopped
```

### Наблюдение

Увидел письмо с firing: 15:16:12 (теперь по нужному алерту)

![письмо алерт firing](screenshots/exp13.png)

Видим рост ошибок `technical` вместо `invalid_request` (красным цветом здесь отображается `paid`)

![график technical](screenshots/exp16.png)

Проверяем алерты. Корректно запустился алерт `CheckoutTechnicalFailures`. Также, запустился `CheckoutZeroPurchases` (его не было в исходном эксперименте, т.к. он игнорирует `invalid_request`) и `HighLatencyBackend` (как и раньше, у бекенда выходят таймауты запросов к БД)

![алерты с firing](screenshots/exp14.png)

Смотрим логи бекенда

```
$ date && docker compose logs backend --tail=10
Tue Dec  8 15:18:01 MSK 2026
sre-backend  | {"time":"2026-12-08T12:17:42.155006909Z","level":"INFO","msg":"GET /metrics -> 200 OK","service":"backend","request_id":"unknown","method":"GET","route":"/metrics","path":"/metrics","status":200,"duration_ms":1.649288,"remote_addr":"172.19.0.5:55714"}
sre-backend  | {"time":"2026-12-08T12:17:46.749446464Z","level":"ERROR","msg":"checkout failed: db error while pricing items","service":"backend","trace_id":"5d14f49f1615497d0d3ecc4cb82c4a1b","span_id":"4f79f6e4225c0849","request_id":"9cb9de6b41f65ddfbe8e93c5448ae054","error":"failed to connect to `user=sre database=store`: hostname resolving error: lookup postgres on 127.0.0.11:53: no such host"}
sre-backend  | {"time":"2026-12-08T12:17:46.749535668Z","level":"ERROR","msg":"POST /api/orders -> 500 Internal Server Error","service":"backend","trace_id":"5d14f49f1615497d0d3ecc4cb82c4a1b","span_id":"9906a13841a9cbfd","request_id":"9cb9de6b41f65ddfbe8e93c5448ae054","method":"POST","route":"/api/orders","path":"/api/orders","status":500,"duration_ms":3307.670424,"remote_addr":"172.19.0.17:54046"}
sre-backend  | {"time":"2026-12-08T12:17:47.154679917Z","level":"INFO","msg":"GET /metrics -> 200 OK","service":"backend","request_id":"unknown","method":"GET","route":"/metrics","path":"/metrics","status":200,"duration_ms":0.896647,"remote_addr":"172.19.0.5:55714"}
sre-backend  | {"time":"2026-12-08T12:17:52.059957347Z","level":"ERROR","msg":"checkout failed: db error while pricing items","service":"backend","trace_id":"476385e84e9e51a1d8ee4e2106b02eb8","span_id":"3e6fdabd110f2ea4","request_id":"2df8753e66b945836ccfe4b4bff3a46f","error":"failed to connect to `user=sre database=store`: hostname resolving error: lookup postgres on 127.0.0.11:53: no such host"}
sre-backend  | {"time":"2026-12-08T12:17:52.060031551Z","level":"ERROR","msg":"POST /api/orders -> 500 Internal Server Error","service":"backend","trace_id":"476385e84e9e51a1d8ee4e2106b02eb8","span_id":"39bd889bdd1a5296","request_id":"2df8753e66b945836ccfe4b4bff3a46f","method":"POST","route":"/api/orders","path":"/api/orders","status":500,"duration_ms":3296.8879150000002,"remote_addr":"172.19.0.17:54052"}
sre-backend  | {"time":"2026-12-08T12:17:52.152747513Z","level":"INFO","msg":"GET /metrics -> 200 OK","service":"backend","request_id":"unknown","method":"GET","route":"/metrics","path":"/metrics","status":200,"duration_ms":1.308968,"remote_addr":"172.19.0.5:55714"}
sre-backend  | {"time":"2026-12-08T12:17:57.152943503Z","level":"INFO","msg":"GET /metrics -> 200 OK","service":"backend","request_id":"unknown","method":"GET","route":"/metrics","path":"/metrics","status":200,"duration_ms":1.242966,"remote_addr":"172.19.0.5:55714"}
sre-backend  | {"time":"2026-12-08T12:17:57.37220569Z","level":"ERROR","msg":"checkout failed: db error while pricing items","service":"backend","trace_id":"e60c3a0bd16bf484681e18af82dca511","span_id":"8b0c15748db57a4a","request_id":"3d3cc3f8086f339a9db5d674bf2b0a05","error":"failed to connect to `user=sre database=store`: hostname resolving error: lookup postgres on 127.0.0.11:53: no such host"}
sre-backend  | {"time":"2026-12-08T12:17:57.372297694Z","level":"ERROR","msg":"POST /api/orders -> 500 Internal Server Error","service":"backend","trace_id":"e60c3a0bd16bf484681e18af82dca511","span_id":"1e85444e0696e0f1","request_id":"3d3cc3f8086f339a9db5d674bf2b0a05","method":"POST","route":"/api/orders","path":"/api/orders","status":500,"duration_ms":3297.552876,"remote_addr":"172.19.0.17:52488"}
```

Теперь в логах видим корректное сообщение и уровень

```
"level":"ERROR","msg":"checkout failed: db error while pricing items"
```

вместо

```
"level":"WARN","msg":"checkout failed: unknown product in cart"
```

Также, `request_id` у запросов `/api/orders` теперь не `unknown`, т.к. я поменял в скрипте нагрузки порт `8081` на `8080`, запросы стали идти через `nginx`, который генерирует `request_id` (поздновато, но лучше чем ничего). У `/metrics` остался `unknown`, т.к. они ходят напрямую в бекенд

Смотрим трейс. Теперь трейс явно почемен как ошибка, статус ответа сменился с 400 на 500

![трейс ошибки](screenshots/exp17.png)

### Митигация

Митигация аналогичная

```
$ date && docker compose start postgres
Tue Dec  8 15:19:15 MSK 2026
[+] start 1/1
 ✔ Container sre-postgres Started
```

Увидел письмо с resolved 15:21:23. Также пришли resolved по остальным алертам

![письмо алерт resolved](screenshots/exp15.png)

# Со стороны пользователя

Для пользователя сбой БД означает ошибки на фронте:

- Что видит новый пользователь при попытке входа (ошибка вверху) и любой пользователь при просмотре каталога (ошибка внизу)

![главная страница](screenshots/exp8.png)

- Что видит любой пользователь при нажатии на карточку

![карточка](screenshots/exp9.png)

- Что видит залогиненный пользователь при оформлении заказа

![оформление](screenshots/exp10.png)

- Что видит залогиненный пользователь при публикации отзыва

![отзыв](screenshots/exp19.png)
