/* SPRINT 4

NIVEL 1 - EJERCICIO 1
El Country Manager de Alemania necesita revisar urgentemente las transacciones del día 12 de marzo de 2022 .
🧩 Tarea:
» 1. Escribe la consulta que une ( JOIN) transacciones y compañías.
» 2. Filtra los resultados por la fecha indicada y el país "Germany".
» 3. Sin ejecutar la consulta, realiza un "Dry Run" (auditoría de costes).
👀 Observación: Fíjate en que BigQuery lee casi toda la mesa a pesar de pedir sólo un día (Full Table Scan).
*/

SELECT *
FROM `sprint3_silver.transactions_cleanque` AS TR
LEFT JOIN `sprint3_silver.companies_clean` AS COMPANY
  ON TR.business_id = COMPANY.company_id
WHERE DATE(TR.timestamp) = DATE('2022-03-12') AND COMPANY.country = 'Germany';

SELECT *
FROM `sprint3_silver.transactions_cleanque` AS TR
LEFT JOIN `sprint3_silver.companies_clean` AS COMPANY
  ON TR.business_id = COMPANY.company_id;

/* ejercicio 2
paso 1 Paso 1:  Generación  de  Datos Recientes (Mocking Data)

Crea una  tabla  intermedia llamada sprint3_ silver.transactions _recent a partir de la tabla  sprint3_ silver.transactions _clean .
Tu  objetivo es mantener  todas las  columnas,  pero sustituir el timestamp  original por uno nuevo,generado aleatoriamente para que
caiga dentro  de los  últimos  50 días . */
--
CREATE OR REPLACE TABLE `sprint3_silver.transactions_recent`
AS
SELECT
  * EXCEPT (timestamp),
  TIMESTAMP_SUB(
    CURRENT_TIMESTAMP(),
    INTERVAL CAST(RAND() * 50 AS INT64) DAY) AS timestamp
FROM `sprint3_silver.transactions_cleanque`;

--- paso 2

CREATE OR REPLACE TABLE `sprint3_gold.fact_transactions_optimized`
  PARTITION BY DATE(timestamp)
  CLUSTER BY business_id
AS
SELECT * FROM `sprint3_silver.transactions_recent`;

-- ejercicio 3
-- Construye una consulta SQL que seleccione todas las columnas ( SELECT *) y filtre los datos de los últimos 30 días.

SELECT *
FROM `sprint3_silver.transactions_recent`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 30 DAY);

SELECT *
FROM `sprint3_gold.fact_transactions_optimized`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 30 DAY);

-- EJERCICIO 4
-- Crea una Vista Materializada llamada sprint3_gold.mv_daily_sales que muestre las Ventas Totales por Día .
CREATE MATERIALIZED VIEW IF NOT EXISTS `sprint3_gold.mv_daily_sales`
AS
SELECT DATE(timestamp) AS fecha, sum(amount) AS ventas_totales
FROM `sprint3_gold.fact_transactions_optimized`
GROUP BY fecha;

-- OJO EN ESTAS VISTAS NO SE PUEDE USAR ROUND() - cuando usamos una agregación (SUM y GROUP BY),
-- el resultado de esa agregación debe mostrarse directamente, sin transformaciones adicionales.

SELECT FECHA, round(ventas_totales, 2) AS ventas_totales
FROM `sprint3_gold.mv_daily_sales`
ORDER BY fecha;

-- ////////////////////////
--       NIVEL 2
-- ////////////////////////

-- ejercicio 1
-- 1. Crea una CTE anomenada VIP_Stats que agrupi per usuari i calculi:
/*
El Gasto Total (SUM).
La Cantidad de Transacciones (COUNT).
El Ticket Medio (AVG), redondeado a 2 decimales.
La Compra Máxima (MAX).
Filtro: Mantiene sólo aquellos cuyo Gasto Total sea > 500.*/

/*» Crea la CTE con users_combined para obtener los datos personales.
Requisitos de Salida:
Columnas: user_id, nombre_completo, email, num_compras, ticket_medio, max_compra, total_gastat.
Ordenado por total_gastado descendente.*/

WITH
  VIP_Stats AS (
    SELECT
      user_id,
      round(SUM(amount), 2) AS gasto_total,
      COUNT(*) AS num_compras,
      ROUND(AVG(amount), 2) AS ticket_medio,
      MAX(amount) AS max_compra
    FROM `sprint3_gold.fact_transactions_optimized`
    WHERE declined = 0
    GROUP BY user_id
    HAVING gasto_total > 500
  )
SELECT
  users.user_id,
  CONCAT(users.name, ' ', users.surname) AS nombre_completo,
  users.email,
  num_compras,
  ticket_medio,
  max_compra,
  gasto_total AS total_gasto
FROM `sprint3_silver.users_combined` AS users
INNER JOIN VIP_Stats
  ON users.user_id = VIP_Stats.user_id
ORDER BY total_gasto DESC;

-- ejercicio 2
-- , debes utilizar la Vista Materializada sprint3_gold.mv_daily_sales
-- Crea una consulta sobre la vista materializada que genere un informe con las siguientes 4 columnas:
-- » 1. Fecha : La fecha de venta.
-- » 2. Ventas_Hoy : El total vendido aquel día.
-- » 3. Ventas_Ayer : El total vendido el día anterior (usando funciones de ventana).
-- » 4. Diff_Percentual : El porcentaje de crecimiento o decrecimiento respecto al día anterior, redondeado a 2 decimales.
-- LAG(camp) OVER (ORDER BY data)para leer el valor de la fila anterior sin necesidad de realizar JOINscomplejos.

SELECT
  fecha,
  round(ventas_totales, 2) AS ventas_hoy,
  round(LAG(ventas_totales) OVER (ORDER BY fecha), 2) AS ventas_ayer,
  round(
    (ventas_totales - LAG(ventas_totales) OVER (ORDER BY fecha))
      * 100
      / NULLIF(LAG(ventas_totales) OVER (ORDER BY fecha), 0),
    2) AS diff_percentual
FROM `sprint3_gold.mv_daily_sales`
ORDER BY fecha;

---OPCION 2 USANDO CTE
---
WITH
  ventas_hoy_ayer AS (
    SELECT
      fecha,
      ventas_totales AS ventas_hoy,
      LAG(ventas_totales) OVER (ORDER BY fecha) AS ventas_ayer
    FROM `sprint3_gold.mv_daily_sales`
  )
SELECT
  fecha,
  round(ventas_hoy, 2) AS ventas_hoy,
  round(ventas_ayer, 2) AS ventas_ayer,
  round((ventas_hoy - ventas_ayer) * 100 / NULLIF(ventas_ayer, 0), 2)
    AS diff_percentual
FROM ventas_hoy_ayer
ORDER BY fecha;

-- EJERCICIO 3
-- Utilizando la vista materializada mv_daily_sales(para no recalcular agregaciones base), genera un informe con tres columnas:
-- » 1. Fecha .» 2. Ventas del Día : Redondeado a 2 decimales. » 3. Ventas Acumuladas YTD : Una suma progresiva de las ventas que debe reiniciarse cada 1 de Enero .
-- El resultado final debe estar redondeado a 2 decimales.

-- Para conseguir el reinicio anual, necesitas dividir la ventana usando PARTITION BY EXTRACT(YEAR FROM data).
-- La estructura completa sería: SUM(...) OVER (PARTITION BY ... ORDER BY ... ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW).

SELECT
  fecha,
  ROUND(ventas_totales, 2) AS ventas_del_dia,
  round(
    SUM(ventas_totales)
      OVER (
        PARTITION BY
          EXTRACT(YEAR FROM fecha)
        ORDER BY fecha
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
      ),
    2) AS ventas_acumuladas_ytd
FROM `sprint3_gold.mv_daily_sales`
ORDER BY fecha;

-- EJERCICIO 4
--🧩 Tarea:
-- Genera un listado de los usuarios que han llegado (o superado) su tercera compra, mostrando:
-- » 1. Datos de usuario (user_id, nombre_completo, email) .
--  2. La fecha y el importe exacto de la 3ª compra .
--» 3. Media de las 3 primeras : La media de gasto de sus transacciones 1, 2 y 3.

-- primero me quedo con las tres primeras compras de cada usuario

WITH
  trescompras AS (
    SELECT
      user_id,
      amount AS compra,
      DATE(timestamp) AS fecha,
      ROW_NUMBER()
        OVER (
          PARTITION BY user_id
          ORDER BY timestamp ASC
        ) AS nro_compra
    FROM `sprint3_gold.fact_transactions_optimized`
    QUALIFY nro_compra <= 3
  )

SELECT trescompras.user_id,
    CONCAT(users.name, ' ', users.surname) AS nombre_completo,users.email,
    ROUND(AVG(compra),2) as media,
    SUM(if(nro_compra=3,compra,0)) AS tercera_compra,
    MAX(fecha) as fecha_3ra_compra
    FROM trescompras
    INNER JOIN `sprint3_silver.users_combined` as users
    ON trescompras.user_id = users.user_id
GROUP BY user_id,nombre_completo,email
HAVING tercera_compra > 0
ORDER BY user_id;

-------------------------------
--///////////////////////////
--          NIVEL 3
--//////////////////////////

--EJERCICIO 1
--Crea la mesa dim_transactions_flat desnormalizando la información.
--Tienes que "explotar" el array de productos y cruzarlo con el catálogo maestro para obtener los nombres y precios individuales.

/*
 1. Utiliza CROSS JOIN UNNEST(product_ids)para transformar el Array en filas individuales.
» 2. Realiza uno JOIN con la tabla products para obtener el nombre (name) y precio (price) de cada ítem.
📍 Nota: Ten cuidado con los tipos de datos al hacer el JOIN (Array de INT64 vs Product_ID STRING).
» 3. No agrupe el resultado. Queremos ver el desglose línea por línea.*/



CREATE OR REPLACE TABLE `sprint3_gold.dim_transactions_flat`
AS 
WITH transactions_flat AS
(SELECT TR.transaction_id,TR.timestamp,TR.amount AS total_ticket,
  product_id
FROM `sprint3_gold.fact_transactions_optimized` AS TR
CROSS JOIN UNNEST(TR.product_ids) AS product_id)

SELECT TR.transaction_id,TR.timestamp,TR.total_ticket,
    products.product_id as product_sku,products.name AS product_name,products.price AS product_price
FROM transactions_flat AS TR
LEFT JOIN `sprint3_silver.products_clean` AS products
ON TR.product_id = products.product_id
ORDER BY 1;


--EJERCICIO 2
--Genera el Top 5 de productos más vendidos en la historia de la compañía

SELECT product_sku,product_name, COUNT(*) AS num_ventas
FROM `sprint3_gold.dim_transactions_flat`
GROUP BY product_sku,product_name
ORDER BY num_ventas DESC
LIMIT 5;

--ejercicio 3 - nivel 3
-- User Defined Functions (UDF) : Crea una función SQL persistente llamada calculate_tax(amount) 
--que reciba un valor numérico y devuelva el resultado aplicando el 21% de impuesto.

CREATE OR REPLACE FUNCTION `sprint3-analytics-carina-pesce.sprint3_gold.calculate_tax`(amount FLOAT64)
RETURNS FLOAT64
AS (Round(amount * 1.21,2));


--- lo siguiente esra en UDF_y dim transaction
-- Modifica el código de creación de la tabla (del Ejercicio 1) para que utilice tu nueva función calculate_tax y genere una nueva columna: product_price_tax_inc.
-- Configura una Scheduled Query en BigQuery para que esta sentencia (CTAS) se ejecute automáticamente todos los días a las 07:00 AM.

CREATE OR REPLACE TABLE `sprint3_gold.dim_transactions_flat`
AS 
WITH transactions_flat AS
(SELECT TR.transaction_id,TR.timestamp,TR.amount AS total_ticket,
  product_id
FROM `sprint3_gold.fact_transactions_optimized` AS TR
CROSS JOIN UNNEST(TR.product_ids) AS product_id)

SELECT TR.transaction_id,TR.timestamp,TR.total_ticket,
    products.product_id as product_sku,products.name AS product_name,products.price AS product_price,
    `sprint3-analytics-carina-pesce.sprint3_gold.calculate_tax`(products.price) as product_price_tax_inc
FROM transactions_flat AS TR
LEFT JOIN `sprint3_silver.products_clean` AS products
ON TR.product_id = products.product_id
ORDER BY 1;

