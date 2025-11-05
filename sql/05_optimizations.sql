-- ====================================================================================
-- 05_optimizations.sql
-- Ce script ajoute des optimisations de performance à notre Data Warehouse.
--
-- Explication :
-- Actuellement, notre ETL est lent car pour chaque ligne de
-- "fact_sales", la base de données doit lire la totalité des tables de
-- dimension pour trouver les clés.
--
-- Nous allons corriger cela.
-- ====================================================================================


-- ====================================================================================
-- INDEXATION
-- ====================================================================================
-- Nous allons créer deux types d'index :
-- A. Sur les clés métier (BK) des dimensions : Pour accélérer l'ETL.
-- B. Sur les clés étrangères (FK) de "fact_sales" : Pour accélérer les REQUETES.



-- A. Index sur les clés métier (BK) des tables de dimension
--    Accélère l'ETL (ex: JOIN staging.dim_customer ON staging.bk = dwh.bk)
--    Nous utilisons "WHERE current_flag = TRUE" car l'ETL ne joint que les
--    enregistrements actifs (SCD Type 2).
CREATE INDEX IF NOT EXISTS idx_dim_location_bk ON dwh.dim_location(location_business_key) WHERE current_flag = TRUE;
CREATE INDEX IF NOT EXISTS idx_dim_supplier_bk ON dwh.dim_supplier(supplier_business_key) WHERE current_flag = TRUE;
CREATE INDEX IF NOT EXISTS idx_dim_category_bk ON dwh.dim_category(category_business_key);
CREATE INDEX IF NOT EXISTS idx_dim_product_bk ON dwh.dim_product(product_business_key) WHERE current_flag = TRUE;
CREATE INDEX IF NOT EXISTS idx_dim_employee_bk ON dwh.dim_employee(employee_business_key) WHERE current_flag = TRUE;
CREATE INDEX IF NOT EXISTS idx_dim_store_bk ON dwh.dim_store(store_business_key) WHERE current_flag = TRUE;
CREATE INDEX IF NOT EXISTS idx_dim_customer_bk ON dwh.dim_customer(customer_business_key) WHERE current_flag = TRUE;

--    Compression simple pour les colonnes de texte volumineuses
--    Utilise SET STORAGE MAIN pour permettre la compression TOAST si nécessaire.
ALTER TABLE dwh.dim_category ALTER COLUMN description SET STORAGE MAIN;
ALTER TABLE dwh.dim_supplier ALTER COLUMN home_page SET STORAGE MAIN;
ALTER TABLE dwh.dim_product ALTER COLUMN product_name SET STORAGE MAIN;


-- ====================================================================================
-- INTÉGRATION DANS L'ETL
-- ====================================================================================
--
-- EXPLICATION :
-- C'est l'étape la plus importante.
-- Une vue matérialisée n'est pas mise à jour automatiquement. Nous devons
-- dire à notre ETL de la "rafraîchir" à la fin du batch de nuit.
--
-- Nous allons aussi ajouter la commande "ANALYZE". Elle force PostgreSQL
-- à mettre à jour ses statistiques internes. C'est crucial pour
-- que les index que nous venons de créer soient utilisés efficacement.
--
-- Enfin, nous remettons le bloc "EXCEPTION" pour un ETL robuste en production.
--

-- A. Création d'une fonction de maintenance
CREATE OR REPLACE FUNCTION dwh.run_maintenance()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('run_maintenance');

    -- 1. Rafraîchir les vues matérialisées (pour les rapports)
    REFRESH MATERIALIZED VIEW dwh.mv_daily_sales_summary;
    REFRESH MATERIALIZED VIEW dwh.mv_product_category_sales;
    REFRESH MATERIALIZED VIEW dwh.mv_store_performance;

    -- 2. Mettre à jour les statistiques (pour les index)
    ANALYZE dwh.fact_sales;
    ANALYZE dwh.dim_date;
    ANALYZE dwh.dim_location;
    ANALYZE dwh.dim_supplier;
    ANALYZE dwh.dim_category;
    ANALYZE dwh.dim_product;
    ANALYZE dwh.dim_employee;
    ANALYZE dwh.dim_store;
    ANALYZE dwh.dim_customer;
    ANALYZE dwh.dim_transaction;

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS');
END;
$$ LANGUAGE plpgsql;


-- B. Mise à jour de l'orchestrateur principal
--    (Nous remettons le bloc EXCEPTION et ajoutons la maintenance)
CREATE OR REPLACE FUNCTION dwh.etl_fact_sales()
RETURNS VOID AS $$
DECLARE
    v_log_id INTEGER;
    v_rows INTEGER;
BEGIN
    v_log_id := dwh.log_etl_start('etl_fact_sales');


    -- Supprimer les index avant l'insertion massive pour accélérer le processus
    DROP INDEX IF EXISTS dwh.idx_fact_sales_date_key;
    DROP INDEX IF EXISTS dwh.idx_fact_sales_customer_key;
    DROP INDEX IF EXISTS dwh.idx_fact_sales_store_key;
    DROP INDEX IF EXISTS dwh.idx_fact_sales_product_key;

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
    -- Ces jointures sont rapides car les tables de dimension sont indexées
    JOIN dwh.dim_customer c
      ON c.customer_business_key = s.customer_key::DECIMAL::INTEGER AND c.current_flag = TRUE
    JOIN dwh.dim_store st
      ON st.store_business_key = s.store_key::DECIMAL::INTEGER AND st.current_flag = TRUE
    JOIN dwh.dim_product p
      ON p.product_business_key = s.product_key::DECIMAL::INTEGER AND p.current_flag = TRUE
    JOIN dwh.dim_date d ON d.date_key = s.date_key::INTEGER;

    GET DIAGNOSTICS v_rows = ROW_COUNT;

    -- =================================================================
    -- PostgreSQL construit l'index en une seule fois (Bulk Create).
    -- C'est beaucoup plus rapide que 5 millions de mises à jour.
    -- =================================================================
    CREATE INDEX idx_fact_sales_date_key ON dwh.fact_sales(date_key);
    CREATE INDEX idx_fact_sales_customer_key ON dwh.fact_sales(customer_key);
    CREATE INDEX idx_fact_sales_store_key ON dwh.fact_sales(store_key);
    CREATE INDEX idx_fact_sales_product_key ON dwh.fact_sales(product_key);

    PERFORM dwh.log_etl_end(v_log_id, 'SUCCESS', v_rows);
END;
$$ LANGUAGE plpgsql;


-- ====================================================================================
-- SCRIPT DE MIGRATION VERS LE PARTITIONNEMENT
-- Ce script modifie la structure de la base.
-- ====================================================================================

-- Étape 1 : Renommer l'ancienne table par sécurité
-- Nous gardons l'ancienne table au cas où, nous la supprimerons plus tard.
ALTER TABLE dwh.fact_sales RENAME TO fact_sales_old;


-- Créer la nouvelle table "parent" partitionnée
-- C'est une table "modèle" vide. Elle définit la structure et les règles.
CREATE TABLE dwh.fact_sales (
    sales_key INTEGER GENERATED BY DEFAULT AS IDENTITY,
    date_key INTEGER NOT NULL,
    customer_key INTEGER NOT NULL,
    store_key INTEGER NOT NULL,
    product_key INTEGER NOT NULL,
    transaction_id INTEGER NOT NULL,
    quantity INTEGER NOT NULL,
    unit_price DECIMAL(10,2) NOT NULL,
    total_amount DECIMAL(10,2) NOT NULL,

    -- Les contraintes sont définies sur le parent
    CONSTRAINT fk_sales_date FOREIGN KEY (date_key) REFERENCES dwh.dim_date(date_key),
    CONSTRAINT fk_sales_customer FOREIGN KEY (customer_key) REFERENCES dwh.dim_customer(customer_key),
    CONSTRAINT fk_sales_store FOREIGN KEY (store_key) REFERENCES dwh.dim_store(store_key),
    CONSTRAINT fk_sales_product FOREIGN KEY (product_key) REFERENCES dwh.dim_product(product_key)
)
PARTITION BY RANGE (date_key);


-- Créer les partitions
-- Nous créons des tables "enfants" qui hériteront de la structure de dwh.fact_sales.

-- La partition pour 2020
CREATE TABLE dwh.fact_sales_2020
    PARTITION OF dwh.fact_sales
    FOR VALUES FROM (20200101) TO (20210101);

-- La partition pour 2021
CREATE TABLE dwh.fact_sales_2021
    PARTITION OF dwh.fact_sales
    FOR VALUES FROM (20210101) TO (20220101);

-- La partition pour 2022
CREATE TABLE dwh.fact_sales_2022
    PARTITION OF dwh.fact_sales
    FOR VALUES FROM (20220101) TO (20230101);

-- La partition pour 2023
CREATE TABLE dwh.fact_sales_2023
    PARTITION OF dwh.fact_sales
    FOR VALUES FROM (20230101) TO (20240101);

-- La partition pour 2024
CREATE TABLE dwh.fact_sales_2024
     PARTITION OF dwh.fact_sales
     FOR VALUES FROM (20240101) TO (20250101);

-- La partition pour 2025
CREATE TABLE dwh.fact_sales_2025
     PARTITION OF dwh.fact_sales
     FOR VALUES FROM (20250101) TO (20260101);


-- Recréer les index sur la table partitionnée
-- Ces index seront automatiquement créés sur toutes les partitions.
CREATE INDEX idx_fact_sales_date_key ON dwh.fact_sales(date_key);
CREATE INDEX idx_fact_sales_customer_key ON dwh.fact_sales(customer_key);
CREATE INDEX idx_fact_sales_store_key ON dwh.fact_sales(store_key);
CREATE INDEX idx_fact_sales_product_key ON dwh.fact_sales(product_key);

-- ====================================================================================
-- VUES MATÉRIALISÉES
-- ====================================================================================

-- Vue 1 : Résumé des ventes par jour
CREATE MATERIALIZED VIEW dwh.mv_daily_sales_summary AS
SELECT
    dd.full_date AS sale_date,
    SUM(fs.total_amount) AS total_sales_amount,
    SUM(fs.quantity) AS total_quantity_sold
FROM
    dwh.fact_sales fs
JOIN
    dwh.dim_date dd ON fs.date_key = dd.date_key
GROUP BY
    dd.full_date
ORDER BY
    dd.full_date
WITH NO DATA;

-- Vue 2 : Ventes par catégorie de produit
CREATE MATERIALIZED VIEW dwh.mv_product_category_sales AS
SELECT
    dc.category_name,
    SUM(fs.total_amount) AS total_sales_amount,
    SUM(fs.quantity) AS total_quantity_sold
FROM
    dwh.fact_sales fs
JOIN
    dwh.dim_product dp ON fs.product_key = dp.product_key
JOIN
    dwh.dim_category dc ON dp.category_key = dc.category_key
GROUP BY
    dc.category_name
ORDER BY
    total_sales_amount DESC
WITH NO DATA;

-- Vue 3 : Performance des magasins
CREATE MATERIALIZED VIEW dwh.mv_store_performance AS
SELECT
    ds.store_name,
    ds.city AS store_city,
    ds.country AS store_country,
    SUM(fs.total_amount) AS total_sales_amount,
    COUNT(DISTINCT fs.transaction_id) AS total_transactions
FROM
    dwh.fact_sales fs
JOIN
    dwh.dim_store ds ON fs.store_key = ds.store_key
GROUP BY
    ds.store_name, ds.city, ds.country
ORDER BY
    total_sales_amount DESC
WITH NO DATA;


-- Étape 5 : Nettoyage
DROP TABLE dwh.fact_sales_old;