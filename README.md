# Projet Data Warehouse pour RetailChain

Ce document fournit une vue d'ensemble et un guide d'installation pour le projet de data warehouse de l'entreprise fictive "RetailChain".

---

## Table des Matières
* [Version Française](#version-française)
  * [Description du Projet](#description-du-projet)
  * [Fonctionnalités Clés](#fonctionnalités-clés)
  * [Architecture](#architecture)
  * [Guide d'Installation et d'Utilisation](#guide-dinstallation-et-dutilisation)
  * [Structure des Fichiers](#structure-des-fichiers)
* [English Version](#english-version)
  * [Project Description](#project-description)
  * [Key Features](#key-features)
  * [Architecture](#architecture-1)
  * [Installation and Usage Guide](#installation-and-usage-guide)
  * [File Structure](#file-structure)

---

## Version Française

### Description du Projet

Ce projet a pour objectif de concevoir, implémenter et documenter un data warehouse pour "RetailChain", une chaîne de vente au détail européenne fictive. Le but est de fournir à l'entreprise les outils nécessaires pour analyser ses performances commerciales, suivre les ventes à travers diverses dimensions (temps, géographie, produit), identifier les tendances et comparer la performance des magasins.

Le projet utilise la méthodologie Kimball pour construire un modèle en étoile robuste et performant.

### Fonctionnalités Clés

*   **Modèle en Étoile** : Un modèle de données classique avec une table de faits centrale (`fact_sales`) et des dimensions dénormalisées (`dim_customer`, `dim_product`, etc.).
*   **Gestion de l'Historique (SCD Type 2)** : Les dimensions clés comme les clients, produits et magasins suivent l'évolution des données dans le temps en conservant les anciens enregistrements. Chaque enregistrement possède des dates de validité (`effective_start_date`, `effective_end_date`) et un indicateur `current_flag`.
*   **Pipeline ETL Complet** : Un processus ETL (Extract, Transform, Load) robuste écrit en PL/pgSQL charge les données depuis une zone de staging, les nettoie, les transforme et les insère dans le data warehouse.
*   **Partitionnement de Table** : La table de faits `fact_sales` est partitionnée par date pour améliorer drastiquement les performances des requêtes temporelles.
*   **Optimisations Avancées** : Utilisation d'index stratégiques et de vues matérialisées pour accélérer les requêtes analytiques courantes.
*   **Automatisation** : Un script PowerShell (`run_project.ps1`) permet d'automatiser entièrement le processus, de la génération des données à l'exécution des tests.

### Architecture

Le projet est implémenté entièrement dans **PostgreSQL (version 16+)** et suit une architecture à trois couches :

1.  **Schema `staging`** : Une zone de transit où les données brutes des fichiers CSV sont initialement chargées. Tous les types de données sont en `TEXT` pour gérer les incohérences avant le nettoyage.
2.  **Schema `dwh`** : Le data warehouse principal. Il contient les données nettoyées, intégrées et structurées dans le modèle en étoile. C'est ici que la logique SCD Type 2 est appliquée.
3.  **Schema `marts`** : La couche de présentation. Elle contient des vues et des vues matérialisées pré-agrégées, optimisées pour des analyses métier spécifiques et des rapports.

### Guide d'Installation et d'Utilisation

Suivez ces étapes pour configurer et lancer le projet.

#### Prérequis

*   **PostgreSQL** : Version 16 ou supérieure.
*   **Python** : Version 3.8 ou supérieure.
*   **Git** (ou télécharger le projet manuellement).

#### Étape 1: Configuration de la Base de Données

1.  Assurez-vous que votre service PostgreSQL est en cours d'exécution.
2.  Créez une nouvelle base de données. Par exemple, via `psql` ou un outil graphique comme DBeaver :
    ```sql
    CREATE DATABASE projetdw;
    ```
3.  Créez un utilisateur (ou utilisez un utilisateur existant comme `postgres`) et assurez-vous qu'il dispose des droits nécessaires sur cette base de données.

#### Étape 2: Configuration du Projet

1.  Clonez le dépôt GitHub :
    ```sh
    git clone <URL_DU_PROJET>
    cd <NOM_DU_DOSSIER_PROJET>
    ```
2.  Installez les dépendances Python nécessaires :
    ```sh
    pip install -r requirements.txt
    ```

#### Étape 3: Personnalisation (Important)

Avant de lancer le projet, deux ajustements manuels sont nécessaires :

1.  **Ajuster la Génération de Données (Optionnel)**
    Si vous souhaitez générer plus ou moins de données, modifiez les constantes au début du fichier `python/fake_data_generation.py` :
    ```python
    # --- CONFIGURATION PRINCIPALE ---
    NUM_CUSTOMERS = 20_000
    NUM_STORES = 100
    NUM_EMPLOYEES_PER_STORE = 50
    NUM_PRODUCTS = 3_000
    NUM_TRANSACTIONS = 100_000
    NUM_SUPPLIERS = 300
    ```

2.  **Mettre à jour les Chemins des Fichiers CSV**
    Le script `sql/04_etl_functions.sql` charge les données depuis les fichiers CSV en utilisant des chemins absolus. Vous **devez** remplacer ces chemins par le chemin absolu de votre projet sur votre machine.

    Ouvrez `sql/04_etl_functions.sql` et modifiez les lignes `COPY` :
    ```sql
    -- REMPLACEZ LES CHEMINS PAR LES CHEMINS ABSOLUS SUR VOTRE SYSTÈME
    COPY staging.dim_date FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_date.csv' WITH (FORMAT CSV, HEADER TRUE);
    COPY staging.dim_location FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_location.csv' WITH (FORMAT CSV, HEADER TRUE);
    -- ... et ainsi de suite pour tous les autres fichiers COPY.
    ```

#### Étape 4: Exécution

##### Option A: Exécution Automatisée (Recommandée)

Le script `run_project.ps1` gère tout le processus pour vous. Ouvrez une console **PowerShell** et exécutez :

```powershell
.\run_project.ps1
```

Le script vous demandera vos identifiants de base de données et exécutera toutes les étapes dans le bon ordre.

##### Option B: Exécution Manuelle

Si vous préférez exécuter chaque étape manuellement :

1.  **Générer les données** :
    ```sh
    python .\python\fake_data_generation.py
    ```
2.  **Exécuter les scripts SQL** (dans l'ordre) :
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/01_setup.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/02_create_tables.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/03_sample_data.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/04_etl_functions.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/05_optimizations.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/06_analytics.sql
    ```
3.  **Lancer l'ETL** :
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -c "SELECT dwh.run_nightly_etl();"
    ```
4.  **Lancer la maintenance** (rafraîchir les vues) :
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -c "SELECT dwh.run_maintenance();"
    ```
5.  **Vérifier les tests** :
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/07_test_data_marts.sql
    ```

### Structure des Fichiers

```
/
├── python/
│   └── fake_data_generation.py  # Génère les données CSV de test
├── sql/
│   ├── 01_setup.sql             # Crée les schémas
│   ├── 02_create_tables.sql     # Crée toutes les tables (staging, dwh)
│   ├── 03_sample_data.sql     # (Optionnel) Insère des données d'exemple
│   ├── 04_etl_functions.sql     # Charge les CSV et définit les fonctions ETL
│   ├── 05_optimizations.sql     # Crée les index, partitions et vues matérialisées
│   ├── 06_analytics.sql         # Crée les vues analytiques du data mart
│   └── 07_test_data_marts.sql   # Scripts de test pour les vues
├── docs/                        # Documentation du projet
├── run_project.ps1              # Script d'automatisation
└── README.md                    # Ce fichier
```

---

## English Version

### Project Description

This project aims to design, implement, and document a data warehouse for "RetailChain," a fictional European retail company. The goal is to provide the company with the necessary tools to analyze its business performance, track sales across various dimensions (time, geography, product), identify trends, and compare store performance.

The project uses the Kimball methodology to build a robust and efficient star schema.

### Key Features

*   **Star Schema**: A classic data model with a central fact table (`fact_sales`) and denormalized dimensions (`dim_customer`, `dim_product`, etc.).
*   **History Management (SCD Type 2)**: Key dimensions like customers, products, and stores track data changes over time by preserving old records. Each record has validity dates (`effective_start_date`, `effective_end_date`) and a `current_flag` indicator.
*   **Complete ETL Pipeline**: A robust ETL (Extract, Transform, Load) process written in PL/pgSQL loads data from a staging area, cleans it, transforms it, and inserts it into the data warehouse.
*   **Table Partitioning**: The `fact_sales` table is partitioned by date to drastically improve the performance of time-based queries.
*   **Advanced Optimizations**: Use of strategic indexes and materialized views to speed up common analytical queries.
*   **Automation**: A PowerShell script (`run_project.ps1`) fully automates the process, from data generation to test execution.

### Architecture

The project is implemented entirely in **PostgreSQL (version 16+)** and follows a three-layer architecture:

1.  **`staging` Schema**: A transit area where raw data from CSV files is initially loaded. All data types are `TEXT` to handle inconsistencies before cleaning.
2.  **`dwh` Schema**: The main data warehouse. It contains the cleaned, integrated, and structured data in the star schema. This is where the SCD Type 2 logic is applied.
3.  **`marts` Schema**: The presentation layer. It contains pre-aggregated views and materialized views, optimized for specific business analyses and reports.

### Installation and Usage Guide

Follow these steps to set up and run the project.

#### Prerequisites

*   **PostgreSQL**: Version 16 or higher.
*   **Python**: Version 3.8 or higher.
*   **Git** (or download the project manually).

#### Step 1: Database Setup

1.  Ensure your PostgreSQL service is running.
2.  Create a new database. For example, via `psql` or a GUI tool like DBeaver:
    ```sql
    CREATE DATABASE projetdw;
    ```
3.  Create a user (or use an existing one like `postgres`) and ensure it has the necessary privileges on this database.

#### Step 2: Project Configuration

1.  Clone the GitHub repository:
    ```sh
    git clone <PROJECT_URL>
    cd <PROJECT_FOLDER_NAME>
    ```
2.  Install the required Python dependencies:
    ```sh
    pip install -r requirements.txt
    ```

#### Step 3: Customization (Important)

Before running the project, two manual adjustments are necessary:

1.  **Tune Data Generation (Optional)**
    If you want to generate more or less data, modify the constants at the beginning of the `python/fake_data_generation.py` file:
    ```python
    # --- MAIN CONFIGURATION ---
    NUM_CUSTOMERS = 20_000
    NUM_STORES = 100
    NUM_EMPLOYEES_PER_STORE = 50
    NUM_PRODUCTS = 3_000
    NUM_TRANSACTIONS = 100_000
    NUM_SUPPLIERS = 300
    ```

2.  **Update CSV File Paths**
    The `sql/04_etl_functions.sql` script loads data from CSV files using absolute paths. You **must** replace these paths with the absolute path of your project on your machine.

    Open `sql/04_etl_functions.sql` and modify the `COPY` lines:
    ```sql
    -- REPLACE THE PATHS WITH THE ABSOLUTE PATHS ON YOUR SYSTEM
    COPY staging.dim_date FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_date.csv' WITH (FORMAT CSV, HEADER TRUE);
    COPY staging.dim_location FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_location.csv' WITH (FORMAT CSV, HEADER TRUE);
    -- ... and so on for all other COPY files.
    ```

#### Step 4: Execution

##### Option A: Automated Execution (Recommended)

The `run_project.ps1` script handles the entire process for you. Open a **PowerShell** console and run:

```powershell
.\run_project.ps1
```

The script will prompt you for your database credentials and execute all steps in the correct order.

##### Option B: Manual Execution

If you prefer to run each step manually:

1.  **Generate Data**:
    ```sh
    python .\python\fake_data_generation.py
    ```
2.  **Run SQL Scripts** (in order):
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/01_setup.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/02_create_tables.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/03_sample_data.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/04_etl_functions.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/05_optimizations.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/06_analytics.sql
    ```
3.  **Run the ETL**:
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -c "SELECT dwh.run_nightly_etl();"
    ```
4.  **Run Maintenance** (refresh views):
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -c "SELECT dwh.run_maintenance();"
    ```
5.  **Check Tests**:
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/07_test_data_marts.sql
    ```

### File Structure

```
/
├── python/
│   └── fake_data_generation.py  # Generates test CSV data
├── sql/
│   ├── 01_setup.sql             # Creates schemas
│   ├── 02_create_tables.sql     # Creates all tables (staging, dwh)
│   ├── 03_sample_data.sql     # (Optional) Inserts sample data
│   ├── 04_etl_functions.sql     # Loads CSVs and defines ETL functions
│   ├── 05_optimizations.sql     # Creates indexes, partitions, and materialized views
│   ├── 06_analytics.sql         # Creates the data mart analytical views
│   └── 07_test_data_marts.sql   # Test scripts for the views
├── docs/                        # Project documentation
├── run_project.ps1              # Automation script
└── README.md                    # This file
```
