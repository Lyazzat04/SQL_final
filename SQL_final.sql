#1.Клиенты с непрерывной историей за год + метрики по клиенту

WITH RECURSIVE months AS (
  SELECT DATE('2015-06-01') AS month_start
  UNION ALL
  SELECT DATE_ADD(month_start, INTERVAL 1 MONTH)
  FROM months
  WHERE month_start < DATE('2016-05-01')
),
cust_months AS (
  SELECT
    ID_client,
    DATE_FORMAT(date_new, '%Y-%m-01') AS month_start
  FROM transactions
  WHERE date_new >= '2015-06-01'
    AND date_new <  '2016-06-01'
  GROUP BY ID_client, DATE_FORMAT(date_new, '%Y-%m-01')
),
clients_full_year AS (
  SELECT ID_client
  FROM cust_months
  GROUP BY ID_client
  HAVING COUNT(*) = (SELECT COUNT(*) FROM months)   -- 12 месяцев
)
SELECT
  c.Id_client,
  IFNULL(c.Gender,'NA') AS Gender,
  c.AGE,
  COUNT(t.Id_check)                      AS total_operations,
  SUM(t.Sum_payment)                     AS total_amount,
  ROUND(AVG(t.Sum_payment), 2)           AS avg_check,
  ROUND(SUM(t.Sum_payment) / 12, 2)      AS avg_monthly_amount
FROM clients_full_year fy
JOIN Customers c ON c.Id_client = fy.ID_client
JOIN transactions t ON t.ID_client = fy.ID_client
  AND t.date_new >= '2015-06-01' AND t.date_new < '2016-06-01'
GROUP BY c.Id_client, c.Gender, c.AGE
ORDER BY c.Id_client;

#2.a–d: месячные агрегаты (avg чек, среднее число операций на клиента, число клиентов, доли от года)

WITH tx AS (
  SELECT
    DATE_FORMAT(date_new, '%Y-%m-01') AS month_start,
    Id_check,
    ID_client,
    Sum_payment
  FROM transactions
  WHERE date_new >= '2015-06-01'
    AND date_new <  '2016-06-01'
),
year_totals AS (
  SELECT
    COUNT(*) AS total_ops_year,
    SUM(Sum_payment) AS total_amount_year
  FROM tx
),
monthly AS (
  SELECT
    month_start,
    COUNT(*) AS total_ops_month,
    SUM(Sum_payment) AS total_amount_month,
    ROUND(AVG(Sum_payment),2) AS avg_check_month,
    COUNT(DISTINCT ID_client) AS unique_clients_month,
    (COUNT(*) / COUNT(DISTINCT ID_client)) AS avg_ops_per_client
  FROM tx
  GROUP BY month_start
)
SELECT
  DATE_FORMAT(m.month_start, '%Y-%m') AS month,
  m.avg_check_month AS avg_check,
  ROUND(m.avg_ops_per_client,2) AS avg_ops_per_client,
  m.unique_clients_month AS unique_clients,
  ROUND((m.total_ops_month / y.total_ops_year) * 100, 2) AS pct_ops_of_year,
  ROUND((m.total_amount_month / y.total_amount_year) * 100, 2) AS pct_amount_of_year,
  m.total_ops_month,
  m.total_amount_month
FROM monthly m
CROSS JOIN year_totals y
ORDER BY m.month_start;

#2e: % соотношение M/F/NA и их доли трат в каждом месяце

WITH tx AS (
  SELECT
    DATE_FORMAT(t.date_new, '%Y-%m-01') AS month_start,
    t.Id_check,
    t.ID_client,
    t.Sum_payment,
    COALESCE(NULLIF(c.Gender,''), 'NA') AS gender
  FROM transactions t
  LEFT JOIN Customers c ON c.Id_client = t.ID_client
  WHERE t.date_new >= '2015-06-01'
    AND t.date_new <  '2016-06-01'
),
monthly_gender AS (
  SELECT
    month_start,
    gender,
    COUNT(DISTINCT ID_client) AS clients_gender,
    SUM(Sum_payment) AS sum_gender
  FROM tx
  GROUP BY month_start, gender
),
monthly_total AS (
  SELECT
    month_start,
    COUNT(DISTINCT ID_client) AS total_clients,
    SUM(Sum_payment) AS total_sum
  FROM tx
  GROUP BY month_start
)
SELECT
  DATE_FORMAT(mg.month_start, '%Y-%m') AS month,
  mg.gender,
  mg.clients_gender,
  ROUND(mg.clients_gender / mt.total_clients * 100, 2) AS pct_clients,
  mg.sum_gender,
  ROUND(mg.sum_gender / mt.total_sum * 100, 2) AS pct_amount
FROM monthly_gender mg
JOIN monthly_total mt USING (month_start)
ORDER BY mg.month_start, mg.gender;

#3.1 Сумма и количество операций за весь период по возрастным группам

WITH age_bins AS (
  SELECT
    Id_client,
    CASE
      WHEN AGE IS NULL THEN 'unknown'
      WHEN AGE >= 80 THEN '80+'
      ELSE CONCAT(FLOOR(AGE/10)*10, '-', FLOOR(AGE/10)*10 + 9)
    END AS age_bin
  FROM Customers
),
tx AS (
  SELECT *
  FROM transactions
  WHERE date_new >= '2015-06-01'
    AND date_new <  '2016-06-01'
)
SELECT
  COALESCE(ab.age_bin, 'unknown') AS age_bin,
  COUNT(t.Id_check) AS ops_count,
  SUM(t.Sum_payment) AS total_amount,
  COUNT(DISTINCT t.ID_client) AS clients_in_bin
FROM tx t
LEFT JOIN age_bins ab ON ab.Id_client = t.ID_client
GROUP BY ab.age_bin
ORDER BY
  CASE WHEN ab.age_bin = 'unknown' THEN 999 ELSE CAST(SUBSTRING_INDEX(ab.age_bin,'-',1) AS UNSIGNED) END;
  
  
  #3.2 Поквартально — суммы, количество операций и доля группы в квартале
  
  WITH age_bins AS (
  SELECT
    Id_client,
    CASE
      WHEN AGE IS NULL THEN 'unknown'
      WHEN AGE >= 80 THEN '80+'
      ELSE CONCAT(FLOOR(AGE/10)*10, '-', FLOOR(AGE/10)*10 + 9)
    END AS age_bin
  FROM Customers
),
tx AS (
  SELECT
    CONCAT(YEAR(date_new), '-Q', QUARTER(date_new)) AS quarter,
    Id_check,
    ID_client,
    Sum_payment
  FROM transactions
  WHERE date_new >= '2015-06-01'
    AND date_new <  '2016-06-01'
),
quarter_totals AS (
  SELECT quarter, SUM(Sum_payment) AS total_q_amount
  FROM tx
  GROUP BY quarter
),
quarter_by_age AS (
  SELECT
    t.quarter,
    ab.age_bin,
    COUNT(t.Id_check) AS ops_count,
    SUM(t.Sum_payment) AS amount_sum,
    COUNT(DISTINCT t.ID_client) AS clients_count
  FROM tx t
  LEFT JOIN age_bins ab ON ab.Id_client = t.ID_client
  GROUP BY t.quarter, ab.age_bin
)
SELECT
  qb.quarter,
  COALESCE(qb.age_bin,'unknown') AS age_bin,
  qb.ops_count,
  qb.amount_sum,
  qb.clients_count,
  ROUND(qb.amount_sum / qt.total_q_amount * 100, 2) AS pct_of_quarter
FROM quarter_by_age qb
JOIN quarter_totals qt ON qb.quarter = qt.quarter
ORDER BY qb.quarter, qb.age_bin;