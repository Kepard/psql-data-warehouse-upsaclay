-- 08_test_insertion_deletion.sql

-- Ce fichier contient des instructions SQL pour tester les opérations d'insertion et de mise à jour SCD Type 2 sur les tables DWH.
-- Il est conçu pour être idempotent, ce qui signifie qu'il peut être exécuté plusieurs fois sans nettoyage manuel.

-- ====================================================================================
-- 0. Nettoyage initial et configuration pour l'idempotence
-- ====================================================================================

-- Nettoyer dwh.etl_log
TRUNCATE TABLE dwh.etl_log;

-- Nettoyer les tables de staging
TRUNCATE TABLE staging.dim_customer;
TRUNCATE TABLE staging.dim_product;
TRUNCATE TABLE staging.dim_location;
TRUNCATE TABLE staging.dim_supplier;
TRUNCATE TABLE staging.dim_category;
TRUNCATE TABLE staging.dim_store;
TRUNCATE TABLE staging.dim_employee;

-- Nettoyer les données de test DWH (important pour l'idempotence)
-- Doit être dans le bon ordre pour respecter les contraintes de clé étrangère.

-- Rompre la dépendance circulaire entre dim_store et dim_employee
UPDATE dwh.dim_store SET director_key = NULL WHERE store_business_key IN (400000);
UPDATE dwh.dim_employee SET manager_key = NULL WHERE employee_business_key IN (300000);

-- Supprimer d'abord des tables enfants
DELETE FROM dwh.dim_product WHERE product_business_key IN (200000);
DELETE FROM dwh.dim_customer WHERE customer_business_key IN (100000);
DELETE FROM dwh.dim_employee WHERE employee_business_key IN (300000);
DELETE FROM dwh.dim_store WHERE store_business_key IN (400000);
DELETE FROM dwh.dim_supplier WHERE supplier_business_key IN (9999);
DELETE FROM dwh.dim_category WHERE category_business_key IN (9999);
DELETE FROM dwh.dim_location WHERE location_business_key IN (9999);


-- Insérer des données factices de base pour les dépendances de clé étrangère

INSERT INTO staging.dim_location (location_business_key, country, region, postal_code, city, address, creation_date_key)
VALUES ('9999', 'TestCountry', 'TestRegion', '12345', 'TestCity', 'TestAddress', '2023-01-01');
SELECT dwh.etl_dim_location();

INSERT INTO staging.dim_supplier (supplier_business_key, supplier_type, company_name, contact_name, contact_title, location_business_key, home_page, credit_rating, contract_start_date_key, contract_end_date_key)
VALUES ('9999', 'TestType', 'TestCompany', 'TestContact', 'TestTitle', '9999', 'http://test.com', 'A', '2023-01-01', NULL);
SELECT dwh.etl_dim_supplier();

INSERT INTO staging.dim_category (category_business_key, parent_category_key, category_name, description)
VALUES ('9999', NULL, 'TestCategory', 'Description for TestCategory');
SELECT dwh.etl_dim_category();

-- Insérer un magasin factice pour l'employé
INSERT INTO staging.dim_store (store_business_key, store_name, city, country, location_business_key, store_area_m2, phone, email, director_key, store_type, status, franchise_flag, warehouse_flag, loyalty_points_program, opening_date_key, closing_date_key)
VALUES ('400000', 'Test Store', 'TestCity', 'TestCountry', '9999', '1000', '1112223333', 'store@test.com', NULL, 'Retail', 'Open', 'FALSE', 'FALSE', 'TRUE', '2020-01-01', NULL);
SELECT dwh.etl_dim_store();

-- Insérer un employé factice pour le directeur de magasin
INSERT INTO staging.dim_employee (employee_business_key, job_title, manager_key, first_name, last_name, store_key, salary, phone, email, gender, hire_date_key, termination_date_key, date_of_birth_key)
VALUES ('300000', 'Director', NULL, 'Store', 'Director', '400000', '50000', '9998887777', 'director@test.com', 'M', '2019-01-01', NULL, '1980-01-01');
SELECT dwh.etl_dim_employee();
SELECT dwh.update_store_director_key(); -- Mettre à jour la clé du directeur après le chargement de l'employé


-- ====================================================================================
-- 1. Test d'insertion d'un nouveau client (SCD Type 2)
-- ====================================================================================

TRUNCATE TABLE staging.dim_customer; -- Nettoyer la zone de staging pour ce cas de test
INSERT INTO staging.dim_customer (
    customer_business_key, first_name, last_name, country, location_business_key, phone, email,
    date_of_birth_key, gender, last_purchase_date_key, loyalty_program, loyalty_points,
    signup_date_key, last_interaction_date_key, income_level
)
VALUES (
    '100000', 'John', 'Doe', 'France', '9999', '0123456789', 'john.doe@example.com',
    '1990-01-01', 'M', '2024-01-01', 'TRUE', '100', '2023-01-01', '2024-01-01', 'Medium'
);

SELECT dwh.etl_dim_customer();

SELECT 'Nouveau client inséré :' AS test_case, customer_business_key, first_name, last_name, email, loyalty_points, current_flag, effective_start_date, effective_end_date
FROM dwh.dim_customer
WHERE customer_business_key = 100000
ORDER BY effective_start_date DESC;


-- ====================================================================================
-- 2. Test de mise à jour client (SCD Type 2) - Changement d'e-mail et de points de fidélité
-- ====================================================================================

TRUNCATE TABLE staging.dim_customer; -- Nettoyer la zone de staging pour la mise à jour
INSERT INTO staging.dim_customer (
    customer_business_key, first_name, last_name, country, location_business_key, phone, email,
    date_of_birth_key, gender, last_purchase_date_key, loyalty_program, loyalty_points,
    signup_date_key, last_interaction_date_key, income_level
)
VALUES (
    '100000', 'John', 'Doe', 'France', '9999', '0123456789', 'john.doe.new@example.com', -- E-mail modifié
    '1990-01-01', 'M', '2024-01-01', 'TRUE', '150', '2023-01-01', '2024-01-01', 'Medium' -- Points de fidélité modifiés
);

SELECT dwh.etl_dim_customer();

SELECT 'Client après mise à jour (SCD Type 2) :' AS test_case, customer_business_key, first_name, last_name, email, loyalty_points, current_flag, effective_start_date, effective_end_date
FROM dwh.dim_customer
WHERE customer_business_key = 100000
ORDER BY effective_start_date DESC;


-- ====================================================================================
-- 3. Test client sans changement (vérification d'idempotence)
--    L'exécution de l'ETL à nouveau avec les mêmes données ne devrait pas créer de nouveaux enregistrements.
-- ====================================================================================

TRUNCATE TABLE staging.dim_customer; -- Nettoyer la zone de staging pour ce cas de test
INSERT INTO staging.dim_customer (
    customer_business_key, first_name, last_name, country, location_business_key, phone, email,
    date_of_birth_key, gender, last_purchase_date_key, loyalty_program, loyalty_points,
    signup_date_key, last_interaction_date_key, income_level
)
VALUES (
    '100000', 'John', 'Doe', 'France', '9999', '0123456789', 'john.doe.new@example.com',
    '1990-01-01', 'M', '2024-01-01', 'TRUE', '150', '2023-01-01', '2024-01-01', 'Medium'
);

SELECT dwh.etl_dim_customer();

SELECT 'Client après ETL sans changement :' AS test_case, customer_business_key, first_name, last_name, email, loyalty_points, current_flag, effective_start_date, effective_end_date
FROM dwh.dim_customer
WHERE customer_business_key = 100000
ORDER BY effective_start_date DESC;


-- ====================================================================================
-- 4. Test d'insertion d'un nouveau produit (SCD Type 2)
-- ====================================================================================

TRUNCATE TABLE staging.dim_product;
INSERT INTO staging.dim_product (
    product_business_key, product_name, category, subcategory, category_business_key,
    brand_name, package_size, weight, supplier_business_key, quantity_per_unit,
    unit_price, units_in_stock, units_on_order, reorder_level, discontinued, restricted, launch_date_key
)
VALUES (
    '200000', 'Test Product A', 'TestCategory', 'TestSubcategory', '9999',
    'TestBrand', '1kg', '1.0', '9999', '1',
    '10.00', '100', '10', '5', 'FALSE', 'FALSE', '2024-01-01'
);

SELECT dwh.etl_dim_product();

SELECT 'Nouveau produit inséré :' AS test_case, product_business_key, product_name, unit_price, current_flag, effective_start_date, effective_end_date
FROM dwh.dim_product
WHERE product_business_key = 200000
ORDER BY effective_start_date DESC;


-- ====================================================================================
-- 5. Test de mise à jour produit (SCD Type 2) - Changement de prix unitaire
-- ====================================================================================

TRUNCATE TABLE staging.dim_product; -- Nettoyer la zone de staging pour la mise à jour
INSERT INTO staging.dim_product (
    product_business_key, product_name, category, subcategory, category_business_key,
    brand_name, package_size, weight, supplier_business_key, quantity_per_unit,
    unit_price, units_in_stock, units_on_order, reorder_level, discontinued, restricted, launch_date_key
)
VALUES (
    '200000', 'Test Product A', 'TestCategory', 'TestSubcategory', '9999',
    'TestBrand', '1kg', '1.0', '9999', '1',
    '12.50', '100', '10', '5', 'FALSE', 'FALSE', '2024-01-01' -- Prix unitaire modifié
);

SELECT dwh.etl_dim_product();

SELECT 'Produit après mise à jour (SCD Type 2) :' AS test_case, product_business_key, product_name, unit_price, current_flag, effective_start_date, effective_end_date
FROM dwh.dim_product
WHERE product_business_key = 200000
ORDER BY effective_start_date DESC;


-- ====================================================================================
-- 6. Test de suppression physique (table de staging) - Démonstratif, pas une pratique DWH
-- ====================================================================================

TRUNCATE TABLE staging.dim_customer;
INSERT INTO staging.dim_customer (customer_business_key, first_name, last_name, email, date_of_birth_key, signup_date_key)
VALUES ('999999', 'Temp', 'Customer', 'temp@example.com', '1980-01-01', '2020-01-01');

SELECT 'Avant la suppression physique de la zone de staging :' AS test_case, COUNT(*) FROM staging.dim_customer WHERE customer_business_key = '999999';

DELETE FROM staging.dim_customer WHERE customer_business_key = '999999';

SELECT 'Après la suppression physique de la zone de staging :' AS test_case, COUNT(*) FROM staging.dim_customer WHERE customer_business_key = '999999';
