/* =====================================================================
   SEGMENTATION RFM D'UNE BASE CLIENTS E-COMMERCE
   Moteur  : DuckDB
   Données : Online Retail II (UCI), à placer dans data/online_retail_II.csv
   À lancer depuis la racine du projet. Le script s'exécute de bout en bout.
   ===================================================================== */


/* =====================================================================
   1. CHARGER LE FICHIER
   ===================================================================== */

CREATE OR REPLACE TABLE retail_raw AS
SELECT * FROM read_csv_auto('data/online_retail_II.csv');

DESCRIBE retail_raw;

-- Contrôle : 1 067 371 lignes attendues
SELECT count(*) FROM retail_raw;


/* =====================================================================
   2. MESURER LES ANOMALIES
   ===================================================================== */

SELECT 'Factures annulées' AS nom, count(*) AS nbr_de_lignes,
       round(count(*) / (SELECT count(*) FROM retail_raw) * 100.0, 2) AS part_du_fichier
FROM retail_raw
WHERE Invoice ILIKE 'C%'
UNION ALL
SELECT 'Quantité négative ou nulle', count(*),
       round(count(*) / (SELECT count(*) FROM retail_raw) * 100.0, 2)
FROM retail_raw
WHERE Quantity <= 0
UNION ALL
SELECT 'Prix à zéro ou négatif', count(*),
       round(count(*) / (SELECT count(*) FROM retail_raw) * 100.0, 2)
FROM retail_raw
WHERE Price <= 0
UNION ALL
SELECT 'Sans identifiant client', count(*) - count("Customer ID"),
       round((count(*) - count("Customer ID")) / (SELECT count(*) FROM retail_raw) * 100.0, 2)
FROM retail_raw
UNION ALL
SELECT 'Doublons exacts', count(*) - (SELECT count(*) FROM (SELECT DISTINCT * FROM retail_raw)),
       round((count(*) - (SELECT count(*) FROM (SELECT DISTINCT * FROM retail_raw)))
             / (SELECT count(*) FROM retail_raw) * 100.0, 2)
FROM retail_raw;

-- Doublons, 2e méthode : doit redonner 34 335
WITH doublons AS (
    SELECT Invoice, StockCode, Description, Quantity, InvoiceDate, Price, "Customer ID", Country,
           count(*) AS nb_occurrences
    FROM retail_raw
    GROUP BY Invoice, StockCode, Description, Quantity, InvoiceDate, Price, "Customer ID", Country
)
SELECT sum(nb_occurrences) - count(*) AS lignes_en_trop
FROM doublons;

-- Les anomalies se chevauchent : 261 822 lignes en ont au moins une (hors doublons), soit 24,53 %
SELECT count(*) AS nb_lignes,
       round(count(*) / (SELECT count(*) FROM retail_raw) * 100.0, 2) AS part_du_fichier
FROM retail_raw
WHERE Invoice LIKE 'C%' OR Quantity <= 0 OR Price <= 0 OR "Customer ID" IS NULL;

-- Codes qui ne commencent pas par 5 chiffres : frais de port, remises, tests...
-- mais aussi quelques vrais produits (DCGS*, SP1002, PADS), qui sont gardés
SELECT StockCode, count(*) AS nb_lignes, count("Customer ID") AS nb_avec_client,
       any_value(Description) AS exemple_description, round(sum(Quantity * Price), 2) AS montant_total
FROM retail_raw
WHERE TRY_CAST(left(StockCode, 5) AS INT) IS NULL
GROUP BY StockCode
ORDER BY nb_lignes DESC;


/* =====================================================================
   3. NETTOYER
   ===================================================================== */

CREATE OR REPLACE VIEW retail_clean AS
SELECT DISTINCT                                       -- doublons exacts
    Invoice,
    StockCode,
    Description,
    Quantity,
    InvoiceDate,
    Price,
    CAST("Customer ID" AS INTEGER) AS customer_id,    -- un identifiant n'est pas un nombre décimal
    Country
FROM retail_raw
WHERE "Customer ID" IS NOT NULL                       -- clients identifiables uniquement
  AND Invoice NOT LIKE 'C%'                           -- factures annulées
  AND Quantity > 0                                    -- quantités négatives ou nulles
  AND Price > 0                                       -- prix nuls ou négatifs
  AND upper(StockCode) NOT IN ('POST','DOT','C2','C3','M','D','S','B',
                               'BANK CHARGES','AMAZONFEE','CRUK',
                               'ADJUST','ADJUST2','TEST001','TEST002','GIFT')  -- non-produits
  AND StockCode NOT ILIKE 'gift_0001%';               -- bons cadeaux

-- Contrôle : 776 596 lignes, 5 852 clients, 17 068 582,74 £
SELECT count(*), count(DISTINCT customer_id), round(sum(Quantity * Price), 2)
FROM retail_clean;


/* =====================================================================
   4. UNE LIGNE PAR CLIENT
   ===================================================================== */

CREATE OR REPLACE TABLE customers AS
SELECT
    customer_id,
    count(DISTINCT Invoice)         AS nb_orders,     -- une facture = une commande
    round(sum(Quantity * Price), 2) AS revenue,
    date_diff('day', CAST(max(InvoiceDate) AS DATE),
              (SELECT CAST(max(InvoiceDate) AS DATE) FROM retail_clean)) AS recency_days
              -- jours entre la dernière commande et le dernier jour du fichier (09/12/2011)
FROM retail_clean
GROUP BY customer_id;


/* =====================================================================
   5. NOTES RFM DE 1 À 5
   customer_id départage les ex aequo : le résultat est reproductible.
   ===================================================================== */

CREATE OR REPLACE TABLE rfm AS
SELECT
    *,
    ntile(5) OVER (ORDER BY recency_days DESC, customer_id) AS r_score,  -- récent = 5
    ntile(5) OVER (ORDER BY nb_orders,         customer_id) AS f_score,  -- fréquent = 5
    ntile(5) OVER (ORDER BY revenue,           customer_id) AS m_score   -- dépensier = 5
FROM customers;


/* =====================================================================
   6. SEGMENTS
   La première règle qui correspond l'emporte : l'ordre compte.
   ===================================================================== */

CREATE OR REPLACE TABLE segments AS
SELECT *,
    CASE
        WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
        WHEN nb_orders = 1 AND recency_days <= 90           THEN 'Nouveaux'
        WHEN f_score >= 4 AND r_score >= 3                  THEN 'Fidèles'
        WHEN r_score <= 2 AND f_score >= 3                  THEN 'À risque'
        WHEN r_score <= 2                                   THEN 'Dormants'
        WHEN r_score >= 4                                   THEN 'À potentiel'
        ELSE 'À surveiller'
    END AS segment
FROM rfm;

-- Poids de chaque segment
SELECT segment,
       count(*)                                                             AS clients,
       round(count(*) / (SELECT count(*) FROM segments) * 100.0, 1)         AS part_clients,
       round(sum(revenue), 2)                                               AS ca,
       round(sum(revenue) / (SELECT sum(revenue) FROM segments) * 100.0, 1) AS part_ca,
       round(avg(revenue), 2)                                               AS ca_moyen
FROM segments
GROUP BY segment
ORDER BY ca DESC;

-- Contrôle : 5 852 clients, aucun sans segment
SELECT count(*), count(segment) FROM segments;


/* =====================================================================
   7. EXPORTER POUR POWER BI
   ===================================================================== */

COPY (
    SELECT customer_id, recency_days, nb_orders, revenue,
           r_score, f_score, m_score, segment
    FROM segments
    ORDER BY customer_id
) TO 'data/segments_rfm.csv' (HEADER, DELIMITER ';');
