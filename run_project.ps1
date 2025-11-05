# ==============================================================================
# Script d'exécution complet pour le projet Data Warehouse RetailChain
#
# Ce script automatise les étapes suivantes :
#   1. Installation des dépendances Python.
#   2. Génération des données de test (CSV) via le script Python.
#   3. Exécution des scripts SQL pour configurer la base de données, les tables et les vues.
#   4. Lancement de la fonction ETL principale pour peupler le DWH.
#   5. Rafraîchissement des vues matérialisées.
#   6. Exécution des tests sur les data marts pour vérifier l'intégrité.
#
# USAGE:
#   Ouvrez une console PowerShell, naviguez jusqu'au répertoire du projet et exécutez :
#   .\run_project.ps1
# ==============================================================================

# === Configuration ===

# Stoppe le script en cas d'erreur
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# --- Fonctions utilitaires pour l'affichage ---
function Write-Step { param($message) Write-Host "`n[ÉTAPE] $message" -ForegroundColor Yellow }
function Write-Success { param($message) Write-Host "[SUCCÈS] $message" -ForegroundColor Green }
function Write-Error { param($message) Write-Host "[ERREUR] $message" -ForegroundColor Red }
function Write-Info { param($message) Write-Host "  $message" }
function Write-Warning { param($message) Write-Host "[ATTENTION] $message" -ForegroundColor Yellow }

# === Saisie des informations de connexion ===
Write-Step "Configuration de la connexion à la base de données"

$DbUser = Read-Host -Prompt "  Entrez le nom d'utilisateur PostgreSQL"
$DbName = Read-Host -Prompt "  Entrez le nom de la base de données PostgreSQL"
$DbPassword = Read-Host -Prompt "  Entrez le mot de passe PostgreSQL" -AsSecureString

# Conversion du mot de passe pour psql
$env:PGPASSWORD = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto([System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($DbPassword))

# === Début du processus ===

# Enveloppe tout dans un bloc try/catch/finally pour une exécution sécurisée
try {
    # 1. Installation des dépendances et génération des données
    Write-Step "Génération des données de test avec Python"
    Write-Info "Installation des dépendances depuis requirements.txt..."
    pip install -r .\requirements.txt
    Write-Success "Dépendances Python installées."

    Write-Info "Exécution du script fake_data_generation.py..."
    python .\python\fake_data_generation.py
    Write-Success "Données de test CSV générées."

    # 2. Exécution des scripts SQL
    Write-Step "Exécution des scripts SQL (01 à 06)"

    $sqlFiles = @(
        "sql/01_setup.sql",
        "sql/02_create_tables.sql",
        "sql/03_sample_data.sql",
        "sql/04_etl_functions.sql",
        "sql/05_optimizations.sql",
        "sql/06_analytics.sql"
    )

    foreach ($file in $sqlFiles) {
        Write-Info "Exécution de $file..."
        psql -h "127.0.0.1" -U $DbUser -d $DbName -f $file
        Write-Success "$file exécuté."
    }

    # 3. Exécution de l'ETL principal
    Write-Step "Exécution de la fonction ETL principale (dwh.run_nightly_etl)"
    Write-Warning "Le processus ETL peut prendre un certain temps en fonction du volume de données générées."
    psql -h "127.0.0.1" -U $DbUser -d $DbName -c "SELECT dwh.run_nightly_etl();"
    Write-Success "ETL principal terminé."

    # 4. Maintenance (Appel de la fonction de maintenance SQL)
    Write-Step "Maintenance : Exécution de la fonction dwh.run_maintenance()"
    psql -h "127.0.0.1" -U $DbUser -d $DbName -c "SELECT dwh.run_maintenance();"
    Write-Success "Maintenance terminée."

    # 5. Exécution des tests finaux
    Write-Step "Exécution des tests sur les data marts (07_test_data_marts.sql)"
    psql -h "127.0.0.1" -U $DbUser -d $DbName -f "sql/07_test_data_marts.sql"
    Write-Success "Tests des data marts terminés. Vérifiez la sortie pour les résultats."

    Write-Host "`n" # Espace final
    Write-Success "Le script s'est terminé avec succès !"
    Write-Info "Le script se fermera dans 10 secondes..."
    Start-Sleep -Seconds 10

} catch {
    Write-Error "Une erreur est survenue lors de l'exécution du script."
    Write-Error $_.Exception.Message
} finally {
    # Nettoie le mot de passe de l'environnement
    Remove-Item Env:\PGPASSWORD
    Write-Info "Nettoyage de la session terminé."
}