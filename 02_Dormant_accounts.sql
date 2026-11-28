-- ============================================================
-- Customer Activity Levels / Dormant accounts
-- Client Tier = The most recent active transaction across all accounts under the client's name (via DISP)
-- Definition：Idle days = Report date - Last active day
-- ============================================================
USE berka_bank;

-- [Table 1] Client Tier / Dormant accounts --
WITH params AS (
    SELECT DATE('1998-12-31') AS as_of_date          
),
acct_last_active AS (                                
    SELECT account_id, MAX(trans_date) AS last_active_date
    FROM v_trans
    WHERE COALESCE(TRIM(operation), '') <> ''
      AND COALESCE(TRIM(k_symbol), '') = ''           
    GROUP BY account_id
),
client_last_active AS (                              
    SELECT d.client_id, MAX(a.last_active_date) AS last_active_date
    FROM disp d
    LEFT JOIN acct_last_active a ON a.account_id = d.account_id
    GROUP BY d.client_id
)
SELECT c.client_id,
       cla.last_active_date,
       DATEDIFF(p.as_of_date, cla.last_active_date) AS days_inactive,   
       CASE                                                             
            WHEN cla.last_active_date IS NULL  THEN '5. Never active'
            WHEN DATEDIFF(p.as_of_date, cla.last_active_date) <= 90  THEN '1. Active'
            WHEN DATEDIFF(p.as_of_date, cla.last_active_date) <= 180  THEN '2. Inactive'
            WHEN DATEDIFF(p.as_of_date, cla.last_active_date) <= 365  THEN '3. Dormant'
            ELSE  '4. Long-dormant'
       END AS activity_level
FROM client c
LEFT JOIN client_last_active cla ON cla.client_id = c.client_id
CROSS JOIN params p
ORDER BY days_inactive DESC;

-- [Table 2] Client Activity Level Distribution
WITH params AS (
    SELECT DATE('1998-12-31') AS as_of_date
),
acct_last_active AS (
    SELECT account_id, MAX(trans_date) AS last_active_date
    FROM v_trans
    WHERE COALESCE(TRIM(operation), '') <> ''
      AND COALESCE(TRIM(k_symbol), '') = ''    -- Exclude all Tran useful code.    
    GROUP BY account_id
),
client_last_active AS (
    SELECT d.client_id, MAX(a.last_active_date) AS last_active_date
    FROM disp d
    LEFT JOIN acct_last_active a ON a.account_id = d.account_id
    GROUP BY d.client_id
),
leveled AS (
    SELECT c.client_id,
           CASE
                WHEN cla.last_active_date IS NULL  THEN '5. Never active'
                WHEN DATEDIFF(p.as_of_date, cla.last_active_date) <= 90  THEN '1. Active'
                WHEN DATEDIFF(p.as_of_date, cla.last_active_date) <= 180  THEN '2. Inactive'
                WHEN DATEDIFF(p.as_of_date, cla.last_active_date) <= 365  THEN '3. Dormant'
                ELSE '4. Long-dormant'
           END AS activity_level
    FROM client c
    LEFT JOIN client_last_active cla ON cla.client_id = c.client_id
    CROSS JOIN params p
)
SELECT activity_level,
       COUNT(*) AS clients,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct
FROM leveled
GROUP BY activity_level
ORDER BY activity_level;

-- Verification: Client without any account
SELECT COUNT(*) AS clients_without_account
FROM client c
WHERE NOT EXISTS (SELECT 1 FROM disp d WHERE d.client_id = c.client_id);

-- Verification: check missing values:484881
SELECT CASE WHEN k_symbol IS NULL     THEN 'NULL'
            WHEN k_symbol = ''        THEN 'empty string'
            WHEN TRIM(k_symbol) = ''  THEN 'spaces only'
            ELSE 'has value' 
		END AS k_symbol_state,
       COUNT(*) AS cnt
FROM trans
GROUP BY 1;

