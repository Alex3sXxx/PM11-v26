# Карта источников данных варианта 26 — «Магазин дорожных сумок»

Исходные файлы находятся в `data/variant-26/` и не изменяются. Промежуточные таблицы — `stg_*`. Нумерация `source_row` начинается с 2 (первая запись после строки заголовка).

## products.csv
Строк данных: 5. Промежуточная таблица: `stg_products`. Назначение: category, subcategory, manufacturer, product.

| Заголовок CSV | Поле БД / stg |
|---|---|
| category | category |
| subcategory | subcategory |
| image_path | image_path |
| name | name |
| manufacturer | manufacturer |
| description | description |
| composition | composition |
| price | price |

## sizes.csv
Строк данных: 2. Промежуточная таблица: `stg_sizes`. Назначение: size.

| Заголовок CSV | Поле БД / stg |
|---|---|
| label | label |

Значения: L, S.

## stock.csv
Строк данных: 10. Промежуточная таблица: `stg_stock`. Назначение: stock_item.

| Заголовок CSV | Поле БД / stg |
|---|---|
| name | name |
| manufacturer | manufacturer |
| size | size |
| available | available |

## users.csv
Строк данных: 2. Промежуточная таблица: `stg_users`. Назначение: app_role, customer.

| Заголовок CSV | Поле БД / stg |
|---|---|
| last_name | last_name |
| first_name | first_name |
| patronymic | patronymic |
| login | login |
| role | role |

## orders.csv
Строк данных: 1. Промежуточная таблица: `stg_orders`. Назначение: sales_order, order_line.

| Заголовок CSV | Поле БД / stg |
|---|---|
| order_id | order_id |
| ordered_at | ordered_at |
| full_name | full_name |
| category | category |
| name | name |
| manufacturer | manufacturer |
| size | size |
| quantity | quantity |
| unit_price | unit_price |

## Контроль преобразований варианта 26
- Модели: 5
- Маркировки: 2 (L, S)
- Размерные позиции: 10
- Клиенты: 2
- Строки заказов: 1
- Заказы (sales_order): 1
- Сумма остатков available: 19
- Историческая сумма quantity * unit_price: 126.00

Справочники категорий, подкатегорий, производителей и ролей получаются из уникальных значений. Несколько строк orders.csv с одним номером дают один sales_order; каждая исходная строка сохраняется в order_line. Ключ размерной позиции сопоставляется по модели, производителю и маркировке. ФИО должно определять ровно одного клиента.

Контрольный файл: `data/variant-26/context.json`. Исходные CSV не перезаписываются.