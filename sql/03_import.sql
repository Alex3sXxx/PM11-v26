-- 03_import.sql
-- Проверка staging, журналирование отклонений, процедура import_checked()

USE pm11_v26;
SET NAMES utf8mb4;

DROP PROCEDURE IF EXISTS import_checked;

DELIMITER $$

CREATE PROCEDURE import_checked()
BEGIN
  DECLARE v_rejected INT DEFAULT 0;
  DECLARE done INT DEFAULT FALSE;
  DECLARE v_tbl VARCHAR(64);
  DECLARE v_col VARCHAR(64);
  DECLARE v_file VARCHAR(255);
  DECLARE v_reason VARCHAR(500);
  DECLARE cur_cols CURSOR FOR
    SELECT table_name, column_name
    FROM information_schema.columns
    WHERE table_schema = DATABASE()
      AND table_name IN ('stg_products','stg_sizes','stg_stock','stg_users','stg_orders')
      AND column_name NOT IN ('stg_id','source_file','source_row')
    ORDER BY FIELD(table_name,'stg_products','stg_sizes','stg_stock','stg_users','stg_orders'),
             ordinal_position;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = TRUE;

  -- 1. Очистка журнала предыдущего запуска
  DELETE FROM import_issue;

  -- 2. Присвоение source_file и source_row (нумерация с 2 с учётом заголовка)
  UPDATE stg_products t
  JOIN (SELECT stg_id, ROW_NUMBER() OVER (ORDER BY stg_id) + 1 AS rn FROM stg_products) x
    ON x.stg_id = t.stg_id
  SET t.source_file = 'products.csv', t.source_row = x.rn;

  UPDATE stg_sizes t
  JOIN (SELECT stg_id, ROW_NUMBER() OVER (ORDER BY stg_id) + 1 AS rn FROM stg_sizes) x
    ON x.stg_id = t.stg_id
  SET t.source_file = 'sizes.csv', t.source_row = x.rn;

  UPDATE stg_stock t
  JOIN (SELECT stg_id, ROW_NUMBER() OVER (ORDER BY stg_id) + 1 AS rn FROM stg_stock) x
    ON x.stg_id = t.stg_id
  SET t.source_file = 'stock.csv', t.source_row = x.rn;

  UPDATE stg_users t
  JOIN (SELECT stg_id, ROW_NUMBER() OVER (ORDER BY stg_id) + 1 AS rn FROM stg_users) x
    ON x.stg_id = t.stg_id
  SET t.source_file = 'users.csv', t.source_row = x.rn;

  UPDATE stg_orders t
  JOIN (SELECT stg_id, ROW_NUMBER() OVER (ORDER BY stg_id) + 1 AS rn FROM stg_orders) x
    ON x.stg_id = t.stg_id
  SET t.source_file = 'orders.csv', t.source_row = x.rn;

  -- 3. Нормализация пробелов/переносов/NBSP по всем текстовым полям staging
  --    Каждое изменение фиксируется в import_issue с disposition = 'NORMALIZED'
  OPEN cur_cols;
  read_loop: LOOP
    FETCH cur_cols INTO v_tbl, v_col;
    IF done THEN
      LEAVE read_loop;
    END IF;

    SET v_file = CASE v_tbl
      WHEN 'stg_products' THEN 'products.csv'
      WHEN 'stg_sizes'    THEN 'sizes.csv'
      WHEN 'stg_stock'    THEN 'stock.csv'
      WHEN 'stg_users'    THEN 'users.csv'
      WHEN 'stg_orders'   THEN 'orders.csv'
    END;

    SET v_reason = CONCAT('Нормализация пробелов/переносов/NBSP в ', v_tbl, '.', v_col);

    SET @norm_expr = CONCAT(
      'TRIM(REPLACE(REPLACE(REPLACE(REPLACE(`', v_col, '`, CHAR(13), ', QUOTE(''), '), CHAR(10), ', QUOTE(''), '), CHAR(160 USING utf8mb4), ', QUOTE(' '), '), CHAR(9), ', QUOTE(' '), '))'
    );

    SET @sql_ins = CONCAT(
      'INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value) ',
      'SELECT ', QUOTE(v_file), ', source_row, ''WHITESPACE_NORMALIZED'', ', QUOTE(v_reason), ', ''NORMALIZED'', ',
      '`', v_col, '`, ', @norm_expr,
      ' FROM `', v_tbl, '` WHERE `', v_col, '` IS NOT NULL AND `', v_col, '` <> ', @norm_expr, ';'
    );
    PREPARE s1 FROM @sql_ins;
    EXECUTE s1;
    DEALLOCATE PREPARE s1;

    SET @sql_upd = CONCAT(
      'UPDATE `', v_tbl, '` SET `', v_col, '` = ', @norm_expr,
      ' WHERE `', v_col, '` IS NOT NULL;'
    );
    PREPARE s2 FROM @sql_upd;
    EXECUTE s2;
    DEALLOCATE PREPARE s2;
  END LOOP;
  CLOSE cur_cols;

  -- 4. Блокирующие проверки (disposition = 'REJECTED')

  -- 4.1 stg_products: обязательные поля
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'EMPTY_REQUIRED_FIELD',
         'Пустое значение в обязательном поле (category/subcategory/name/manufacturer/description/composition)',
         'REJECTED',
         CONCAT_WS('|', category, subcategory, name, manufacturer, description, composition), NULL
  FROM stg_products
  WHERE category IS NULL OR TRIM(category) = ''
     OR subcategory IS NULL OR TRIM(subcategory) = ''
     OR name IS NULL OR TRIM(name) = ''
     OR manufacturer IS NULL OR TRIM(manufacturer) = ''
     OR description IS NULL OR TRIM(description) = ''
     OR composition IS NULL OR TRIM(composition) = '';

  -- 4.2 stg_products: цена
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'INVALID_PRICE',
         'Некорректная или неположительная цена товара',
         'REJECTED', price, NULL
  FROM stg_products
  WHERE price IS NULL OR price NOT REGEXP '^[0-9]+([.][0-9]{1,2})?$'
     OR CAST(price AS DECIMAL(12,2)) <= 0;

  -- 4.3 stg_products: дубликат (name, manufacturer)
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT p.source_file, p.source_row, 'DUPLICATE_PRODUCT',
         'Дубликат пары (наименование, производитель) в products.csv',
         'REJECTED', CONCAT(p.name, '|', p.manufacturer), NULL
  FROM stg_products p
  JOIN (
    SELECT name, manufacturer, MIN(source_row) AS min_row
    FROM stg_products
    GROUP BY name, manufacturer
    HAVING COUNT(*) > 1
  ) d ON d.name = p.name AND d.manufacturer = p.manufacturer
  WHERE p.source_row > d.min_row;

  -- 4.4 stg_sizes: пустая или дублирующаяся маркировка
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'EMPTY_SIZE',
         'Пустая маркировка размера', 'REJECTED', label, NULL
  FROM stg_sizes
  WHERE label IS NULL OR TRIM(label) = '';

  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT s.source_file, s.source_row, 'DUPLICATE_SIZE',
         'Дубликат маркировки размера', 'REJECTED', s.label, NULL
  FROM stg_sizes s
  JOIN (
    SELECT label, MIN(source_row) AS min_row
    FROM stg_sizes
    GROUP BY label
    HAVING COUNT(*) > 1
  ) d ON d.label = s.label
  WHERE s.source_row > d.min_row;

  -- 4.5 stg_stock: обязательные поля и неотрицательный остаток
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'EMPTY_STOCK_FIELD',
         'Пустое поле в stock.csv (name/manufacturer/size/available)',
         'REJECTED', CONCAT_WS('|', name, manufacturer, size, available), NULL
  FROM stg_stock
  WHERE name IS NULL OR TRIM(name) = ''
     OR manufacturer IS NULL OR TRIM(manufacturer) = ''
     OR size IS NULL OR TRIM(size) = ''
     OR available IS NULL OR TRIM(available) = '';

  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'INVALID_AVAILABLE',
         'Остаток должен быть целым неотрицательным числом',
         'REJECTED', available, NULL
  FROM stg_stock
  WHERE available IS NOT NULL
    AND (available NOT REGEXP '^[0-9]+$' OR CAST(available AS SIGNED) < 0);

  -- 4.6 stg_stock: неизвестная модель/производитель
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT st.source_file, st.source_row, 'UNKNOWN_PRODUCT_IN_STOCK',
         'Модель и производитель из stock.csv не найдены в products.csv',
         'REJECTED', CONCAT(st.name, '|', st.manufacturer), NULL
  FROM stg_stock st
  WHERE NOT EXISTS (
    SELECT 1 FROM stg_products p
    WHERE p.name = st.name AND p.manufacturer = st.manufacturer
  );

  -- 4.7 stg_stock: неизвестный размер
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT st.source_file, st.source_row, 'UNKNOWN_SIZE_IN_STOCK',
         'Размер из stock.csv не найден в sizes.csv',
         'REJECTED', st.size, NULL
  FROM stg_stock st
  WHERE NOT EXISTS (
    SELECT 1 FROM stg_sizes s WHERE s.label = st.size
  );

  -- 4.8 stg_stock: дубликат (name, manufacturer, size)
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT st.source_file, st.source_row, 'DUPLICATE_STOCK_ITEM',
         'Дубликат размерной позиции (name, manufacturer, size) в stock.csv',
         'REJECTED', CONCAT(st.name, '|', st.manufacturer, '|', st.size), NULL
  FROM stg_stock st
  JOIN (
    SELECT name, manufacturer, size, MIN(source_row) AS min_row
    FROM stg_stock
    GROUP BY name, manufacturer, size
    HAVING COUNT(*) > 1
  ) d ON d.name = st.name AND d.manufacturer = st.manufacturer AND d.size = st.size
  WHERE st.source_row > d.min_row;

  -- 4.9 stg_users: обязательные поля и уникальность логина
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'EMPTY_USER_FIELD',
         'Пустое поле в users.csv (last_name/first_name/login/role)',
         'REJECTED', CONCAT_WS('|', last_name, first_name, login, role), NULL
  FROM stg_users
  WHERE last_name IS NULL OR TRIM(last_name) = ''
     OR first_name IS NULL OR TRIM(first_name) = ''
     OR login IS NULL OR TRIM(login) = ''
     OR role IS NULL OR TRIM(role) = '';

  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT u.source_file, u.source_row, 'DUPLICATE_LOGIN',
         'Дубликат логина клиента', 'REJECTED', u.login, NULL
  FROM stg_users u
  JOIN (
    SELECT login, MIN(source_row) AS min_row
    FROM stg_users
    GROUP BY login
    HAVING COUNT(*) > 1
  ) d ON d.login = u.login
  WHERE u.source_row > d.min_row;

  -- 4.10 stg_orders: обязательные поля, форматы, ссылки
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'EMPTY_ORDER_FIELD',
         'Пустое обязательное поле в orders.csv',
         'REJECTED', CONCAT_WS('|', order_id, ordered_at, full_name, name, manufacturer, size, quantity, unit_price), NULL
  FROM stg_orders
  WHERE order_id IS NULL OR TRIM(order_id) = ''
     OR ordered_at IS NULL OR TRIM(ordered_at) = ''
     OR full_name IS NULL OR TRIM(full_name) = ''
     OR name IS NULL OR TRIM(name) = ''
     OR manufacturer IS NULL OR TRIM(manufacturer) = ''
     OR size IS NULL OR TRIM(size) = ''
     OR quantity IS NULL OR TRIM(quantity) = ''
     OR unit_price IS NULL OR TRIM(unit_price) = '';

  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'INVALID_ORDER_ID',
         'Номер заказа должен быть положительным целым', 'REJECTED', order_id, NULL
  FROM stg_orders
  WHERE order_id IS NOT NULL AND (order_id NOT REGEXP '^[0-9]+$' OR CAST(order_id AS UNSIGNED) = 0);

  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'INVALID_ORDER_DATE',
         'Некорректная дата/время заказа', 'REJECTED', ordered_at, NULL
  FROM stg_orders
  WHERE ordered_at IS NOT NULL AND STR_TO_DATE(ordered_at, '%Y-%m-%d %H:%i:%s') IS NULL;

  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'INVALID_QUANTITY',
         'Количество должно быть положительным целым числом', 'REJECTED', quantity, NULL
  FROM stg_orders
  WHERE quantity IS NOT NULL AND (quantity NOT REGEXP '^[0-9]+$' OR CAST(quantity AS SIGNED) <= 0);

  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT source_file, source_row, 'INVALID_UNIT_PRICE',
         'Цена за единицу должна быть положительным числом', 'REJECTED', unit_price, NULL
  FROM stg_orders
  WHERE unit_price IS NOT NULL
    AND (unit_price NOT REGEXP '^[0-9]+([.][0-9]{1,2})?$' OR CAST(unit_price AS DECIMAL(12,2)) <= 0);

  -- ФИО не определяет ровно одного клиента
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT o.source_file, o.source_row, 'UNKNOWN_CUSTOMER',
         'ФИО в orders.csv не соответствует ни одному клиенту из users.csv',
         'REJECTED', o.full_name, NULL
  FROM stg_orders o
  WHERE (
    SELECT COUNT(*) FROM stg_users u
    WHERE TRIM(CONCAT_WS(' ', u.last_name, u.first_name, u.patronymic)) = TRIM(o.full_name)
  ) = 0;

  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT o.source_file, o.source_row, 'AMBIGUOUS_CUSTOMER',
         'ФИО в orders.csv соответствует нескольким клиентам',
         'REJECTED', o.full_name, NULL
  FROM stg_orders o
  WHERE (
    SELECT COUNT(*) FROM stg_users u
    WHERE TRIM(CONCAT_WS(' ', u.last_name, u.first_name, u.patronymic)) = TRIM(o.full_name)
  ) > 1;

  -- Модель/производитель в заказе не найдены в products.csv
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT o.source_file, o.source_row, 'UNKNOWN_PRODUCT_IN_ORDER',
         'Модель и производитель из orders.csv не найдены в products.csv',
         'REJECTED', CONCAT(o.name, '|', o.manufacturer), NULL
  FROM stg_orders o
  WHERE NOT EXISTS (
    SELECT 1 FROM stg_products p
    WHERE p.name = o.name AND p.manufacturer = o.manufacturer
  );

  -- Размер в заказе не найден в sizes.csv
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT o.source_file, o.source_row, 'UNKNOWN_SIZE_IN_ORDER',
         'Размер из orders.csv не найден в sizes.csv',
         'REJECTED', o.size, NULL
  FROM stg_orders o
  WHERE NOT EXISTS (
    SELECT 1 FROM stg_sizes s WHERE s.label = o.size
  );

  -- Размерная позиция (name, manufacturer, size) отсутствует в stock.csv
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT o.source_file, o.source_row, 'UNKNOWN_STOCK_ITEM',
         'Размерная позиция (модель, производитель, размер) отсутствует в stock.csv',
         'REJECTED', CONCAT(o.name, '|', o.manufacturer, '|', o.size), NULL
  FROM stg_orders o
  WHERE NOT EXISTS (
    SELECT 1 FROM stg_stock st
    WHERE st.name = o.name AND st.manufacturer = o.manufacturer AND st.size = o.size
  );

  -- Дубликат строки заказа (order_id, name, manufacturer, size)
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT o.source_file, o.source_row, 'DUPLICATE_ORDER_LINE',
         'Дубликат размерной позиции в рамках одного заказа',
         'REJECTED', CONCAT(o.order_id, '|', o.name, '|', o.manufacturer, '|', o.size), NULL
  FROM stg_orders o
  JOIN (
    SELECT order_id, name, manufacturer, size, MIN(source_row) AS min_row
    FROM stg_orders
    GROUP BY order_id, name, manufacturer, size
    HAVING COUNT(*) > 1
  ) d ON d.order_id = o.order_id AND d.name = o.name
     AND d.manufacturer = o.manufacturer AND d.size = o.size
  WHERE o.source_row > d.min_row;

  -- Противоречивые даты в одном заказе
  INSERT INTO import_issue (source_file, source_row, issue_code, reason, disposition, old_value, new_value)
  SELECT o.source_file, o.source_row, 'INCONSISTENT_ORDER_DATE',
         'Для одного номера заказа указаны разные даты/время',
         'REJECTED', o.ordered_at, NULL
  FROM stg_orders o
  JOIN (
    SELECT order_id
    FROM stg_orders
    GROUP BY order_id
    HAVING COUNT(DISTINCT ordered_at) > 1
  ) d ON d.order_id = o.order_id;

  -- 5. Если есть блокирующие отклонения — отказ без переноса
  SELECT COUNT(*) INTO v_rejected
  FROM import_issue
  WHERE disposition = 'REJECTED';

  IF v_rejected > 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Import rejected: see table import_issue';
  END IF;

  -- 6. Перенос данных в предметные таблицы (одной транзакцией)
  START TRANSACTION;

  DELETE FROM order_line;
  DELETE FROM sales_order;
  DELETE FROM customer;
  DELETE FROM app_role;
  DELETE FROM stock_item;
  DELETE FROM product;
  DELETE FROM size;
  DELETE FROM manufacturer;
  DELETE FROM subcategory;
  DELETE FROM category;

  -- 6.1 category
  INSERT INTO category (name)
  SELECT name FROM (
    SELECT category AS name, MIN(stg_id) AS ord
    FROM stg_products
    GROUP BY category
  ) t
  ORDER BY ord;

  -- 6.2 subcategory
  INSERT INTO subcategory (category_id, name)
  SELECT c.category_id, t.sub_name
  FROM (
    SELECT category AS cat_name, subcategory AS sub_name, MIN(stg_id) AS ord
    FROM stg_products
    GROUP BY category, subcategory
  ) t
  JOIN category c ON c.name = t.cat_name
  ORDER BY t.ord;

  -- 6.3 manufacturer
  INSERT INTO manufacturer (name)
  SELECT name FROM (
    SELECT manufacturer AS name, MIN(stg_id) AS ord
    FROM stg_products
    GROUP BY manufacturer
  ) t
  ORDER BY ord;

  -- 6.4 size
  INSERT INTO size (label)
  SELECT label FROM (
    SELECT label, MIN(stg_id) AS ord
    FROM stg_sizes
    GROUP BY label
  ) t
  ORDER BY ord;

  -- 6.5 product
  INSERT INTO product (subcategory_id, manufacturer_id, name, image_path, description, composition, price)
  SELECT sc.subcategory_id, m.manufacturer_id,
         p.name, IFNULL(p.image_path, ''), p.description, p.composition,
         CAST(p.price AS DECIMAL(12,2))
  FROM stg_products p
  JOIN category c ON c.name = p.category
  JOIN subcategory sc ON sc.category_id = c.category_id AND sc.name = p.subcategory
  JOIN manufacturer m ON m.name = p.manufacturer
  ORDER BY p.stg_id;

  -- 6.6 stock_item
  INSERT INTO stock_item (product_id, size_id, available)
  SELECT pr.product_id, sz.size_id, CAST(st.available AS SIGNED)
  FROM stg_stock st
  JOIN manufacturer m ON m.name = st.manufacturer
  JOIN product pr ON pr.name = st.name AND pr.manufacturer_id = m.manufacturer_id
  JOIN size sz ON sz.label = st.size
  ORDER BY st.stg_id;

  -- 6.7 app_role
  INSERT INTO app_role (name)
  SELECT name FROM (
    SELECT role AS name, MIN(stg_id) AS ord
    FROM stg_users
    GROUP BY role
  ) t
  ORDER BY ord;

  -- 6.8 customer
  INSERT INTO customer (login, last_name, first_name, patronymic, role_id)
  SELECT u.login, u.last_name, u.first_name, IFNULL(u.patronymic, ''), r.role_id
  FROM stg_users u
  JOIN app_role r ON r.name = u.role
  ORDER BY u.stg_id;

  -- 6.9 sales_order (группировка строк по order_id)
  INSERT INTO sales_order (order_id, customer_id, ordered_at)
  SELECT CAST(o.order_id AS UNSIGNED), c.customer_id,
         STR_TO_DATE(MIN(o.ordered_at), '%Y-%m-%d %H:%i:%s')
  FROM stg_orders o
  JOIN customer c
    ON TRIM(CONCAT_WS(' ', c.last_name, c.first_name, c.patronymic)) = TRIM(o.full_name)
  GROUP BY CAST(o.order_id AS UNSIGNED), c.customer_id
  ORDER BY MIN(o.stg_id);

  -- 6.10 order_line
  INSERT INTO order_line (order_id, item_id, quantity, unit_price)
  SELECT CAST(o.order_id AS UNSIGNED), si.item_id,
         CAST(o.quantity AS SIGNED),
         CAST(o.unit_price AS DECIMAL(12,2))
  FROM stg_orders o
  JOIN manufacturer m ON m.name = o.manufacturer
  JOIN product p ON p.name = o.name AND p.manufacturer_id = m.manufacturer_id
  JOIN size sz ON sz.label = o.size
  JOIN stock_item si ON si.product_id = p.product_id AND si.size_id = sz.size_id
  ORDER BY o.stg_id;

  COMMIT;
END$$

DELIMITER ;

-- Запуск проверки и переноса
CALL import_checked();