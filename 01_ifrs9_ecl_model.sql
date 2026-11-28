-- ============================================================
-- warning ：This is a simulation, not a compliant report. All parameters are assumptions 
-- and must be explained in the report notes.
-- Reference to IFRS 9: ECL = PD × LGD × EAD（Simplified version: doesn't including present value）
-- EAD:The interest rate is calculated by working backwards from the amount, monthly payment, 
-- and number of periods, and then amortized.
-- PD:Retrospective analysis of the percentage of items that actually become undesirable (status B, D) after the reporting date.
-- LGD:Assumed value(No records found)
-- Time principle:Status is only used for PD calibration and verification. Not be used in the judgment stage.
-- ============================================================
USE berka_bank;
 
-- [Step 1] Parameter table
DROP TABLE IF EXISTS ecl_params;
CREATE TABLE ecl_params (
    reporting_date        DATE,
    lgd                   DOUBLE,   -- Assuming default loss rate
    pd_floor              DOUBLE,   -- Lower limit of PD（Hypothetical scenario:To avoid a situation where there are no default samples at a certain stage）
    stage2_arrears_months INT,      -- Stage 2( corresponding to 30 days)
    stage3_arrears_months INT       -- Stage 3( corresponding to 90 days)
);
INSERT INTO ecl_params VALUES ('1997-12-31', 0.45, 0.005, 1, 3);
 
-- To change the reporting date, users can take the following steps:
/*
TRUNCATE TABLE ecl_params;
INSERT INTO ecl_params VALUES ('1998-12-31', 0.45, 0.005, 1, 3); -- *
 */

-- [Step 2]  Binary Search: Implied monthly interest rate
-- PV = Monthly payment*(1 - (1+r)^ - Period)/r = Loan amount
CREATE OR REPLACE VIEW v_loan_eir AS
WITH RECURSIVE bis AS (
    SELECT loan_id, amount, payments, duration,
           0e0 AS lo, 0.05e0 AS hi, 0 AS it
    FROM loan
    UNION ALL
    SELECT loan_id, amount, payments, duration,
           CASE WHEN payments * (1 - POW(1 + (lo + hi) / 2, -duration)) / ((lo + hi) / 2) > amount
                THEN (lo + hi) / 2 ELSE lo END,
           CASE WHEN payments * (1 - POW(1 + (lo + hi) / 2, -duration)) / ((lo + hi) / 2) > amount
                THEN hi ELSE (lo + hi) / 2 END,
           it + 1
    FROM bis
    WHERE it < 40
)
SELECT loan_id,
       (lo + hi) / 2        AS eir_monthly,
       (lo + hi) / 2 * 12   AS eir_annual_nominal
FROM bis
WHERE it = 40;
-- [Step 3] : Reporting Day : EAD,arrears,status
CREATE OR REPLACE VIEW v_ecl_loans AS
WITH pop AS (
    SELECT l.loan_id, l.account_id, l.loan_date, l.amount, l.duration, l.payments, l.status,
           p.reporting_date, p.stage2_arrears_months, p.stage3_arrears_months,
           LEAST(TIMESTAMPDIFF(MONTH, l.loan_date, p.reporting_date), l.duration) AS months_elapsed
    FROM v_loan l
    CROSS JOIN ecl_params p
    WHERE l.loan_date <= p.reporting_date
      AND DATE_ADD(l.loan_date, INTERVAL l.duration MONTH) > p.reporting_date
),
paid AS (                                   -- Number of repayments already made（k_symbol = UVER）
    SELECT t.account_id, COUNT(*) AS paid_cnt
    FROM v_trans t
    CROSS JOIN ecl_params p
    WHERE TRIM(t.k_symbol) = 'UVER'
      AND t.trans_date <= p.reporting_date
    GROUP BY t.account_id
),
bal AS (                                    -- Balance before the reporting date
    SELECT account_id, balance AS balance_at_t
    FROM (SELECT t.account_id, t.balance,
                 ROW_NUMBER() OVER (PARTITION BY t.account_id
                                    ORDER BY t.trans_date DESC, t.trans_id DESC) AS rn
          FROM v_trans t
          CROSS JOIN ecl_params p
          WHERE t.trans_date <= p.reporting_date
            AND t.account_id IN (SELECT account_id FROM loan)) x
    WHERE rn = 1
),
pen AS (                                    -- Signs of an Overdrawn Account
    SELECT DISTINCT t.account_id
    FROM v_trans t
    CROSS JOIN ecl_params p
    WHERE TRIM(t.k_symbol) LIKE 'SANKC%'
      AND t.trans_date >  DATE_SUB(p.reporting_date, INTERVAL 90 DAY)
      AND t.trans_date <= p.reporting_date
),
calc AS (
    SELECT po.*,
           e.eir_monthly,
           COALESCE(pd.paid_cnt, 0)  AS paid_cnt,
           b.balance_at_t,
           CASE WHEN pe.account_id IS NULL THEN 0 ELSE 1 END  AS penalty_flag,
           GREATEST(po.months_elapsed - COALESCE(pd.paid_cnt, 0), 0) AS arrears_months,
           po.duration - po.months_elapsed AS remaining_months
    FROM pop po
    JOIN v_loan_eir e  ON e.loan_id    = po.loan_id
    LEFT JOIN paid pd  ON pd.account_id = po.account_id
    LEFT JOIN bal b    ON b.account_id  = po.account_id
    LEFT JOIN pen pe   ON pe.account_id = po.account_id    
)
SELECT loan_id, account_id, loan_date, reporting_date,
       amount AS original_amount,
       duration, payments AS monthly_payment,
       months_elapsed, remaining_months,
       paid_cnt, arrears_months, balance_at_t, penalty_flag,
       ROUND(eir_monthly * 12, 4) AS eir_annual_nominal,
       ROUND(CASE WHEN eir_monthly > 0
                  THEN amount * POW(1 + eir_monthly, months_elapsed)
                       - payments * (POW(1 + eir_monthly, months_elapsed) - 1) / eir_monthly
                  ELSE amount - payments * months_elapsed END, 2) AS ead, -- EAD
       CASE WHEN arrears_months >= stage3_arrears_months THEN 3
            WHEN arrears_months >= stage2_arrears_months
                 OR COALESCE(balance_at_t, 0) < 0
                 OR penalty_flag = 1 THEN 2
            ELSE 1 END AS stage,
       status AS final_status,                             
       CASE WHEN status IN ('B', 'D') THEN 1 ELSE 0 END AS bad_outcome
FROM calc;
 
-- [Step 4]：12-month PD for each stage
CREATE OR REPLACE VIEW v_ecl_pd AS
SELECT s.stage,
       COUNT(l.loan_id)   AS loans,
       COALESCE(SUM(l.bad_outcome), 0) AS bad_loans,
       CASE WHEN s.stage = 3 THEN 1.0
            ELSE GREATEST(COALESCE(SUM(l.bad_outcome) / NULLIF(COUNT(l.loan_id), 0), 0),
                          p.pd_floor) END AS pd_12m
FROM (SELECT 1 AS stage UNION ALL SELECT 2 UNION ALL SELECT 3) s
LEFT JOIN v_ecl_loans l ON l.stage = s.stage
CROSS JOIN ecl_params p
GROUP BY s.stage, p.pd_floor;
 
-- [Step 5] : ECL
--  Stage 1：pd_12m / Stage 2：PD = 1 - (1 - PD12)^Remaining_Years / Stage 3：PD = 100%
CREATE OR REPLACE VIEW v_ecl_calc AS
SELECT x.*,
       ROUND(x.pd_applied * x.lgd * x.ead, 2) AS ecl
FROM (SELECT l.*, d.pd_12m, p.lgd,
             CASE WHEN l.stage = 1 THEN d.pd_12m
                  WHEN l.stage = 2 THEN 1 - POW(1 - d.pd_12m, GREATEST(l.remaining_months / 12, 1))
                  ELSE 1.0 END AS pd_applied
      FROM v_ecl_loans l
      JOIN v_ecl_pd d ON d.stage = l.stage
      CROSS JOIN ecl_params p) x;
 
 
-- ============================================================
-- Final Report
-- ============================================================
 
-- [Report 1]：Stage and Allowance for losses
SELECT IF(GROUPING(stage) = 1, 'Total', CAST(stage AS CHAR))          AS stage,
       COUNT(*)                                                       AS loans,
       ROUND(SUM(ead), 2)                                             AS gross_carrying_amount,
       ROUND(SUM(pd_applied * ead) / NULLIF(SUM(ead), 0), 4)          AS weighted_pd,
       MAX(lgd)                                                       AS lgd,
       ROUND(SUM(ecl), 2)                                             AS loss_allowance,
       ROUND(SUM(ecl) / NULLIF(SUM(ead), 0), 4)                       AS coverage_ratio,
       ROUND(SUM(ead) - SUM(ecl), 2)                                  AS net_carrying_amount
FROM v_ecl_calc
GROUP BY stage WITH ROLLUP; 
 
-- [Report 2]：PD - Calibration Table（Insufficient sample size may lead to distorted results.）
SELECT stage, loans, bad_loans, ROUND(pd_12m, 4) AS pd_12m FROM v_ecl_pd ORDER BY stage;
 
-- [Report 3]: LGD Sensitivity Analysis (Total loss allowance across different LGD assumptions)
SELECT s.lgd_scenario,
       ROUND(SUM(c.pd_applied * c.ead) * s.lgd_scenario, 2)                           AS total_loss_allowance,
       ROUND(SUM(c.pd_applied * c.ead) * s.lgd_scenario / NULLIF(SUM(c.ead), 0), 4)   AS coverage_ratio
FROM v_ecl_calc c
CROSS JOIN (SELECT 0.30 AS lgd_scenario UNION ALL SELECT 0.45 UNION ALL SELECT 0.60
            UNION ALL SELECT 0.80 UNION ALL SELECT 1.00) s
GROUP BY s.lgd_scenario
ORDER BY s.lgd_scenario;
 
 
-- ============================================================
-- Testing
-- ============================================================
 
-- [Testing 1]: Verify 1:1 relationship between account and loan (Expected: 0 rows)
-- If duplicates exist, UVER repayment counts would be shared across loans, distorting arrears_months.
SELECT account_id, COUNT(*) AS loans
FROM loan
GROUP BY account_id
HAVING COUNT(*) > 1;
 
-- [testing 2]：If the loan repayment transaction (UVER) is actually correspond to a loan or not
 
SELECT COUNT(*) AS loans_in_population,
       SUM(CASE WHEN paid_cnt = 0 THEN 1 ELSE 0 END) AS loans_with_no_payment_record
FROM v_ecl_loans;

--  Proportion of UVER transactions matching scheduled monthly loan payments 
-- (allowing < 1 CZK posting rounding tolerance; 99.99% match rate)   
SELECT COUNT(*) AS uver_txns,
       SUM(CASE WHEN ABS(t.amount - l.payments) < 1 THEN 1 ELSE 0 END) AS amount_matches_payment
FROM v_trans t
JOIN loan l ON l.account_id = t.account_id
WHERE TRIM(t.k_symbol) = 'UVER';
 
-- [testing 3]：If the implied interest rate are reasonable or not
SELECT ROUND(MIN(eir_annual_nominal), 4) AS min_rate,
       ROUND(MAX(eir_annual_nominal), 4) AS max_rate,
       ROUND(AVG(eir_annual_nominal), 4) AS avg_rate
FROM v_loan_eir;
 
-- [Testing 4]: Backtest arrears_months proxy accuracy by shifting reporting_date to dataset end (1998-12-31)
TRUNCATE TABLE ecl_params;
INSERT INTO ecl_params VALUES ('1998-12-31', 0.45, 0.005, 1, 3);

SELECT final_status, stage, COUNT(*) AS loans
FROM v_ecl_loans
GROUP BY final_status, stage
ORDER BY final_status, stage;

TRUNCATE TABLE ecl_params;
INSERT INTO ecl_params VALUES ('1997-12-31', 0.45, 0.005, 1, 3);
 
-- [Testing 5]: Validate EAD boundary conditions (0 <= EAD <= original loan amount; expected: 0 anomalies)
SELECT COUNT(*) AS loans,
       SUM(CASE WHEN ead > original_amount THEN 1 ELSE 0 END) AS ead_above_original,
       SUM(CASE WHEN ead < 0 THEN 1 ELSE 0 END)               AS ead_negative
FROM v_ecl_loans;
 
