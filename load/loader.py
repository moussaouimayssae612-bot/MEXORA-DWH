# =============================================================
#  load/loader.py
#  Phase LOAD : charge les données dans PostgreSQL (ou CSV en mode démo)
# =============================================================
#
#  Deux stratégies :
#    - Dimensions  → REPLACE (vider la table et recharger)
#    - Faits       → APPEND  (ajouter sans supprimer)
#
# =============================================================

import logging
import pandas as pd
from pathlib import Path

logger = logging.getLogger("mexora_etl")


def get_engine(db_url: str):
    """
    Crée la connexion SQLAlchemy vers PostgreSQL.
    Lève une erreur claire si la connexion échoue.
    """
    try:
        from sqlalchemy import create_engine, text
        engine = create_engine(db_url, pool_pre_ping=True)
        # Test rapide
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        logger.info("[LOAD] Connexion PostgreSQL établie avec succès")
        return engine
    except Exception as e:
        logger.error(f"[LOAD] Impossible de se connecter à PostgreSQL : {e}")
        logger.error("[LOAD] Vérifie DB_CONFIG dans config/settings.py")
        raise


def charger_dimension(
    df         : pd.DataFrame,
    table_name : str,
    engine,
    schema     : str = "dwh_mexora",
) -> None:
    """
    Charge une table de dimension dans PostgreSQL.
    Stratégie REPLACE : vide la table et recharge tout.
    (Correct pour les dimensions qui changent peu)
    """
    try:
        df.to_sql(
            name      = table_name,
            con       = engine,
            schema    = schema,
            if_exists = "replace",   # vide + recharge
            index     = False,
            method    = "multi",
            chunksize = 1000,
        )
        logger.info(f"[LOAD] {schema}.{table_name} → {len(df):,} lignes chargées")
    except Exception as e:
        logger.error(f"[LOAD] Erreur lors du chargement de {table_name} : {e}")
        raise


def charger_faits(
    df         : pd.DataFrame,
    engine,
    schema     : str = "dwh_mexora",
    table_name : str = "fait_ventes",
) -> None:
    """
    Charge la table de faits dans PostgreSQL.
    Stratégie REPLACE pour la démo (en production : UPSERT).
    Chargement par blocs de 5000 lignes pour les grandes tables.
    """
    try:
        total = 0
        chunk_size = 5000

        for i in range(0, len(df), chunk_size):
            chunk = df.iloc[i : i + chunk_size]
            mode  = "replace" if i == 0 else "append"
            chunk.to_sql(
                name      = table_name,
                con       = engine,
                schema    = schema,
                if_exists = mode,
                index     = False,
                method    = "multi",
            )
            total += len(chunk)
            logger.debug(f"[LOAD] Chunk {i // chunk_size + 1} → {total:,} lignes insérées")

        logger.info(f"[LOAD] {schema}.{table_name} → {total:,} lignes chargées")
    except Exception as e:
        logger.error(f"[LOAD] Erreur lors du chargement de fait_ventes : {e}")
        raise


def charger_vers_csv(
    dimensions : dict,
    faits      : pd.DataFrame,
    output_dir,
) -> None:
    """
    Mode DÉMO sans PostgreSQL.
    Sauvegarde toutes les tables dans des fichiers CSV.
    Utile pour tester le pipeline sans base de données.
    """
    output_dir = Path(output_dir)
    output_dir.mkdir(exist_ok=True)

    for nom, df in dimensions.items():
        chemin = output_dir / f"{nom}.csv"
        df.to_csv(chemin, index=False, encoding="utf-8")
        logger.info(f"[LOAD-CSV] {nom} → {chemin.name} ({len(df):,} lignes)")

    chemin_faits = output_dir / "fait_ventes.csv"
    faits.to_csv(chemin_faits, index=False, encoding="utf-8")
    logger.info(f"[LOAD-CSV] fait_ventes → {chemin_faits.name} ({len(faits):,} lignes)")
    logger.info(f"[LOAD-CSV] Toutes les tables sauvegardées dans : {output_dir}/")
