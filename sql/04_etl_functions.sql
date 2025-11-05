-- 04_etl_functions.sql

-- ====================================================================================
-- 1. CHARGEMENT DES DONNÉES BRUTES (LOAD)
-- ====================================================================================

TRUNCATE TABLE
    staging.dim_date,
    staging.dim_location,
    staging.dim_customer,
    staging.dim_supplier,
    staging.dim_store,
    staging.dim_employee,
    staging.dim_category,
    staging.dim_product,
    staging.dim_transaction,
    staging.fact_sales;

-- REMPLACEZ LES CHEMINS PAR LES CHEMINS ABSOLUS SUR VOTRE SYSTÈME
COPY staging.dim_date FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_date.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.dim_location FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_location.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.dim_customer FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_customer.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.dim_supplier FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_supplier.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.dim_store FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_store.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.dim_employee FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_employee.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.dim_category FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_category.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.dim_product FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_product.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.dim_transaction FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_transaction.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY staging.fact_sales FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/fact_sales.csv' WITH (FORMAT CSV, HEADER TRUE);


-- ====================================================================================
-- 2. FONCTIONS UTILITAIRES (LOGGING ET NETTOYAGE)
-- ====================================================================================

-- TODO: FIX LOGS WORKING NOT AS INTENDED

CREATE OR REPLACE FUNCTION dwh.log_etl_start(p_process_name VARCHAR)
RETURNS INTEGER AS $$
DECLARE
    v_log_id INTEGER;
BEGIN
    INSERT INTO dwh.etl_log (process_name, status)
    VALUES (p_process_name, 'RUNNING')
    RETURNING log_id INTO v_log_id;
    RETURN v_log_id;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION dwh.log_etl_end(
    p_log_id INTEGER,
    p_status VARCHAR,
    p_rows_affected INTEGER DEFAULT NULL,
    p_error_message TEXT DEFAULT NULL
)
RETURNS VOID AS $$
BEGIN
    UPDATE dwh.etl_log
    SET end_time = NOW(),
        status = p_status,
        rows_affected = p_rows_affected,
        error_message = p_error_message
    WHERE log_id = p_log_id;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION staging.safe_parse_date(p_text_date TEXT)
RETURNS DATE AS $$
DECLARE
    v_date DATE;
BEGIN
    IF p_text_date IS NULL OR p_text_date IN ('', 'Unknown') THEN
        RETURN NULL;
    END IF;

    -- Format: YYYY-MM-DD (ISO) or YYYY-MM-DD HH:MI:SS
    BEGIN
        v_date := p_text_date::DATE;
        RETURN v_date;
    EXCEPTION WHEN others THEN
    END;

    -- Format: MM/DD/YYYY
    BEGIN
        v_date := TO_DATE(p_text_date, 'MM/DD/YYYY');
        RETURN v_date;
    EXCEPTION WHEN others THEN
    END;

    -- Format: DD-MM-YYYY
    BEGIN
        v_date := TO_DATE(p_text_date, 'DD-MM-YYYY');
        RETURN v_date;
    EXCEPTION WHEN others THEN
    END;

    -- Format: YYYYMMDD
    BEGIN
        v_date := TO_DATE(p_text_date, 'YYYYMMDD');
        RETURN v_date;
    EXCEPTION WHEN others THEN
    END;

    RETURN NULL;

END;
$$ LANGUAGE plpgsql;


-- ====================================================================================
-- 3. FONCTIONS ETL (TRANSFORM & LOAD)
-- ====================================================================================

-- ------------------------------------------------------------------------------------
-- ETL DIM_DATE
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_date()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_date');

    INSERT INTO dwh.dim_date (
        date_key, full_date, year_number, month_number, month_name,
        quarter_number, day_of_week, is_weekend, is_promotion_date,
        week_of_year, day_of_year, season
    )
    SELECT
        date_key::INTEGER,
        full_date::DATE,
        year_number::INTEGER,
        month_number::INTEGER,
        month_name,
        quarter_number::INTEGER,
        day_of_week::INTEGER,
        is_weekend::BOOLEAN,
        is_promotion_date::BOOLEAN,
        week_of_year::INTEGER,
        day_of_year::INTEGER,
        season
    FROM staging.dim_date;

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL DIM_LOCATION
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_location()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER := 0;
    v_rows_update INTEGER;
    v_rows_insert INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_location');

    CREATE TEMP TABLE tmp_clean_location ON COMMIT DROP AS
    SELECT
        location_business_key::INTEGER AS location_business_key,
        TRIM(country) AS country,
        TRIM(region) AS region,
        TRIM(postal_code) AS postal_code,
        TRIM(city) AS city,
        TRIM(address) AS address
    FROM staging.dim_location
    WHERE location_business_key IS NOT NULL;

    UPDATE dwh.dim_location d
    SET effective_end_date = NOW(),
        current_flag = FALSE
    FROM tmp_clean_location s
    WHERE d.location_business_key = s.location_business_key
      AND d.current_flag = TRUE
      AND (
           d.country IS DISTINCT FROM s.country
        OR d.region IS DISTINCT FROM s.region
        OR d.postal_code IS DISTINCT FROM s.postal_code
        OR d.city IS DISTINCT FROM s.city
        OR d.address IS DISTINCT FROM s.address
      );
    GET DIAGNOSTICS v_rows_update = ROW_COUNT;
    v_rows := v_rows + v_rows_update;

    INSERT INTO dwh.dim_location (
        location_business_key, country, region, postal_code, city, address,
        effective_start_date, effective_end_date, current_flag
    )
    SELECT
        s.location_business_key, s.country, s.region, s.postal_code, s.city, s.address,
        NOW(), NULL, TRUE
    FROM tmp_clean_location s
    LEFT JOIN dwh.dim_location d
      ON s.location_business_key = d.location_business_key AND d.current_flag = TRUE
    WHERE d.location_key IS NULL
       OR (
           d.country IS DISTINCT FROM s.country
        OR d.region IS DISTINCT FROM s.region
        OR d.postal_code IS DISTINCT FROM s.postal_code
        OR d.city IS DISTINCT FROM s.city
        OR d.address IS DISTINCT FROM s.address
      );
    GET DIAGNOSTICS v_rows_insert = ROW_COUNT;
    v_rows := v_rows + v_rows_insert;

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL DIM_SUPPLIER
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_supplier()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER := 0;
    v_rows_update INTEGER;
    v_rows_insert INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_supplier');

    CREATE TEMP TABLE tmp_clean_supplier ON COMMIT DROP AS
    SELECT
        s.supplier_business_key::INTEGER AS supplier_business_key,
        TRIM(s.supplier_type) AS supplier_type,
        TRIM(s.company_name) AS company_name,
        TRIM(s.contact_name) AS contact_name,
        TRIM(s.contact_title) AS contact_title,
        loc.location_key,
        TRIM(s.home_page) AS home_page,
        TRIM(s.credit_rating) AS credit_rating,
        staging.safe_parse_date(s.contract_start_date_key) AS contract_start_date,
        staging.safe_parse_date(s.contract_end_date_key) AS contract_end_date
    FROM staging.dim_supplier s
    JOIN dwh.dim_location loc
      ON loc.location_business_key = s.location_business_key::INTEGER
      AND loc.current_flag = TRUE
    WHERE s.supplier_business_key IS NOT NULL;

    UPDATE dwh.dim_supplier d
    SET effective_end_date = NOW(),
        current_flag = FALSE
    FROM tmp_clean_supplier s
    WHERE d.supplier_business_key = s.supplier_business_key
      AND d.current_flag = TRUE
      AND (
           d.supplier_type IS DISTINCT FROM s.supplier_type
        OR d.company_name IS DISTINCT FROM s.company_name
        OR d.contact_name IS DISTINCT FROM s.contact_name
        OR d.contact_title IS DISTINCT FROM s.contact_title
        OR d.location_key IS DISTINCT FROM s.location_key
        OR d.home_page IS DISTINCT FROM s.home_page
        OR d.credit_rating IS DISTINCT FROM s.credit_rating
        OR d.contract_start_date IS DISTINCT FROM s.contract_start_date
        OR d.contract_end_date IS DISTINCT FROM s.contract_end_date
      );
    GET DIAGNOSTICS v_rows_update = ROW_COUNT;
    v_rows := v_rows + v_rows_update;

    INSERT INTO dwh.dim_supplier (
        supplier_business_key, supplier_type, company_name, contact_name,
        contact_title, location_key, home_page, credit_rating,
        contract_start_date, contract_end_date,
        effective_start_date, effective_end_date, current_flag
    )
    SELECT
        s.supplier_business_key, s.supplier_type, s.company_name, s.contact_name,
        s.contact_title, s.location_key, s.home_page, s.credit_rating,
        s.contract_start_date, s.contract_end_date,
        NOW(), NULL, TRUE
    FROM tmp_clean_supplier s
    LEFT JOIN dwh.dim_supplier d
      ON s.supplier_business_key = d.supplier_business_key AND d.current_flag = TRUE
    WHERE d.supplier_key IS NULL
       OR (
           d.supplier_type IS DISTINCT FROM s.supplier_type
        OR d.company_name IS DISTINCT FROM s.company_name
        OR d.contact_name IS DISTINCT FROM s.contact_name
        OR d.contact_title IS DISTINCT FROM s.contact_title
        OR d.location_key IS DISTINCT FROM s.location_key
        OR d.home_page IS DISTINCT FROM s.home_page
        OR d.credit_rating IS DISTINCT FROM s.credit_rating
        OR d.contract_start_date IS DISTINCT FROM s.contract_start_date
        OR d.contract_end_date IS DISTINCT FROM s.contract_end_date
      );
    GET DIAGNOSTICS v_rows_insert = ROW_COUNT;
    v_rows := v_rows + v_rows_insert;

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL DIM_CATEGORY
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_category()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER := 0;
    v_rows_pass INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_category');

    INSERT INTO dwh.dim_category (
        category_business_key, parent_category_key, category_name, description
    )
    SELECT
        category_business_key::INTEGER,
        NULL,
        TRIM(category_name),
        TRIM(description)
    FROM staging.dim_category
    WHERE parent_category_key IS NULL OR parent_category_key = '';

    GET DIAGNOSTICS v_rows_pass = ROW_COUNT;
    v_rows := v_rows + v_rows_pass;

    INSERT INTO dwh.dim_category (
        category_business_key, parent_category_key, category_name, description
    )
    SELECT
        s.category_business_key::INTEGER,
        d_parent.category_key,
        TRIM(s.category_name),
        TRIM(s.description)
    FROM staging.dim_category s
    JOIN dwh.dim_category d_parent
      ON d_parent.category_business_key = s.parent_category_key::INTEGER
    WHERE s.parent_category_key IS NOT NULL AND s.parent_category_key != '';

    GET DIAGNOSTICS v_rows_pass = ROW_COUNT;
    v_rows := v_rows + v_rows_pass;

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL DIM_PRODUCT
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_product()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER := 0;
    v_rows_update INTEGER;
    v_rows_insert INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_product');

    CREATE TEMP TABLE tmp_clean_product ON COMMIT DROP AS
    SELECT
        p.product_business_key::INTEGER AS product_business_key,
        REPLACE(TRIM(p.product_name), E'\n', ' ') AS product_name,
        TRIM(p.category) AS category,
        TRIM(p.subcategory) AS subcategory,
        cat.category_key,
        sup.supplier_key,
        TRIM(p.brand_name) AS brand_name,
        TRIM(p.package_size) AS package_size,
        p.weight::DECIMAL,
        p.quantity_per_unit::INTEGER,
        GREATEST(0, p.unit_price::DECIMAL(10,2)) AS unit_price,
        GREATEST(0, p.units_in_stock::INTEGER) AS units_in_stock,
        GREATEST(0, p.units_on_order::INTEGER) AS units_on_order,
        GREATEST(0, p.reorder_level::INTEGER) AS reorder_level,
        p.discontinued::BOOLEAN,
        p.restricted::BOOLEAN
    FROM staging.dim_product p
    JOIN dwh.dim_category cat
      ON cat.category_business_key = p.category_business_key::INTEGER
    JOIN dwh.dim_supplier sup
      ON sup.supplier_business_key = p.supplier_business_key::INTEGER
      AND sup.current_flag = TRUE
    WHERE p.product_business_key IS NOT NULL;

    UPDATE dwh.dim_product d
    SET effective_end_date = NOW(),
        current_flag = FALSE
    FROM tmp_clean_product s
    WHERE d.product_business_key = s.product_business_key
      AND d.current_flag = TRUE
      AND (
           d.product_name IS DISTINCT FROM s.product_name
        OR d.category_key IS DISTINCT FROM s.category_key
        OR d.supplier_key IS DISTINCT FROM s.supplier_key
        OR d.brand_name IS DISTINCT FROM s.brand_name
        OR d.unit_price IS DISTINCT FROM s.unit_price
        OR d.discontinued IS DISTINCT FROM s.discontinued
      );
    GET DIAGNOSTICS v_rows_update = ROW_COUNT;
    v_rows := v_rows + v_rows_update;

    INSERT INTO dwh.dim_product (
        product_business_key, product_name, category, subcategory,
        category_key, brand_name, package_size, weight, supplier_key,
        quantity_per_unit, unit_price, units_in_stock, units_on_order,
        reorder_level, discontinued, restricted,
        effective_start_date, effective_end_date, current_flag
    )
    SELECT
        s.product_business_key, s.product_name, s.category, s.subcategory,
        s.category_key, s.brand_name, s.package_size, s.weight, s.supplier_key,
        s.quantity_per_unit, s.unit_price, s.units_in_stock, s.units_on_order,
        s.reorder_level, s.discontinued, s.restricted,
        NOW(), NULL, TRUE
    FROM tmp_clean_product s
    LEFT JOIN dwh.dim_product d
      ON s.product_business_key = d.product_business_key AND d.current_flag = TRUE
    WHERE d.product_key IS NULL
       OR (
           d.product_name IS DISTINCT FROM s.product_name
        OR d.category_key IS DISTINCT FROM s.category_key
        OR d.supplier_key IS DISTINCT FROM s.supplier_key
        OR d.brand_name IS DISTINCT FROM s.brand_name
        OR d.unit_price IS DISTINCT FROM s.unit_price
        OR d.discontinued IS DISTINCT FROM s.discontinued
      );
    GET DIAGNOSTICS v_rows_insert = ROW_COUNT;
    v_rows := v_rows + v_rows_insert;

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL DIM_EMPLOYEE
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_employee()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER := 0;
    v_rows_update INTEGER;
    v_rows_insert INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_employee');

    CREATE TEMP TABLE tmp_clean_employee ON COMMIT DROP AS
    SELECT
        e.employee_business_key::DECIMAL::INTEGER AS employee_business_key,
        TRIM(e.job_title) AS job_title,
        NULLIF(e.manager_key, '')::DECIMAL::INTEGER AS manager_business_key,
        st.store_key AS store_key,
        CASE
            WHEN e.last_name IS NULL OR e.last_name = ''
            THEN TRIM(SUBSTRING(e.first_name FROM 1 FOR POSITION(' ' IN e.first_name) - 1))
            ELSE TRIM(e.first_name)
        END AS first_name,
        CASE
            WHEN e.last_name IS NULL OR e.last_name = ''
            THEN TRIM(SUBSTRING(e.first_name FROM POSITION(' ' IN e.first_name) + 1))
            ELSE TRIM(e.last_name)
        END AS last_name,
        staging.safe_parse_date(e.hire_date_key) AS hire_date,
        staging.safe_parse_date(e.termination_date_key) AS termination_date,
        e.salary::DECIMAL,
        NULLIF(TRIM(e.phone), '') AS phone,
        TRIM(e.email) AS email,
        staging.safe_parse_date(e.date_of_birth_key) AS date_of_birth,
        CASE
            WHEN UPPER(LEFT(e.gender, 1)) = 'M' OR UPPER(e.gender) = 'HOMME' THEN 'M'
            WHEN UPPER(LEFT(e.gender, 1)) = 'F' OR UPPER(e.gender) = 'FEMME' THEN 'F'
            ELSE 'U'
        END AS gender
    FROM staging.dim_employee e
    JOIN dwh.dim_store st
      ON st.store_business_key = e.store_key::DECIMAL::INTEGER
      AND st.current_flag = TRUE
    WHERE e.employee_business_key IS NOT NULL
      AND staging.safe_parse_date(e.hire_date_key) IS NOT NULL;

    UPDATE dwh.dim_employee d
    SET effective_end_date = NOW(),
        current_flag = FALSE
    FROM tmp_clean_employee s
    WHERE d.employee_business_key = s.employee_business_key
      AND d.current_flag = TRUE
      AND (
           d.job_title IS DISTINCT FROM s.job_title
        OR d.first_name IS DISTINCT FROM s.first_name
        OR d.last_name IS DISTINCT FROM s.last_name
        OR d.termination_date IS DISTINCT FROM s.termination_date
        OR d.salary IS DISTINCT FROM s.salary
        OR d.store_key IS DISTINCT FROM s.store_key
      );
    GET DIAGNOSTICS v_rows_update = ROW_COUNT;
    v_rows := v_rows + v_rows_update;

    INSERT INTO dwh.dim_employee (
        employee_business_key, job_title, manager_key, first_name, last_name,
        store_key, hire_date, termination_date, salary, phone, email,
        date_of_birth, gender,
        effective_start_date, effective_end_date, current_flag
    )
    SELECT
        s.employee_business_key, s.job_title, NULL, s.first_name, s.last_name,
        s.store_key, s.hire_date, s.termination_date, s.salary, s.phone, s.email,
        s.date_of_birth, s.gender,
        NOW(), NULL, TRUE
    FROM tmp_clean_employee s
    LEFT JOIN dwh.dim_employee d
      ON s.employee_business_key = d.employee_business_key AND d.current_flag = TRUE
    WHERE d.employee_key IS NULL
       OR (
           d.job_title IS DISTINCT FROM s.job_title
        OR d.first_name IS DISTINCT FROM s.first_name
        OR d.last_name IS DISTINCT FROM s.last_name
        OR d.termination_date IS DISTINCT FROM s.termination_date
        OR d.salary IS DISTINCT FROM s.salary
        OR d.store_key IS DISTINCT FROM s.store_key
      );
    GET DIAGNOSTICS v_rows_insert = ROW_COUNT;
    v_rows := v_rows + v_rows_insert;

    -- 3. Mettre à jour la clé manager (auto-jointure)
    UPDATE dwh.dim_employee d
    SET manager_key = mgr.employee_key
    FROM tmp_clean_employee s
    JOIN dwh.dim_employee mgr
      ON mgr.employee_business_key = s.manager_business_key
      AND mgr.current_flag = TRUE
    WHERE d.employee_business_key = s.employee_business_key
      AND d.current_flag = TRUE;

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL DIM_STORE
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_store()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER := 0;
    v_rows_update INTEGER;
    v_rows_insert INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_store');

    CREATE TEMP TABLE tmp_clean_store ON COMMIT DROP AS
    SELECT
        s.store_business_key::DECIMAL::INTEGER AS store_business_key,
        TRIM(s.store_name) AS store_name,
        TRIM(s.city) AS city,
        TRIM(s.country) AS country,
        loc.location_key,
        s.store_area_m2::DECIMAL,
        NULLIF(TRIM(s.phone), '') AS phone,
        TRIM(s.email) AS email,
        NULLIF(s.director_key, '')::DECIMAL::INTEGER AS director_business_key,
        TRIM(s.store_type) AS store_type,
        TRIM(s.status) AS status,
        s.franchise_flag::BOOLEAN,
        s.warehouse_flag::BOOLEAN,
        s.loyalty_points_program::BOOLEAN,
        staging.safe_parse_date(s.opening_date_key) AS opening_date,
        staging.safe_parse_date(s.closing_date_key) AS closing_date
    FROM staging.dim_store s
    JOIN dwh.dim_location loc
      ON loc.location_business_key = s.location_business_key::DECIMAL::INTEGER AND loc.current_flag = TRUE
    WHERE s.store_business_key IS NOT NULL;

    -- 1. Fermer les anciens enregistrements
    UPDATE dwh.dim_store d
    SET effective_end_date = NOW(),
        current_flag = FALSE
    FROM tmp_clean_store s
    WHERE d.store_business_key = s.store_business_key
      AND d.current_flag = TRUE
      AND (
           d.store_name IS DISTINCT FROM s.store_name
        OR d.location_key IS DISTINCT FROM s.location_key
        -- On ne vérifie pas director_key ici, géré par l'UPDATE
        OR d.status IS DISTINCT FROM s.status
        OR d.closing_date IS DISTINCT FROM s.closing_date
      );
    GET DIAGNOSTICS v_rows_update = ROW_COUNT;
    v_rows := v_rows + v_rows_update;

    -- 2. Insérer les nouveaux/modifiés (avec director_key à NULL)
    INSERT INTO dwh.dim_store (
        store_business_key, store_name, city, country, location_key,
        store_area_m2, phone, email, director_key, store_type, status,
        franchise_flag, warehouse_flag, loyalty_points_program,
        opening_date, closing_date,
        effective_start_date, effective_end_date, current_flag
    )
    SELECT
        s.store_business_key, s.store_name, s.city, s.country, s.location_key,
        s.store_area_m2, s.phone, s.email, NULL, s.store_type, s.status, -- director_key est NULL
        s.franchise_flag, s.warehouse_flag, s.loyalty_points_program,
        s.opening_date, s.closing_date,
        NOW(), NULL, TRUE
    FROM tmp_clean_store s
    LEFT JOIN dwh.dim_store d
      ON s.store_business_key = d.store_business_key AND d.current_flag = TRUE
    WHERE d.store_key IS NULL
       OR (
           d.store_name IS DISTINCT FROM s.store_name
        OR d.location_key IS DISTINCT FROM s.location_key
        OR d.status IS DISTINCT FROM s.status
        OR d.closing_date IS DISTINCT FROM s.closing_date
      );
    GET DIAGNOSTICS v_rows_insert = ROW_COUNT;
    v_rows := v_rows + v_rows_insert;

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL UPDATE EMPLOYEE
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.update_store_director_key()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('update_store_director_key');

    UPDATE dwh.dim_store st
    SET director_key = e.employee_key
    FROM staging.dim_store s
    JOIN dwh.dim_employee e
      ON e.employee_business_key = s.director_key::DECIMAL::INTEGER
      AND e.current_flag = TRUE
    WHERE st.store_business_key = s.store_business_key::DECIMAL::INTEGER
      AND st.current_flag = TRUE
      AND st.director_key IS NULL; -- Ne met à jour que si manquant

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL DIM_CUSTOMER
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_customer()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER := 0;
    v_rows_update INTEGER;
    v_rows_insert INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_customer');

    CREATE TEMP TABLE tmp_clean_customer ON COMMIT DROP AS
    WITH ranked_customers AS (
        SELECT
            c.customer_business_key::DECIMAL::INTEGER AS customer_business_key,
            INITCAP(TRIM(c.first_name)) AS first_name,
            INITCAP(TRIM(c.last_name)) AS last_name,
            TRIM(c.country) AS country,
            loc.location_key,
            NULLIF(TRIM(c.phone), '') AS phone,

            REPLACE(TRIM(LOWER(c.email)), '_at_', '@') AS email,

            staging.safe_parse_date(c.date_of_birth_key) AS date_of_birth,
            CASE
                WHEN UPPER(LEFT(c.gender, 1)) = 'M' OR UPPER(c.gender) = 'HOMME' THEN 'M'
                WHEN UPPER(LEFT(c.gender, 1)) = 'F' OR UPPER(c.gender) = 'FEMME' THEN 'F'
                ELSE 'U'
            END AS gender,
            staging.safe_parse_date(c.last_purchase_date_key) AS last_purchase_date,
            c.loyalty_program::BOOLEAN AS loyalty_program,
            c.loyalty_points::INTEGER AS loyalty_points,
            staging.safe_parse_date(c.signup_date_key) AS signup_date,
            TRIM(c.income_level) AS income_level,
            staging.safe_parse_date(c.last_interaction_date_key) AS last_interaction_date,

            ROW_NUMBER() OVER(
                PARTITION BY
                    INITCAP(TRIM(c.first_name)),
                    INITCAP(TRIM(c.last_name)),
                    REPLACE(TRIM(LOWER(c.email)), '_at_', '@'), -- Doit correspondre
                    staging.safe_parse_date(c.date_of_birth_key)
                ORDER BY c.customer_business_key::DECIMAL::INTEGER ASC
            ) as rn
        FROM staging.dim_customer c
        JOIN dwh.dim_location loc
          ON loc.location_business_key = c.location_business_key::DECIMAL::INTEGER
          AND loc.current_flag = TRUE
        WHERE c.customer_business_key IS NOT NULL
          AND c.email IS NOT NULL AND c.email != ''
          AND c.first_name IS NOT NULL AND c.first_name != ''
    )
    SELECT *
    FROM ranked_customers
    WHERE rn = 1;

    -- 1. Fermer les anciens enregistrements
    UPDATE dwh.dim_customer d
    SET effective_end_date = NOW(),
        current_flag = FALSE
    FROM tmp_clean_customer s
    WHERE d.customer_business_key = s.customer_business_key
      AND d.current_flag = TRUE
      AND (
           d.first_name IS DISTINCT FROM s.first_name
        OR d.last_name IS DISTINCT FROM s.last_name
        OR d.location_key IS DISTINCT FROM s.location_key
        OR d.phone IS DISTINCT FROM s.phone
        OR d.email IS DISTINCT FROM s.email
        OR d.gender IS DISTINCT FROM s.gender
        OR d.income_level IS DISTINCT FROM s.income_level
      );
    GET DIAGNOSTICS v_rows_update = ROW_COUNT;
    v_rows := v_rows + v_rows_update;

    -- 2. Insérer les nouveaux/modifiés
    INSERT INTO dwh.dim_customer (
        customer_business_key, first_name, last_name, country, location_key,
        phone, email, date_of_birth, gender, last_purchase_date,
        loyalty_program, loyalty_points, signup_date, income_level,
        last_interaction_date,
        effective_start_date, effective_end_date, current_flag
    )
    SELECT
        s.customer_business_key, s.first_name, s.last_name, s.country, s.location_key,
        s.phone, s.email, s.date_of_birth, s.gender, s.last_purchase_date,
        s.loyalty_program, s.loyalty_points, s.signup_date, s.income_level,
        s.last_interaction_date,
        NOW(), NULL, TRUE
    FROM tmp_clean_customer s
    LEFT JOIN dwh.dim_customer d
      ON s.customer_business_key = d.customer_business_key AND d.current_flag = TRUE
    WHERE d.customer_key IS NULL
       OR (
           d.first_name IS DISTINCT FROM s.first_name
        OR d.last_name IS DISTINCT FROM s.last_name
        OR d.location_key IS DISTINCT FROM s.location_key
        OR d.phone IS DISTINCT FROM s.phone
        OR d.email IS DISTINCT FROM s.email
        OR d.gender IS DISTINCT FROM s.gender
        OR d.income_level IS DISTINCT FROM s.income_level
      );
    GET DIAGNOSTICS v_rows_insert = ROW_COUNT;
    v_rows := v_rows + v_rows_insert;

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL DIM_TRANSACTION
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_dim_transaction()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_dim_transaction');

    CREATE TEMP TABLE tmp_tx_supplier_lookup ON COMMIT DROP AS
    SELECT DISTINCT ON (s_fs.transaction_id)
        s_fs.transaction_id::INTEGER AS transaction_id,
        p.supplier_key
    FROM staging.fact_sales s_fs
    JOIN dwh.dim_product p
      ON p.product_business_key = s_fs.product_key::INTEGER AND p.current_flag = TRUE;

    INSERT INTO dwh.dim_transaction (
        customer_key, employee_key, payment_method, transaction_channel,
        invoice_number, transaction_date_key, required_date_key,
        shipped_date_key, supplier_key, freight, shipping_location_key,
        return_flag, return_reason
    )
    SELECT
        c.customer_key,
        e.employee_key,
        TRIM(t.payment_method),
        TRIM(t.transaction_channel),
        t.invoice_number::INTEGER,
        t.transaction_date_key::INTEGER,
        t.required_date_key::INTEGER,
        t.shipped_date_key::INTEGER,
        spl.supplier_key,
        t.freight::DECIMAL(10,2),
        loc.location_key,
        t.return_flag::BOOLEAN,
        TRIM(t.return_reason)
    FROM staging.dim_transaction t
    JOIN dwh.dim_customer c
      ON c.customer_business_key = t.customer_key::INTEGER AND c.current_flag = TRUE
    JOIN dwh.dim_employee e
      ON e.employee_business_key = t.employee_key::INTEGER AND e.current_flag = TRUE
    JOIN dwh.dim_location loc
      ON loc.location_business_key = t.shipping_location_key::INTEGER AND loc.current_flag = TRUE
    JOIN tmp_tx_supplier_lookup spl
      ON spl.transaction_id = t.transaction_id::INTEGER
    JOIN dwh.dim_date d_tx ON d_tx.date_key = t.transaction_date_key::INTEGER
    JOIN dwh.dim_date d_req ON d_req.date_key = t.required_date_key::INTEGER;

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ------------------------------------------------------------------------------------
-- ETL FACT_SALES
-- ------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dwh.etl_fact_sales()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_fact_sales');

    INSERT INTO dwh.fact_sales (
        date_key, customer_key, store_key, product_key,
        transaction_id, quantity, unit_price, total_amount
    )
    SELECT
        s.date_key::INTEGER,
        c.customer_key,
        st.store_key,
        p.product_key,
        s.transaction_id::INTEGER,
        s.quantity::INTEGER,
        GREATEST(0, s.unit_price::DECIMAL(10,2)) AS unit_price,
        GREATEST(0, s.total_amount::DECIMAL(10,2)) AS total_amount
    FROM staging.fact_sales s
    JOIN dwh.dim_customer c
      ON c.customer_business_key = s.customer_key::INTEGER AND c.current_flag = TRUE
    JOIN dwh.dim_store st
      ON st.store_business_key = s.store_key::INTEGER AND st.current_flag = TRUE
    JOIN dwh.dim_product p
      ON p.product_business_key = s.product_key::INTEGER AND p.current_flag = TRUE
    JOIN dwh.dim_date d ON d.date_key = s.date_key::INTEGER;

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;

-- ====================================================================================
-- 4. FONCTION D'ORCHESTRATION PRINCIPALE
-- ====================================================================================

CREATE OR REPLACE FUNCTION dwh.run_nightly_etl()
RETURNS VOID AS $$
DECLARE
    v_main_log_id INTEGER;
    v_error_message TEXT;
    v_error_context TEXT;
BEGIN
    v_main_log_id := dwh.log_etl_start('run_nightly_etl');

    BEGIN
        PERFORM dwh.etl_dim_date();
        PERFORM dwh.etl_dim_location();
        PERFORM dwh.etl_dim_supplier();
        PERFORM dwh.etl_dim_category();
        PERFORM dwh.etl_dim_product();
        PERFORM dwh.etl_dim_store();
        PERFORM dwh.etl_dim_employee();
        PERFORM dwh.update_store_director_key();
        PERFORM dwh.etl_dim_customer();
        PERFORM dwh.etl_dim_transaction();
        PERFORM dwh.etl_fact_sales();

        PERFORM dwh.log_etl_end(v_main_log_id, 'SUCCESS');

    EXCEPTION
        WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_error_message = MESSAGE_TEXT, v_error_context = PG_EXCEPTION_CONTEXT;
            PERFORM dwh.log_etl_end(v_main_log_id, 'FAILED', p_error_message := 'Main orchestrator failed. Error: ' || v_error_message || ', Context: ' || v_error_context);
            RAISE NOTICE 'ETL process failed. Check dwh.etl_log for details. Error: %', v_error_message;
    END;
END;
$$ LANGUAGE plpgsql;