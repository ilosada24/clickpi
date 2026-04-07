-- ============================================================
-- EXERCISE 3: ANALYZING DATA
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ Queries satisfying given criteria
--   ✓ Regular functions (string, date, type conversion)
--   ✓ Aggregate functions (max, min, sum, avg, uniq, quantile)
--   ✓ GROUP BY with time buckets and custom grouping
--   ✓ Window functions (ROW_NUMBER, RANK, LEAD, LAG, running totals)
--   ✓ Array functions (groupArray, arrayMap, arrayFilter, arrayDifference, Nested)
-- ============================================================

-- PREREQUISITE: Run exercises 01 and 02 first.

-- ─────────────────────────────────────────────
-- 3.1  Basic queries with criteria
-- ─────────────────────────────────────────────

-- Find all orders over $100
SELECT order_id, product_name, quantity, unit_price,
       toDecimal64(quantity * unit_price, 2) AS total
FROM exam_practice.sales_orders
WHERE quantity * unit_price > 100
ORDER BY total DESC;

-- Find returned orders
SELECT order_id, product_name, shipping_country
FROM exam_practice.sales_orders
WHERE is_returned = 1;

-- Find orders from January 2024 in the US
SELECT *
FROM exam_practice.sales_orders
WHERE order_date >= '2024-01-01'
  AND order_date < '2024-02-01'
  AND shipping_country = 'United States'
ORDER BY order_date;


-- ─────────────────────────────────────────────
-- 3.2  Regular (scalar) functions
-- ─────────────────────────────────────────────

-- STRING FUNCTIONS
-- Find products containing 'USB' (case-insensitive)
SELECT order_id, product_name
FROM exam_practice.sales_orders
WHERE positionCaseInsensitive(product_name, 'USB') > 0;

-- Alternative: using ilike
SELECT order_id, product_name
FROM exam_practice.sales_orders
WHERE product_name ILIKE '%usb%';

-- Extract substring – first word of product_name
SELECT product_name,
       substringUTF8(product_name, 1, positionUTF8(product_name, ' ') - 1) AS first_word
FROM exam_practice.sales_orders
WHERE positionUTF8(product_name, ' ') > 0
LIMIT 10;

-- Replace characters in strings
SELECT product_name,
       replaceAll(product_name, ' ', '-') AS slug
FROM exam_practice.sales_orders
LIMIT 5;

-- String length and trimming
SELECT product_name,
       length(product_name) AS name_len,
       lower(product_name) AS lowercase
FROM exam_practice.sales_orders
LIMIT 5;


-- DATE/TIME FUNCTIONS
-- Convert timestamp to beginning of various intervals
SELECT
    order_date,
    toStartOfDay(order_date)     AS day_start,
    toStartOfWeek(order_date)    AS week_start,
    toStartOfMonth(order_date)   AS month_start,
    toStartOfHour(order_date)    AS hour_start,
    toStartOfInterval(order_date, INTERVAL 15 MINUTE) AS quarter_hour,
    toDayOfWeek(order_date)      AS day_of_week,
    toHour(order_date)           AS hour,
    formatDateTime(order_date, '%Y-%m-%d %H:%M') AS formatted
FROM exam_practice.sales_orders
LIMIT 10;

-- Date arithmetic
SELECT
    order_date,
    order_date + INTERVAL 7 DAY AS plus_7_days,
    order_date - INTERVAL 1 MONTH AS minus_1_month,
    dateDiff('day', order_date, now()) AS days_since_order
FROM exam_practice.sales_orders
LIMIT 5;


-- TYPE CONVERSION
SELECT
    toString(order_id) AS id_str,
    toUInt32('12345') AS parsed_int,
    toFloat64('99.95') AS parsed_float,
    toDate('2024-03-15') AS parsed_date,
    toDateTime('2024-03-15 10:30:00') AS parsed_datetime;


-- CONDITIONAL FUNCTIONS
SELECT
    order_id,
    product_name,
    unit_price,
    if(unit_price > 100, 'expensive', 'affordable') AS price_tier,
    multiIf(
        unit_price < 20, 'budget',
        unit_price < 50, 'mid-range',
        unit_price < 100, 'premium',
        'luxury'
    ) AS price_category
FROM exam_practice.sales_orders
LIMIT 10;


-- ─────────────────────────────────────────────
-- 3.3  Aggregate functions
-- ─────────────────────────────────────────────

-- Basic aggregates on sales
SELECT
    count()                                          AS total_orders,
    sum(toDecimal64(quantity * unit_price, 2))        AS total_revenue,
    avg(unit_price)                                  AS avg_price,
    min(unit_price)                                  AS min_price,
    max(unit_price)                                  AS max_price,
    uniq(customer_id)                                AS unique_customers,
    uniq(shipping_country)                           AS unique_countries
FROM exam_practice.sales_orders;

-- Quantiles
SELECT
    quantile(0.5)(unit_price)                        AS median_price,
    quantile(0.9)(unit_price)                        AS p90_price,
    quantile(0.99)(unit_price)                       AS p99_price,
    quantiles(0.25, 0.5, 0.75)(unit_price)           AS quartiles
FROM exam_practice.sales_orders;

-- Count with conditions
SELECT
    countIf(is_returned = 1)                         AS returned_orders,
    countIf(payment_method = 'credit_card')          AS credit_card_orders,
    sumIf(toDecimal64(quantity * unit_price, 2),
          shipping_country = 'United States')         AS us_revenue
FROM exam_practice.sales_orders;

-- Top-K values
SELECT topK(5)(product_name) AS top_5_products
FROM exam_practice.sales_orders;


-- ─────────────────────────────────────────────
-- 3.4  GROUP BY – buckets and time intervals
-- ─────────────────────────────────────────────

-- Revenue by category
SELECT
    category,
    count() AS order_count,
    sum(toDecimal64(quantity * unit_price, 2)) AS revenue,
    avg(unit_price) AS avg_price
FROM exam_practice.sales_orders
GROUP BY category
ORDER BY revenue DESC;

-- Revenue by country
SELECT
    shipping_country,
    count() AS orders,
    uniq(customer_id) AS customers,
    sum(toDecimal64(quantity * unit_price, 2)) AS revenue
FROM exam_practice.sales_orders
GROUP BY shipping_country
ORDER BY revenue DESC
LIMIT 10;

-- Daily order counts
SELECT
    toDate(order_date) AS day,
    count() AS orders,
    sum(toDecimal64(quantity * unit_price, 2)) AS daily_revenue
FROM exam_practice.sales_orders
GROUP BY day
ORDER BY day;

-- Weekly revenue
SELECT
    toStartOfWeek(order_date) AS week,
    count() AS orders,
    sum(toDecimal64(quantity * unit_price, 2)) AS revenue
FROM exam_practice.sales_orders
GROUP BY week
ORDER BY week;

-- Hourly event distribution (web events)
SELECT
    toHour(event_timestamp) AS hour,
    count() AS events,
    uniq(user_id) AS unique_users
FROM exam_practice.web_events
GROUP BY hour
ORDER BY hour;

-- Event type breakdown by device
SELECT
    device_type,
    event_type,
    count() AS cnt,
    avg(duration_ms) AS avg_duration
FROM exam_practice.web_events
GROUP BY device_type, event_type
ORDER BY device_type, cnt DESC;

-- Conversion funnel by session
SELECT
    session_id,
    countIf(event_type = 'page_view') AS page_views,
    countIf(event_type = 'click') AS clicks,
    countIf(event_type = 'add_to_cart') AS add_to_carts,
    countIf(event_type = 'purchase') AS purchases
FROM exam_practice.web_events
GROUP BY session_id
HAVING purchases > 0
ORDER BY session_id;

-- Revenue by payment method and month
SELECT
    toStartOfMonth(order_date) AS month,
    payment_method,
    count() AS orders,
    sum(toDecimal64(quantity * unit_price, 2)) AS revenue
FROM exam_practice.sales_orders
GROUP BY month, payment_method
ORDER BY month, payment_method;

-- Using WITH ROLLUP for subtotals
SELECT
    category,
    shipping_country,
    count() AS orders,
    sum(toDecimal64(quantity * unit_price, 2)) AS revenue
FROM exam_practice.sales_orders
GROUP BY category, shipping_country WITH ROLLUP
ORDER BY category, shipping_country;


-- ─────────────────────────────────────────────
-- 3.5  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 3.A:
-- Write a query to find all products whose name starts with a vowel,
-- ordered by unit_price descending.

-- CHALLENGE 3.B:
-- Calculate the average time between orders (in days) per customer.
-- Hint: Use groupArray and arrayDifference.

-- CHALLENGE 3.C:
-- Create a report showing the top 3 countries by revenue for each category.
-- Hint: Use window functions or a subquery with ROW_NUMBER().

-- CHALLENGE 3.D:
-- For web events, calculate the bounce rate per referrer domain.
-- A "bounce" is a session with only 1 page_view and no other events.


-- ─────────────────────────────────────────────
-- 3.6  Window Functions
-- ─────────────────────────────────────────────

-- ── 3.6.1  ROW_NUMBER, RANK, DENSE_RANK ──

-- Rank products by unit_price within each category
SELECT
    category,
    product_name,
    unit_price,
    ROW_NUMBER()  OVER (PARTITION BY category ORDER BY unit_price DESC) AS row_num,
    RANK()        OVER (PARTITION BY category ORDER BY unit_price DESC) AS rnk,
    DENSE_RANK()  OVER (PARTITION BY category ORDER BY unit_price DESC) AS dense_rnk
FROM exam_practice.sales_orders
ORDER BY category, unit_price DESC
LIMIT 20;

-- TIP: RANK() leaves gaps after ties (1,1,3). DENSE_RANK() does not (1,1,2).
-- ROW_NUMBER() always assigns unique sequential numbers regardless of ties.

-- Top-N-per-group pattern (exam favourite): top 2 most expensive products per category
SELECT category, product_name, unit_price
FROM (
    SELECT
        category,
        product_name,
        unit_price,
        ROW_NUMBER() OVER (PARTITION BY category ORDER BY unit_price DESC) AS rn
    FROM exam_practice.sales_orders
)
WHERE rn <= 2
ORDER BY category, unit_price DESC;


-- ── 3.6.2  LEAD and LAG ──

-- Compare each order's total value to the previous and next order
SELECT
    order_id,
    customer_id,
    toDate(order_date)                                  AS order_day,
    toDecimal64(quantity * unit_price, 2)               AS order_total,
    LAG (toDecimal64(quantity * unit_price, 2), 1, 0)
        OVER (ORDER BY order_date)                      AS prev_order_total,
    LEAD(toDecimal64(quantity * unit_price, 2), 1, 0)
        OVER (ORDER BY order_date)                      AS next_order_total
FROM exam_practice.sales_orders
ORDER BY order_date
LIMIT 10;

-- LAG within a partition: per-customer price history
SELECT
    customer_id,
    order_date,
    unit_price,
    LAG(unit_price, 1) OVER (PARTITION BY customer_id ORDER BY order_date) AS prev_price
FROM exam_practice.sales_orders
WHERE customer_id IN ('C-2001', 'C-2002', 'C-2003')
ORDER BY customer_id, order_date;


-- ── 3.6.3  Running totals and moving averages ──

-- Cumulative revenue ordered by date
SELECT
    toDate(order_date)                       AS order_day,
    toDecimal64(quantity * unit_price, 2)    AS daily_revenue,
    sum(toDecimal64(quantity * unit_price, 2))
        OVER (ORDER BY order_date
              ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_total
FROM exam_practice.sales_orders
ORDER BY order_date;

-- 3-row moving average of unit_price
SELECT
    order_id,
    order_date,
    unit_price,
    avg(unit_price)
        OVER (ORDER BY order_date ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS moving_avg_3
FROM exam_practice.sales_orders
ORDER BY order_date
LIMIT 15;


-- ── 3.6.4  FIRST_VALUE and LAST_VALUE ──

-- First and last order amount per customer (requires full frame for LAST_VALUE)
SELECT
    customer_id,
    order_id,
    order_date,
    toDecimal64(quantity * unit_price, 2) AS order_total,
    FIRST_VALUE(toDecimal64(quantity * unit_price, 2))
        OVER (PARTITION BY customer_id ORDER BY order_date) AS first_order_amt,
    LAST_VALUE(toDecimal64(quantity * unit_price, 2))
        OVER (PARTITION BY customer_id ORDER BY order_date
              ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS last_order_amt
FROM exam_practice.sales_orders
WHERE customer_id IN ('C-2001', 'C-2003')
ORDER BY customer_id, order_date;

-- NOTE: Without the explicit ROWS BETWEEN frame, LAST_VALUE defaults to
-- ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW, which returns the
-- current row's value — not the last row in the partition. Always specify
-- the full frame when you need the true last value.


-- ─────────────────────────────────────────────
-- 3.7  Array Functions
-- ─────────────────────────────────────────────

-- ── 3.7.1  groupArray ──

-- Collect all product names purchased by each customer into an array
SELECT
    customer_id,
    groupArray(product_name)                     AS products_bought,
    length(groupArray(product_name))             AS order_count
FROM exam_practice.sales_orders
GROUP BY customer_id
ORDER BY order_count DESC
LIMIT 5;

-- groupArrayMovingSum: cumulative sum array per customer
SELECT
    customer_id,
    groupArray(toDecimal64(quantity * unit_price, 2))            AS amounts,
    groupArrayMovingSum(toDecimal64(quantity * unit_price, 2))   AS running_totals
FROM exam_practice.sales_orders
GROUP BY customer_id
HAVING length(amounts) > 1;


-- ── 3.7.2  arrayMap and arrayFilter ──

-- arrayMap: add 20% tax to each price in a customer's array
SELECT
    customer_id,
    groupArray(unit_price)                                  AS prices,
    arrayMap(p -> round(p * 1.2, 2), groupArray(unit_price)) AS prices_with_tax
FROM exam_practice.sales_orders
GROUP BY customer_id
LIMIT 3;

-- arrayFilter: keep only items priced above 50
SELECT
    customer_id,
    arrayFilter(p -> p > 50, groupArray(unit_price)) AS expensive_items
FROM exam_practice.sales_orders
GROUP BY customer_id
HAVING length(expensive_items) > 0
LIMIT 5;

-- arraySum and arrayAvg
SELECT
    customer_id,
    arraySum  (groupArray(unit_price))           AS total,
    round(arrayAvg(groupArray(unit_price)), 2)   AS avg_price
FROM exam_practice.sales_orders
GROUP BY customer_id
LIMIT 5;


-- ── 3.7.3  has, hasAll, hasAny, indexOf ──

-- Did a customer buy from Electronics? Did they buy from both Electronics and Accessories?
SELECT
    customer_id,
    groupArray(category)                                      AS categories_bought,
    has   (groupArray(category), 'Electronics')               AS bought_electronics,
    hasAll(groupArray(category), ['Electronics','Accessories']) AS bought_both
FROM exam_practice.sales_orders
GROUP BY customer_id;

-- indexOf: find position of a product in a customer's purchase array
SELECT
    customer_id,
    groupArray(product_name)                             AS products,
    indexOf(groupArray(product_name), 'Wireless Mouse')  AS mouse_position
FROM exam_practice.sales_orders
GROUP BY customer_id
HAVING mouse_position > 0;


-- ── 3.7.4  arrayDifference – days between consecutive orders ──
-- This is the answer to CHALLENGE 3.B above.

SELECT
    customer_id,
    groupArray(toUnixTimestamp(order_date))     AS ts_arr,
    arrayMap(
        x -> toInt32(intDiv(x, 86400)),
        arrayFilter(
            x -> x > 0,
            arrayDifference(groupArray(toUnixTimestamp(order_date)))
        )
    )                                           AS days_between_orders
FROM exam_practice.sales_orders
GROUP BY customer_id
HAVING length(ts_arr) > 1;


-- ── 3.7.5  Nested data type ──
-- Nested is syntactic sugar for parallel arrays of equal length.
-- It appears in exam questions about semi-structured data.

CREATE TABLE IF NOT EXISTS exam_practice.orders_with_items
(
    order_id  UInt32,
    items     Nested(
        product  String,
        qty      UInt16,
        price    Decimal(10, 2)
    )
)
ENGINE = MergeTree()
ORDER BY order_id;

INSERT INTO exam_practice.orders_with_items VALUES
    (1, ['Wireless Mouse', 'USB-C Hub'],  [1, 2], [29.99, 49.99]),
    (2, ['Desk Lamp',      'Notebook Set'], [1, 3], [34.50, 12.99]);

-- Each sub-column is accessed as items.product, items.qty, etc.
SELECT order_id, items.product, items.qty, items.price
FROM exam_practice.orders_with_items;

-- Access a specific element (1-indexed)
SELECT order_id, items.product[1] AS first_product
FROM exam_practice.orders_with_items;

-- TIP: Nested columns are stored as separate arrays; you cannot filter on
-- one sub-column and read another in PREWHERE — read both together in WHERE.
