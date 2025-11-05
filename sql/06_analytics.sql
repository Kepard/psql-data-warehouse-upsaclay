-- ====================================================================================
-- 06_analytics.sql
-- Ce script crée des requêtes analytiques pour répondre aux besoins métier.
-- ====================================================================================

-- ====================================================================================
-- Croissance Mensuelle des Ventes (CTE + Window Function)
-- ====================================================================================

CREATE OR REPLACE VIEW marts.monthly_sales_growth AS
WITH monthly_sales AS (
    -- Étape 1 : Agréger le total des ventes par mois.
    SELECT
        -- DATE_TRUNC 'coupe' la date au début du mois (ex: 2023-06-15 -> 2023-06-01)
        DATE_TRUNC('month', d.full_date) AS sales_month,
        SUM(f.total_amount) AS total_sales
    FROM dwh.fact_sales f
    JOIN dwh.dim_date d ON f.date_key = d.date_key
    GROUP BY
        sales_month
),
sales_with_lag AS (
    -- Étape 2 : Utiliser LAG() pour obtenir le chiffre d'affaires du mois précédent.
    SELECT
        sales_month,
        total_sales,
        -- LAG(col, 1) récupère la valeur de 'total_sales' de la ligne précédente (1)
        -- en ordonnant par mois.
        LAG(total_sales, 1) OVER (ORDER BY sales_month) AS previous_month_sales
    FROM monthly_sales
)
-- Étape 3 : Calculer le pourcentage de croissance.
SELECT
    TO_CHAR(sales_month, 'YYYY-MM') AS month_year,
    total_sales,
    previous_month_sales,
    -- Formule : (Actuel - Précédent) / Précédent * 100
    (total_sales - previous_month_sales) / previous_month_sales * 100 AS growth_percentage
FROM sales_with_lag
ORDER BY
    sales_month;



-- ====================================================================================
-- Top 3 Produits par Magasin (Window Function)
-- ====================================================================================

CREATE OR REPLACE VIEW marts.top_3_products_per_store AS
WITH product_sales AS (
    -- Étape 1 : Agréger les ventes par magasin et par produit.
    SELECT
        s.store_name,
        p.product_name,
        SUM(f.total_amount) AS total_product_sales
    FROM dwh.fact_sales f
    JOIN dwh.dim_store s ON f.store_key = s.store_key
    JOIN dwh.dim_product p ON f.product_key = p.product_key
    WHERE
        s.current_flag = TRUE
        AND p.current_flag = TRUE
    GROUP BY
        s.store_name,
        p.product_name
),
ranked_sales AS (
    -- Étape 2 : Classer les produits dans chaque magasin.
    SELECT
        store_name,
        product_name,
        total_product_sales,
        -- Numérote chaque produit de 1 à N, en recommençant pour chaque 'store_name'
        ROW_NUMBER() OVER (
            PARTITION BY store_name
            ORDER BY total_product_sales DESC
        ) AS rank_in_store
    FROM product_sales
)
-- Étape 3 : Filtrer pour ne garder que le top 3.
SELECT
    store_name,
    product_name,
    total_product_sales,
    rank_in_store
FROM ranked_sales
WHERE
    rank_in_store <= 3
ORDER BY
    store_name,
    rank_in_store;


-- ====================================================================================
-- Top Employé par Pays (CTE + Window Function)
-- ====================================================================================

CREATE OR REPLACE VIEW marts.top_employee_per_country AS
WITH employee_sales AS (
    -- Étape 1 : Agréger les ventes par employé et pays.
    SELECT
        e.first_name,
        e.last_name,
        s.country,
        SUM(f.total_amount) AS total_sales
    FROM dwh.fact_sales f
    JOIN dwh.dim_transaction dt ON f.transaction_id = dt.transaction_key
    JOIN dwh.dim_employee e ON dt.employee_key = e.employee_key
    JOIN dwh.dim_store s ON e.store_key = s.store_key
    WHERE
        e.current_flag = TRUE
        AND s.current_flag = TRUE
    GROUP BY
        e.first_name, e.last_name, s.country
),
ranked_employees AS (
    -- Étape 2 : Classer les employés dans chaque pays.
    SELECT
        first_name,
        last_name,
        country,
        total_sales,
        RANK() OVER (
            PARTITION BY country
            ORDER BY total_sales DESC
        ) AS rank_in_country
    FROM employee_sales
)
-- Étape 3 : Filtrer pour ne garder que le N°1.
SELECT
    country,
    first_name,
    last_name,
    total_sales
FROM ranked_employees
WHERE
    rank_in_country = 1
ORDER BY
    country;


-- ====================================================================================
-- Analyse RFM des Clients
-- ====================================================================================
--   - Récence : Quand ont-ils acheté la dernière fois ?
--   - Fréquence : À quelle fréquence achètent-ils ?
--   - Montant : Combien dépensent-ils ?
--   Un client (R=5, F=5, M=5) est votre meilleur client.
--   Un client (R=1, F=1, M=1) est un client perdu.
--
CREATE OR REPLACE VIEW marts.customer_rfm_segments AS
WITH
-- Nous avons besoin de la date la plus récente dans notre DWH pour calculer la "Récence"
latest_date AS (
    SELECT MAX(full_date) AS max_date FROM dwh.dim_date
),
-- Étape 1 : Calculer le R, F, et M brut pour chaque client.
rfm_base AS (
    SELECT
        c.customer_key,
        c.first_name,
        c.email,
        (SELECT max_date FROM latest_date) - MAX(d.full_date) AS recency_days,
        COUNT(DISTINCT f.transaction_id) AS frequency_count,
        SUM(f.total_amount) AS monetary_value
    FROM dwh.fact_sales f
    JOIN dwh.dim_customer c ON f.customer_key = c.customer_key
    JOIN dwh.dim_date d ON f.date_key = d.date_key
    WHERE c.current_flag = TRUE
    GROUP BY c.customer_key, c.first_name, c.email
),
-- Étape 2 : Classer R, F, M en 5 groupes (quintiles).
rfm_scores AS (
    SELECT
        customer_key,
        first_name,
        email,
        recency_days,
        frequency_count,
        monetary_value,
        NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,
        NTILE(5) OVER (ORDER BY frequency_count ASC) AS f_score,
        NTILE(5) OVER (ORDER BY monetary_value ASC) AS m_score
    FROM rfm_base
)
-- Étape 3 : Concaténer les scores pour créer les segments.
SELECT
    first_name,
    email,
    recency_days,
    frequency_count,
    monetary_value,
    r_score,
    f_score,
    m_score,
    -- Concaténer les scores pour créer un segment (ex: '555' = Meilleur Client)
    r_score::TEXT || f_score::TEXT || m_score::TEXT AS rfm_segment
FROM rfm_scores
ORDER BY
    r_score DESC,
    f_score DESC,
    m_score DESC;



-- ====================================================================================
-- Analyse de Saisonnalité par Catégorie
-- ====================================================================================

CREATE OR REPLACE VIEW marts.sales_by_product_season AS
WITH category_sales AS (
    -- Étape 1 : Joindre les faits jusqu'à la catégorie PARENTE.
    SELECT
        parent_cat.category_name AS parent_category,
        d.season,
        f.total_amount
    FROM dwh.fact_sales f
    JOIN dwh.dim_date d ON f.date_key = d.date_key
    JOIN dwh.dim_product p ON f.product_key = p.product_key
    JOIN dwh.dim_category sub_cat ON p.category_key = sub_cat.category_key
    -- Double jointure pour remonter à la catégorie parente (ex: 'Électronique')
    JOIN dwh.dim_category parent_cat ON sub_cat.parent_category_key = parent_cat.category_key
    WHERE
        p.current_flag = TRUE
)
-- Étape 2 : Agréger les ventes et calculer le % du total par saison.
SELECT
    parent_category,
    season,
    SUM(total_amount) AS total_sales,
    -- (Ventes de cette cat/saison) / (Total des ventes de TOUTES les saisons pour cette cat)
    SUM(total_amount) / SUM(SUM(total_amount)) OVER (PARTITION BY parent_category) * 100 AS pct_of_category_total
FROM category_sales
GROUP BY
    parent_category,
    season
ORDER BY
    parent_category,
    total_sales DESC;


-- ====================================================================================
-- Analyse de Cohorte de Rétention
-- ====================================================================================
--   Voir combien de clients inscrits en Janvier sont revenus
--   acheter en Février (Mois 1), en Mars (Mois 2), etc.
--   C'est la métrique N°1 pour mesurer la "fidélité" (stickiness) d'un business.
--
CREATE OR REPLACE VIEW marts.monthly_retention_cohort AS
WITH
-- Étape 1 : Définir la cohorte de chaque client (leur mois d'inscription).
cohorts AS (
    SELECT
        customer_key,
        DATE_TRUNC('month', signup_date) AS cohort_month
    FROM dwh.dim_customer
    WHERE current_flag = TRUE
),
-- Étape 2 : Obtenir la taille de chaque cohorte (combien de clients inscrits ce mois-là).
cohort_size AS (
    SELECT
        cohort_month,
        COUNT(DISTINCT customer_key) AS total_users
    FROM cohorts
    GROUP BY cohort_month
),
-- Étape 3 : Trouver l'activité de chaque client (tous les mois où ils ont acheté).
user_activity AS (
    SELECT
        DISTINCT f.customer_key,
        DATE_TRUNC('month', d.full_date) AS activity_month
    FROM dwh.fact_sales f
    JOIN dwh.dim_date d ON f.date_key = d.date_key
),
-- Étape 4 : Calculer l'index du mois d'activité (Mois 0, Mois 1, etc.)
--          par rapport au mois d'inscription de la cohorte.
activity_with_index AS (
    SELECT
        act.customer_key,
        c.cohort_month,
        -- Calcul complexe pour obtenir le nombre de mois depuis l'inscription.
        (EXTRACT(YEAR FROM act.activity_month) - EXTRACT(YEAR FROM c.cohort_month)) * 12 +
        (EXTRACT(MONTH FROM act.activity_month) - EXTRACT(MONTH FROM c.cohort_month)) AS month_index
    FROM user_activity act
    JOIN cohorts c ON act.customer_key = c.customer_key
),
-- Étape 5 : Compter combien d'utilisateurs de chaque cohorte étaient actifs
--          à chaque "index de mois" (Mois 0, 1, 2...).
retained_users AS (
    SELECT
        cohort_month,
        month_index,
        COUNT(DISTINCT customer_key) AS retained_count
    FROM activity_with_index
    GROUP BY cohort_month, month_index
)
-- Étape 6 : Assembler le tout et calculer le pourcentage de rétention.
SELECT
    TO_CHAR(r.cohort_month, 'YYYY-MM') AS cohort,
    s.total_users,
    r.month_index,
    r.retained_count,
    (r.retained_count::DECIMAL / s.total_users) * 100 AS retention_percentage
FROM retained_users r
JOIN cohort_size s ON r.cohort_month = s.cohort_month
ORDER BY
    cohort,
    month_index;

