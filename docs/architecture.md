# Architecture du Data Warehouse RetailChain

Ce document décrit l'architecture globale du data warehouse, les différentes couches qui le composent et le flux de données à travers le système.

---

L'architecture de ce projet est entièrement contenue au sein d'une instance **PostgreSQL 16+**. Elle est structurée en trois schémas logiques distincts, chacun ayant un rôle précis, conformément aux meilleures pratiques du data warehousing.

```
+------------------------------------------------------------------------------------+
|                                  SOURCES DE DONNÉES                                  |
|                                                                                    |
|   +-----------------+      +-----------------+      +-----------------+             |
|   |   dim_date.csv  |      | dim_customer.csv|      |   fact_sales.csv|  ... (etc.) |
|   +-----------------+      +-----------------+      +-----------------+             |
+--------------------------------|-----------------|------------------------------------+
                                 |                 |
                                 |  (psql COPY)    | (Chargement initial)
                                 |                 |
                                 v                 v
+------------------------------------------------------------------------------------+
| COUCHE 1 : STAGING AREA        | Schema: `staging`                                  |
|                                |                                                    |
|   - Rôle : Zone de transit pour les données brutes.                                |
|   - Structure : Tables miroirs des CSV, toutes les colonnes en type `TEXT`.        |
|   - Caractéristiques : Volatile, non indexée, vidée avant chaque ETL.              |
|                                                                                    |
|   +-----------------+      +----------------------+      +--------------------+    |
|   | staging.dim_date|      | staging.dim_customer |      | staging.fact_sales |    |
|   +-----------------+      +----------------------+      +--------------------+    |
+--------------------------------|-----------------|------------------------------------+
                                 |                 |
                                 | (PL/pgSQL ETL)  | (Nettoyage, Transformation, SCD2)
                                 |                 |
                                 v                 v
+------------------------------------------------------------------------------------+
| COUCHE 2 : DATA WAREHOUSE      | Schema: `dwh`                                      |
|                                |                                                    |
|   - Rôle : Source de vérité unique, données historiques et consolidées.            |
|   - Structure : Modèle en étoile, tables de dimension et table de faits.           |
|   - Caractéristiques : Intègre, historisée (SCD Type 2), partitionnée, indexée.    |
|                                                                                    |
|   +-----------------+      +----------------+      +--------------------------+    |
|   | dwh.dim_customer| <--> | dwh.fact_sales | <--> |      dwh.dim_product     |    |
|   +-----------------+      +----------------+      +--------------------------+    |
+--------------------------------|-----------------|------------------------------------+
                                 |                 |
                                 | (Vues / Vues Mat.) | (Agrégation, Simplification)
                                 |                 |
                                 v                 v
+------------------------------------------------------------------------------------+
| COUCHE 3 : DATA MARTS          | Schema: `marts`                                    |
|                                |                                                    |
|   - Rôle : Couche de présentation optimisée pour l'analyse et le reporting.        |
|   - Structure : Vues et Vues Matérialisées.                                        |
|   - Caractéristiques : Dénormalisée, orientée métier, performante.                 |
|                                                                                    |
|   +--------------------------+      +-----------------------------+                |
|   | marts.monthly_sales_growth |      | marts.customer_rfm_segments | ... (etc.)     |
|   +--------------------------+      +-----------------------------+                |
+------------------------------------------------------------------------------------+
```

### Couche 1 : Staging Area (Schema `staging`)

La **Staging Area** est le point d'entrée des données dans le data warehouse. Son unique rôle est de recevoir les données brutes telles qu'elles proviennent des fichiers plats (CSV).

*   **Objectif** : Isoler le data warehouse des sources externes et permettre les transformations sans affecter la couche `dwh` de production.
*   **Conception** : Pour chaque fichier CSV, une table correspondante est créée dans le schéma `staging`. La caractéristique la plus importante de cette couche est que **toutes les colonnes sont de type `TEXT`**. Ce choix de conception est délibéré et crucial : il garantit que l'opération de chargement (`COPY`) neéchouera jamais à cause d'un type de données incorrect (ex: une date mal formatée, un nombre avec des caractères non numériques). La gestion des erreurs de type et le nettoyage sont ainsi reportés à l'étape de transformation (ETL), où nous avons un contrôle plus fin.
*   **Cycle de vie** : Les tables de staging sont entièrement vidées (`TRUNCATE`) avant chaque exécution du pipeline ETL, assurant qu'aucun doublon ou donnée obsolète n'est traité.

### Couche 2 : Data Warehouse (Schema `dwh`)

C'est le cœur du système, la **source de vérité unique** de l'entreprise. Les données y sont nettoyées, transformées, conformées et stockées pour une analyse à long terme.

*   **Objectif** : Fournir une vue intégrée et historique de toutes les données métier.
*   **Conception** : Le schéma est un **modèle en étoile** classique :
    *   Une **table de faits centrale** (`dwh.fact_sales`) qui contient les mesures quantitatives de l'activité de vente (quantité, prix unitaire, montant total).
    *   Plusieurs **tables de dimension** qui entourent la table de faits et fournissent le contexte descriptif (`qui`, `quoi`, `où`, `quand`). Exemples : `dwh.dim_customer`, `dwh.dim_product`, `dwh.dim_store`, `dwh.dim_date`.
*   **Caractéristiques Notables** :
    *   **Intégrité des Données** : Les types de données sont stricts (INTEGER, DECIMAL, DATE, etc.) et des contraintes de clé étrangère assurent la cohérence référentielle entre la table de faits et les dimensions.
    *   **Historisation (SCD Type 2)** : Les dimensions les plus importantes implémentent le SCD Type 2 pour conserver un historique complet des changements.
    *   **Performance** : La table `dwh.fact_sales` est partitionnée par date, et des index sont stratégiquement placés sur les clés de jointure pour optimiser les performances.

### Couche 3 : Data Marts (Schema `marts`)

La couche **Data Marts** est la couche de présentation, directement exposée aux utilisateurs finaux et aux outils de BI. Elle est conçue pour la simplicité d'utilisation et la performance des requêtes analytiques.

*   **Objectif** : Fournir des ensembles de données pré-calculés, agrégés et orientés métier pour répondre à des questions analytiques spécifiques de manière rapide et efficace.
*   **Conception** : Cette couche ne contient pas de tables, mais uniquement des **vues** et des **vues matérialisées** construites à partir des données du schéma `dwh`.
    *   **Vues (`VIEW`)** : Simplifient des requêtes complexes en masquant les jointures. Elles sont utiles pour des analyses ad-hoc où les données doivent être les plus fraîches possible. Ex: `marts.monthly_sales_growth`.
    *   **Vues Matérialisées (`MATERIALIZED VIEW`)** : Stockent physiquement le résultat d'une requête. Elles sont utilisées pour des agrégations lourdes qui sont consultées fréquemment (ex: dans un tableau de bord). Elles offrent des performances exceptionnelles mais doivent être rafraîchies périodiquement. Ex: `marts.mv_daily_sales_summary`.

### Flux de Données (Data Flow)

Le flux de données est orchestré par la fonction `dwh.run_nightly_etl()` et se déroule comme suit :

1.  **Chargement (Load)** : Les fichiers CSV sont chargés dans les tables du schéma `staging` via la commande `COPY`.
2.  **Transformation et Intégration (ETL)** : Les fonctions PL/pgSQL lisent les données de `staging`, appliquent des logiques de nettoyage (ex: `safe_parse_date`), de transformation (ex: `INITCAP`), et chargent les données dans les tables de dimension et de faits du schéma `dwh`, en gérant la logique SCD Type 2.
3.  **Maintenance et Présentation** : Une fois l'ETL terminé, la fonction `dwh.run_maintenance()` est appelée pour rafraîchir les vues matérialisées dans le schéma `marts`, assurant que la couche de présentation reflète les dernières données chargées.
