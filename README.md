# Проект БД «Магазин дорожных сумок» — вариант 26 (pm11_v26)

## Состав
- sql/01_schema.sql — предметная схема (10 таблиц)
- sql/02_staging.sql — промежуточный слой (stg_*) и журнал import_issue
- sql/03_import.sql — процедура import_checked() и запуск импорта
- sql/04_queries.sql — контрольные запросы
- data/variant-26/ — products.csv, sizes.csv, stock.csv, users.csv, orders.csv, context.json
- er/ER.pdf — ER-диаграмма
- docs/DATA_DICTIONARY.md, docs/INPUT_MAPPING.md
- checks/control.json, checks/import-issues.csv, checks/rejections-before.csv
- Отчет о выполнении.docx

## Имя БД
`pm11_v26` (кодировка utf8mb4, collation utf8mb4_bin)

## Чистое развёртывание
1. Запустить XAMPP: Apache + MySQL/MariaDB.
2. Открыть phpMyAdmin (http://localhost/phpmyadmin).
3. Выполнить `sql/01_schema.sql` один раз (создаёт БД `pm11_v26` и 10 таблиц).
4. Выполнить `sql/02_staging.sql` один раз (создаёт 5 stg-таблиц и import_issue).
5. Очистить stg-таблицы перед загрузкой:
   TRUNCATE TABLE stg_products;
   TRUNCATE TABLE stg_sizes;
   TRUNCATE TABLE stg_stock;
   TRUNCATE TABLE stg_users;
   TRUNCATE TABLE stg_orders;
6. Импортировать CSV из `data/variant-26/` в соответствующие stg-таблицы с явным списком исходных полей (не загружать source_file и source_row):
   - products.csv → stg_products (category, subcategory, image_path, name, manufacturer, description, composition, price)
   - sizes.csv → stg_sizes (label)
   - stock.csv → stg_stock (name, manufacturer, size, available)
   - users.csv → stg_users (last_name, first_name, patronymic, login, role)
   - orders.csv → stg_orders (order_id, ordered_at, full_name, category, name, manufacturer, size, quantity, unit_price)
7. Выполнить `sql/03_import.sql` (вызывает CALL import_checked();).
8. Если есть отклонения: SELECT * FROM import_issue WHERE disposition = 'REJECTED'; исправить staging и повторить CALL import_checked();.
9. Выполнить `sql/04_queries.sql` и сверить с `checks/control.json`:
   product 5, size 2, stock_item 10, customer 2, sales_order 1, order_line 1; сумма available 19; историческая сумма 126.00.