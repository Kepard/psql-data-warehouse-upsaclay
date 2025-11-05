# Choix Techniques du Data Warehouse RetailChain

Ce document détaille et justifie les choix techniques, méthodologiques et d'implémentation effectués pour la construction du data warehouse de RetailChain.

---

### 1. Système de Gestion de Base de Données (SGBD)

*   **Choix : PostgreSQL (Version 16+)**

*   **Justification :**
    *   **Contrainte du Projet :** L'utilisation de PostgreSQL était une exigence fondamentale de l'énoncé du projet.
    *   **Puissance et Extensibilité :** PostgreSQL est un SGBD open-source extrêmement robuste, réputé pour sa conformité au standard SQL et ses fonctionnalités avancées, ce qui le rend particulièrement adapté aux applications de data warehousing.
    *   **Fonctionnalités Clés :** Nous avons tiré parti de plusieurs fonctionnalités natives de PostgreSQL qui sont cruciales pour ce projet :
        *   **Langage Procédural `PL/pgSQL` :** A permis de développer l'intégralité du pipeline ETL au sein même de la base de données, garantissant des performances optimales en évitant les transferts de données coûteux entre la base et une application externe.
        *   **Partitionnement de Table :** Essentiel pour la gestion de la volumétrie de la table de faits, comme détaillé dans la section des optimisations.
        *   **Vues Matérialisées :** Utilisées pour pré-calculer des agrégats complexes et améliorer les temps de réponse pour les requêtes analytiques récurrentes.
        *   **Indexation Avancée :** La possibilité de créer des index filtrés (`WHERE current_flag = TRUE`) a été un élément clé pour implémenter la stratégie SCD Type 2 de manière performante et intègre.

### 2. Méthodologie de Modélisation

*   **Choix : Méthodologie Kimball, Modèle en Étoile (Star Schema)**

*   **Justification :**
    *   **Orientation Métier :** La méthodologie Kimball est centrée sur les processus métier (ici, les ventes). Elle vise à créer des modèles de données simples et compréhensibles pour les analystes. Le modèle en étoile qui en résulte est intuitif, avec une table de faits centrale (`fact_sales`) entourée de ses dimensions descriptives (`dim_customer`, `dim_product`, etc.).
    *   **Performance des Requêtes :** Le modèle en étoile est dénormalisé par nature. Cette redondance de données est un choix délibéré qui permet de réduire drastiquement le nombre de jointures nécessaires pour une requête analytique. Comparé à un modèle en flocon (snowflake schema), qui normalise les dimensions, le modèle en étoile offre des temps de réponse bien meilleurs pour la majorité des requêtes d'agrégation, ce qui est un objectif principal du projet.
    *   **Simplicité pour les Outils BI :** Les outils de Business Intelligence (comme Tableau, Power BI, etc.) sont optimisés pour interpréter et interroger des modèles en étoile.

### 3. Implémentation du Pipeline ETL

*   **Choix : `PL/pgSQL` pour l'ensemble des transformations et du chargement.**

*   **Justification :**
    *   **Performance et Localité des Données :** En réalisant l'ETL directement dans le SGBD, nous éliminons les latences réseau et les goulots d'étranglement liés à l'extraction de données vers un outil externe (comme Python/Pandas pour la transformation) puis leur rechargement. Toutes les opérations se font au plus près des données.
    *   **Robustesse et Transactionnalité :** L'ensemble du processus ETL est encapsulé dans des fonctions et des transactions PostgreSQL. La fonction principale `dwh.run_nightly_etl()` intègre un bloc `EXCEPTION` qui garantit qu'en cas d'échec d'une étape, l'ensemble du processus peut être stoppé proprement, et l'erreur est consignée dans la table `dwh.etl_log`. Cela assure la cohérence et l'intégrité du data warehouse.
    *   **Maintenance Simplifiée :** Tout le code logique de l'entrepôt de données est centralisé dans la base de données sous forme de fonctions SQL, ce qui simplifie la maintenance et le déploiement.

### 4. Gestion de l'Historique des Données (SCD)

*   **Choix : Slowly Changing Dimension (SCD) de Type 2**

*   **Justification :**
    *   **Exigence Analytique :** L'un des objectifs du projet est de pouvoir analyser les performances dans le temps. Si un client déménage ou si le prix d'un produit change, il est crucial de savoir quelle était la valeur de l'attribut au moment de la transaction. Le SCD Type 1 (simple écrasement) aurait entraîné une perte de cette information historique.
    *   **Implémentation Technique :** Le SCD Type 2 a été implémenté sur les dimensions clés (`dim_customer`, `dim_product`, `dim_store`, etc.) en utilisant trois colonnes de métadonnées :
        1.  `effective_start_date` : La date à laquelle la version de l'enregistrement devient active.
        2.  `effective_end_date` : La date à laquelle la version de l'enregistrement devient obsolète.
        3.  `current_flag` : Un booléen (`TRUE`/`FALSE`) pour identifier rapidement et de manière performante l'enregistrement actuellement valide.
    *   **Contrainte d'Intégrité :** Pour garantir qu'il ne puisse y avoir qu'un seul enregistrement actif pour chaque clé métier, une **contrainte d'unicité partielle (filtered unique index)** a été mise en place. C'est une solution élégante et performante qui délègue le contrôle de cette règle métier à la base de données :
        ```sql
        CREATE UNIQUE INDEX uq_customer_bk_current
        ON dwh.dim_customer (customer_business_key)
        WHERE current_flag = TRUE;
        ```

### 5. Stratégie d'Optimisation des Performances

Plusieurs techniques ont été combinées pour assurer des performances optimales, tant pour l'ETL que pour les requêtes analytiques.

*   **Choix 1 : Partitionnement de la Table de Faits**
    *   **Justification :** La table `dwh.fact_sales` est la plus volumineuse. En la partitionnant par intervalle de dates (`PARTITION BY RANGE (date_key)`), nous permettons à PostgreSQL d'utiliser une technique appelée **"Partition Pruning"**. Lorsqu'une requête contient un filtre sur la date (par exemple, `WHERE date_key BETWEEN 20240101 AND 20240331`), l'optimiseur de requêtes est capable d'ignorer complètement les partitions qui ne sont pas concernées (ex: `fact_sales_2020`, `fact_sales_2021`, etc.), ce qui réduit massivement la quantité de données à scanner.

*   **Choix 2 : Stratégie d'Indexation Ciblée**
    *   **Justification :** Les index ont été créés avec des objectifs précis :
        1.  **Index sur les Clés Métier des Dimensions :** Des index sont placés sur les colonnes `*_business_key` des tables de dimension (ex: `dwh.dim_customer(customer_business_key)`). Ces index sont cruciaux pour accélérer les jointures lors de l'ETL, lorsque nous lions les données de la table de staging aux dimensions existantes.
        2.  **Index sur les Clés Étrangères de la Table de Faits :** Des index sont placés sur toutes les colonnes `*_key` de `dwh.fact_sales`. Ces index sont fondamentaux pour accélérer les jointures lors des requêtes analytiques, qui impliquent quasi systématiquement une jointure entre la table de faits et une ou plusieurs dimensions.

*   **Choix 3 : Vues Matérialisées**
    *   **Justification :** Certaines agrégations (ex: ventes totales par jour, ventes par catégorie) sont fréquemment demandées par les analystes. Plutôt que de les recalculer à chaque fois, nous les pré-calculons et les stockons physiquement dans des vues matérialisées. Une fonction `dwh.run_maintenance()` est chargée de rafraîchir ces vues après chaque exécution de l'ETL pour garantir que les données restent à jour, offrant ainsi des temps de réponse quasi instantanés pour les tableaux de bord.
