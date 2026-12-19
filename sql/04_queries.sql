-- 04_queries.sql
-- Контрольные запросы и проверки

USE pm11_v26;
SET NAMES utf8mb4;

-- 1. Счётчики предметных таблиц (ожидается: 5, 2, 10, 2, 1, 1)
SELECT 'product'     AS object_name, COUNT(*) AS cnt FROM product
UNION ALL SELECT 'size',        COUNT(*) FROM size
UNION ALL SELECT 'stock_item',  COUNT(*) FROM stock_item
UNION ALL SELECT 'customer',    COUNT(*) FROM customer
UNION ALL SELECT 'sales_order', COUNT(*) FROM sales_order
UNION ALL SELECT 'order_line',  COUNT(*) FROM order_line;

-- 2. Сумма остатков (ожидается 19)
SELECT SUM(available) AS total_available FROM stock_item;

-- 3. Историческая сумма quantity * unit_price (ожидается 126.00)
SELECT SUM(quantity * unit_price) AS historical_total FROM order_line;

-- 4. Диагностика связей: строки заказа без остатка/без заказа (ожидается 0 строк)
SELECT ol.order_id, ol.item_id
FROM order_line ol
LEFT JOIN sales_order so ON so.order_id = ol.order_id
LEFT JOIN stock_item si ON si.item_id = ol.item_id
WHERE so.order_id IS NULL OR si.item_id IS NULL;

-- 5. Проверка независимости исторической цены от текущего прайса
--    (этап 2.6: показать до изменения, после UPDATE и после ROLLBACK)
START TRANSACTION;

SELECT p.name, p.price AS current_price,
       (SELECT SUM(ol.quantity * ol.unit_price) FROM order_line ol) AS history_total
FROM product p
WHERE p.name = 'Сумка дорожная';

UPDATE product
SET price = price + 50
WHERE name = 'Сумка дорожная';

SELECT p.name, p.price AS current_price_after_update,
       (SELECT SUM(ol.quantity * ol.unit_price) FROM order_line ol) AS history_total
FROM product p
WHERE p.name = 'Сумка дорожная';

ROLLBACK;

SELECT p.name, p.price AS current_price_after_rollback,
       (SELECT SUM(ol.quantity * ol.unit_price) FROM order_line ol) AS history_total
FROM product p
WHERE p.name = 'Сумка дорожная';

-- 6. Демонстрационные отказы ограничений (выполнять по одному запросу!)
-- 6.1 Отказ повторной пары (модель, маркировка) в stock_item
-- INSERT INTO stock_item (product_id, size_id, available)
-- SELECT product_id, size_id, 1 FROM stock_item LIMIT 1;

-- 6.2 Отказ отрицательного остатка
-- UPDATE stock_item SET available = -1 WHERE item_id = 1;

-- 6.3 Отказ несуществующего внешнего ключа
-- INSERT INTO stock_item (product_id, size_id, available) VALUES (999999, 1, 1);

-- 7. Проверка неизменности после отказов (ожидается 5, 2, 10, 2, 1, 1; 19; 126.00)
SELECT 'product' AS object_name, COUNT(*) AS cnt FROM product
UNION ALL SELECT 'size',        COUNT(*) FROM size
UNION ALL SELECT 'stock_item',  COUNT(*) FROM stock_item
UNION ALL SELECT 'customer',    COUNT(*) FROM customer
UNION ALL SELECT 'sales_order', COUNT(*) FROM sales_order
UNION ALL SELECT 'order_line',  COUNT(*) FROM order_line;

SELECT SUM(available) AS total_available FROM stock_item;
SELECT SUM(quantity * unit_price) AS historical_total FROM order_line;