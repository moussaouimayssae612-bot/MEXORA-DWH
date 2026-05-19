-- =============================================================
--  sql/requetes_analytiques.sql
--  Les 5 requêtes analytiques obligatoires du projet
--  (répondent aux 5 questions du dashboard)
-- =============================================================


-- =============================================================
-- QUESTION 1 : Quelle région génère le plus de CA ?
--              Évolution mensuelle sur 12 mois avec comparaison N-1
-- =============================================================

-- Version simple : CA par région
SELECT
    r.region_admin,
    r.zone_geo,
    SUM(f.montant_ttc)          AS ca_total_ttc,
    COUNT(DISTINCT f.id_client) AS nb_clients,
    SUM(f.quantite_vendue)      AS volume_total
FROM      dwh_mexora.fait_ventes f
JOIN      dwh_mexora.dim_region  r ON f.id_region = r.id_region
JOIN      dwh_mexora.dim_temps   t ON f.id_date   = t.id_date
WHERE     f.statut_commande = 'livré'
  AND     t.annee = EXTRACT(YEAR FROM CURRENT_DATE)
GROUP BY  r.region_admin, r.zone_geo
ORDER BY  ca_total_ttc DESC;


-- Version avancée : évolution mensuelle avec comparaison N / N-1
SELECT
    t.annee,
    t.mois,
    t.libelle_mois,
    r.region_admin,
    SUM(f.montant_ttc) AS ca_ttc,
    LAG(SUM(f.montant_ttc)) OVER (
        PARTITION BY r.region_admin, t.mois
        ORDER BY t.annee
    )                  AS ca_ttc_annee_precedente,
    ROUND(
        (SUM(f.montant_ttc) - LAG(SUM(f.montant_ttc)) OVER (
            PARTITION BY r.region_admin, t.mois ORDER BY t.annee
        )) * 100.0
        / NULLIF(LAG(SUM(f.montant_ttc)) OVER (
            PARTITION BY r.region_admin, t.mois ORDER BY t.annee
        ), 0),
    2)                 AS evolution_pct
FROM      dwh_mexora.fait_ventes f
JOIN      dwh_mexora.dim_temps   t ON f.id_date   = t.id_date
JOIN      dwh_mexora.dim_region  r ON f.id_region = r.id_region
WHERE     f.statut_commande = 'livré'
GROUP BY  t.annee, t.mois, t.libelle_mois, r.region_admin
ORDER BY  r.region_admin, t.annee, t.mois;


-- =============================================================
-- QUESTION 2 : Top 10 produits les plus vendus à Tanger
--              par trimestre
-- =============================================================
SELECT
    t.annee,
    t.trimestre,
    p.nom_produit,
    p.categorie,
    p.marque,
    SUM(f.quantite_vendue) AS qte_vendue,
    SUM(f.montant_ttc)     AS ca_total,
    RANK() OVER (
        PARTITION BY t.annee, t.trimestre
        ORDER BY SUM(f.montant_ttc) DESC
    )                      AS rang
FROM      dwh_mexora.fait_ventes f
JOIN      dwh_mexora.dim_temps   t ON f.id_date    = t.id_date
JOIN      dwh_mexora.dim_produit p ON f.id_produit = p.id_produit_sk
JOIN      dwh_mexora.dim_region  r ON f.id_region  = r.id_region
WHERE     f.statut_commande = 'livré'
  AND     r.ville = 'Tanger'
GROUP BY  t.annee, t.trimestre, p.nom_produit, p.categorie, p.marque
HAVING    RANK() OVER (
              PARTITION BY t.annee, t.trimestre
              ORDER BY SUM(f.montant_ttc) DESC
          ) <= 10
ORDER BY  t.annee, t.trimestre, rang;


-- Version simplifiée sans HAVING sur window function :
SELECT * FROM (
    SELECT
        t.annee,
        t.trimestre,
        p.nom_produit,
        p.categorie,
        SUM(f.quantite_vendue) AS qte_vendue,
        SUM(f.montant_ttc)     AS ca_total,
        RANK() OVER (
            PARTITION BY t.annee, t.trimestre
            ORDER BY SUM(f.montant_ttc) DESC
        ) AS rang
    FROM      dwh_mexora.fait_ventes f
    JOIN      dwh_mexora.dim_temps   t ON f.id_date    = t.id_date
    JOIN      dwh_mexora.dim_produit p ON f.id_produit = p.id_produit_sk
    JOIN      dwh_mexora.dim_region  r ON f.id_region  = r.id_region
    WHERE     f.statut_commande = 'livré'
      AND     r.ville = 'Tanger'
    GROUP BY  t.annee, t.trimestre, p.nom_produit, p.categorie
) ranked
WHERE rang <= 10
ORDER BY annee, trimestre, rang;


-- =============================================================
-- QUESTION 3 : Quel segment client génère le panier moyen
--              le plus élevé ? Répartition des revenus.
-- =============================================================
SELECT
    c.segment_client,
    COUNT(DISTINCT f.id_client)         AS nb_clients,
    COUNT(DISTINCT f.id_vente)          AS nb_commandes,
    ROUND(SUM(f.montant_ttc), 2)        AS ca_total,
    ROUND(AVG(f.montant_ttc), 2)        AS panier_moyen,
    ROUND(SUM(f.montant_ttc) * 100.0
        / SUM(SUM(f.montant_ttc)) OVER (), 2) AS part_ca_pct
FROM      dwh_mexora.fait_ventes f
JOIN      dwh_mexora.dim_client  c ON f.id_client = c.id_client_sk
WHERE     f.statut_commande = 'livré'
GROUP BY  c.segment_client
ORDER BY  panier_moyen DESC;


-- =============================================================
-- QUESTION 4 : Taux de retour par catégorie de produit
--              Alerte si taux > 5%
-- =============================================================
SELECT
    p.categorie,
    COUNT(*) FILTER (WHERE f.statut_commande = 'livré')    AS nb_livrees,
    COUNT(*) FILTER (WHERE f.statut_commande = 'retourné') AS nb_retournees,
    ROUND(
        COUNT(*) FILTER (WHERE f.statut_commande = 'retourné') * 100.0
        / NULLIF(COUNT(*) FILTER (WHERE f.statut_commande IN ('livré','retourné')), 0),
    2)                                                     AS taux_retour_pct,
    CASE
        WHEN COUNT(*) FILTER (WHERE f.statut_commande = 'retourné') * 100.0
             / NULLIF(COUNT(*) FILTER (WHERE f.statut_commande IN ('livré','retourné')), 0) > 5
        THEN 'ALERTE ROUGE'
        WHEN COUNT(*) FILTER (WHERE f.statut_commande = 'retourné') * 100.0
             / NULLIF(COUNT(*) FILTER (WHERE f.statut_commande IN ('livré','retourné')), 0) > 3
        THEN 'ATTENTION ORANGE'
        ELSE 'OK VERT'
    END AS niveau_alerte
FROM      dwh_mexora.fait_ventes f
JOIN      dwh_mexora.dim_produit p ON f.id_produit = p.id_produit_sk
WHERE     f.statut_commande IN ('livré','retourné')
GROUP BY  p.categorie
ORDER BY  taux_retour_pct DESC;


-- =============================================================
-- QUESTION 5 : Effet Ramadan sur les ventes d'alimentation
--              Comparaison pendant vs hors Ramadan
-- =============================================================

-- CA moyen journalier Alimentation : Ramadan vs hors Ramadan
SELECT
    t.annee,
    t.periode_ramadan,
    CASE WHEN t.periode_ramadan THEN 'Ramadan' ELSE 'Hors Ramadan' END AS periode,
    COUNT(DISTINCT t.id_date)           AS nb_jours,
    SUM(f.montant_ttc)                  AS ca_total,
    ROUND(SUM(f.montant_ttc)
        / NULLIF(COUNT(DISTINCT t.id_date), 0), 2) AS ca_moyen_journalier,
    SUM(f.quantite_vendue)              AS volume_total
FROM      dwh_mexora.fait_ventes f
JOIN      dwh_mexora.dim_temps   t ON f.id_date    = t.id_date
JOIN      dwh_mexora.dim_produit p ON f.id_produit = p.id_produit_sk
WHERE     f.statut_commande = 'livré'
  AND     p.categorie       = 'Alimentation'
  AND     t.annee           IN (2022, 2023, 2024)
GROUP BY  t.annee, t.periode_ramadan
ORDER BY  t.annee, t.periode_ramadan;


-- Indice de sur/sous-performance Ramadan
-- (indice > 1 = Ramadan surperforme la moyenne)
WITH stats AS (
    SELECT
        t.annee,
        t.periode_ramadan,
        SUM(f.montant_ttc) / NULLIF(COUNT(DISTINCT t.id_date), 0) AS ca_jour_moyen
    FROM      dwh_mexora.fait_ventes f
    JOIN      dwh_mexora.dim_temps   t ON f.id_date    = t.id_date
    JOIN      dwh_mexora.dim_produit p ON f.id_produit = p.id_produit_sk
    WHERE     f.statut_commande = 'livré'
      AND     p.categorie = 'Alimentation'
    GROUP BY  t.annee, t.periode_ramadan
),
moyenne_annuelle AS (
    SELECT annee, AVG(ca_jour_moyen) AS ca_moyen_global
    FROM stats
    GROUP BY annee
)
SELECT
    s.annee,
    CASE WHEN s.periode_ramadan THEN 'Ramadan' ELSE 'Hors Ramadan' END AS periode,
    ROUND(s.ca_jour_moyen, 2)                   AS ca_journalier,
    ROUND(m.ca_moyen_global, 2)                 AS ca_journalier_moyen,
    ROUND(s.ca_jour_moyen / NULLIF(m.ca_moyen_global, 0), 3) AS indice_performance
FROM      stats s
JOIN      moyenne_annuelle m ON s.annee = m.annee
ORDER BY  s.annee, s.periode_ramadan;


-- =============================================================
-- BONUS : Meilleurs clients de Tanger ce trimestre
-- =============================================================
SELECT
    c.nom_complet,
    c.segment_client,
    COUNT(DISTINCT f.id_vente)  AS nb_commandes,
    SUM(f.montant_ttc)          AS ca_total,
    AVG(f.montant_ttc)          AS panier_moyen
FROM      dwh_mexora.fait_ventes f
JOIN      dwh_mexora.dim_client  c ON f.id_client = c.id_client_sk
JOIN      dwh_mexora.dim_region  r ON f.id_region = r.id_region
JOIN      dwh_mexora.dim_temps   t ON f.id_date   = t.id_date
WHERE     f.statut_commande = 'livré'
  AND     r.ville = 'Tanger'
  AND     t.annee = EXTRACT(YEAR FROM CURRENT_DATE)
  AND     t.trimestre = EXTRACT(QUARTER FROM CURRENT_DATE)
GROUP BY  c.nom_complet, c.segment_client
ORDER BY  ca_total DESC
LIMIT 10;
