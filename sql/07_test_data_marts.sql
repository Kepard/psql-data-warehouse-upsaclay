-- ====================================================================================
-- 07_test_data_marts.sql
-- This script contains simple queries to test the data marts and analytical functions.
-- ====================================================================================

-- Test: Monthly Sales Growth
SELECT * FROM marts.monthly_sales_growth LIMIT 10;

-- Test: Top 3 Products Per Store
SELECT * FROM marts.top_3_products_per_store LIMIT 10;

-- Test: Top Employee Per Country
SELECT * FROM marts.top_employee_per_country LIMIT 10;

-- Test: Customer RFM Segments
SELECT * FROM marts.customer_rfm_segments LIMIT 10;
-- Example: Find top customers (segment '555')
SELECT * FROM marts.customer_rfm_segments WHERE rfm_segment = '555' LIMIT 10;

-- Test: Sales by Product Season
SELECT * FROM marts.sales_by_product_season LIMIT 10;

-- Test: Monthly Retention Cohort
SELECT * FROM marts.monthly_retention_cohort LIMIT 10;

-- Test: Materialized View - Daily Sales Summary
SELECT * FROM dwh.mv_daily_sales_summary LIMIT 10;

-- Test: Materialized View - Product Category Sales
SELECT * FROM dwh.mv_product_category_sales LIMIT 10;

-- Test: Materialized View - Store Performance
SELECT * FROM dwh.mv_store_performance LIMIT 10;