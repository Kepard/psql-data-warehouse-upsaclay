# Guide d'Utilisation du Data Warehouse RetailChain

Ce document fournit un guide pas à pas pour l'installation, la configuration et l'exécution du projet de data warehouse.

---

### Prérequis

Avant de commencer, assurez-vous que les logiciels suivants sont installés sur votre machine :

*   **PostgreSQL** : Version 16 ou supérieure. Le projet s'appuie sur des fonctionnalités avancées comme le partitionnement déclaratif.
*   **Python** : Version 3.8 ou supérieure, avec `pip` disponible pour l'installation des paquets.
*   **Git** : Pour cloner le projet depuis le dépôt.

### Étape 1: Configuration de la Base de Données

1.  **Démarrer le service PostgreSQL** : Assurez-vous que votre serveur PostgreSQL est actif.

2.  **Créer la base de données** : Utilisez `psql` ou un outil graphique (DBeaver, pgAdmin) pour créer une base de données vide. Le nom recommandé est `projetdw`.
    ```sql
    CREATE DATABASE projetdw;
    ```

3.  **Créer un utilisateur (ou en utiliser un)** : Vous aurez besoin d'un utilisateur avec les droits de création de schémas et de tables sur la base de données `projetdw`. Pour les tests locaux, l'utilisateur par défaut `postgres` est souvent suffisant.

### Étape 2: Configuration du Projet

1.  **Cloner le Dépôt** : Ouvrez un terminal et clonez le projet à l'emplacement de votre choix.
    ```sh
    git clone <URL_DU_PROJET>
    cd <NOM_DU_DOSSIER_PROJET>
    ```

2.  **Installer les Dépendances Python** : Le projet utilise un script Python pour générer des données de test. Installez les bibliothèques requises.
    ```sh
    pip install -r requirements.txt
    ```

### Étape 3: Personnalisation Manuelle (Étape Cruciale)

Avant de pouvoir exécuter le projet, deux modifications manuelles sont **obligatoires**.

1.  **Mettre à jour les Chemins Absolus pour le Chargement des Données**

    Le script `sql/04_etl_functions.sql` contient des commandes `COPY` qui chargent les données depuis les fichiers CSV. Ces commandes utilisent des chemins de fichiers absolus qui doivent correspondre à l'emplacement du projet sur **votre** machine.

    *   Ouvrez le fichier `sql/04_etl_functions.sql`.
    *   Localisez le bloc de commandes `COPY` au début du fichier.
    *   Pour chaque ligne, remplacez le chemin d'accès par le chemin complet où se trouve votre projet.

    **Exemple de modification :**

    *Si votre projet est situé dans `C:\Users\VotreNom\Documents\ProjetDW`*, la ligne :
    ```sql
    -- Ligne originale
    COPY staging.dim_date FROM 'H:\saclay\M1\Data Warehouse I\GORELOV_Bogdan_ProjetDW/dim_date.csv' WITH (FORMAT CSV, HEADER TRUE);
    ```
    ...doit devenir :
    ```sql
    -- Ligne modifiée
    COPY staging.dim_date FROM 'C:/Users/VotreNom/Documents/ProjetDW/dim_date.csv' WITH (FORMAT CSV, HEADER TRUE);
    ```
    > **Note :** Utilisez des slashes (`/`) comme séparateurs de chemin, même sur Windows, car PostgreSQL les interprète correctement.

2.  **Ajuster la Volumétrie des Données (Optionnel)**

    Si vous souhaitez tester le système avec une charge de données différente, vous pouvez ajuster les paramètres de génération dans le script `python/fake_data_generation.py`.

    Ouvrez le fichier et modifiez les valeurs des constantes suivantes :
    ```python
    # --- CONFIGURATION PRINCIPALE ---
    NUM_CUSTOMERS = 20_000
    NUM_STORES = 100
    NUM_EMPLOYEES_PER_STORE = 50
    NUM_PRODUCTS = 3_000
    NUM_TRANSACTIONS = 100_000
    NUM_SUPPLIERS = 300
    ```

### Étape 4: Exécution du Projet

#### Option A: Exécution Automatisée avec le Script PowerShell (Recommandée)

Le moyen le plus simple et le plus fiable de lancer le projet est d'utiliser le script `run_project.ps1`.

1.  Ouvrez une console **PowerShell** (et non un terminal `cmd` classique).
2.  Naviguez jusqu'au répertoire racine de votre projet.
3.  Exécutez la commande suivante :
    ```powershell
    .\run_project.ps1
    ```
4.  Le script vous guidera en vous demandant votre nom d'utilisateur, nom de base de données et mot de passe PostgreSQL.
5.  Le script se chargera ensuite d'exécuter toutes les étapes dans le bon ordre : génération des données, exécution des scripts SQL, lancement de l'ETL, maintenance des vues et exécution des tests.

#### Option B: Exécution Manuelle (pour le débogage)

Si vous souhaitez contrôler chaque étape, vous pouvez exécuter les commandes manuellement dans l'ordre suivant.

1.  **Générer les données CSV** :
    ```sh
    python .\python\fake_data_generation.py
    ```

2.  **Exécuter les scripts SQL de configuration** (remplacez `<user>` et `<dbname>` par vos informations) :
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/01_setup.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/02_create_tables.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/03_sample_data.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/04_etl_functions.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/05_optimizations.sql
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/06_analytics.sql
    ```

3.  **Lancer la fonction ETL principale** :
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -c "SELECT dwh.run_nightly_etl();"
    ```

4.  **Lancer la fonction de maintenance** (pour rafraîchir les vues matérialisées) :
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -c "SELECT dwh.run_maintenance();"
    ```

5.  **Exécuter les tests de validation** :
    ```sh
    psql -h 127.0.0.1 -U <user> -d <dbname> -f sql/07_test_data_marts.sql
    ```
    Les résultats des tests s'afficheront directement dans la console.
