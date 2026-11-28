CREATE OR REPLACE VIEW v_loan_ml_features AS
WITH pre_loan_trans AS (
    SELECT l.loan_id,
           COUNT(t.trans_id)                                                 AS txn_cnt,
           AVG(t.balance)                                                    AS avg_balance,
           MIN(t.balance)                                                    AS min_balance,
           SUM(CASE WHEN t.balance < 0 THEN 1 ELSE 0 END)                    AS neg_bal_cnt,
           SUM(CASE WHEN t.type = 'PRIJEM' THEN t.amount ELSE 0 END)         AS total_inflow,
           SUM(CASE WHEN t.type != 'PRIJEM' THEN t.amount ELSE 0 END)        AS total_outflow,
           SUM(CASE WHEN TRIM(t.k_symbol) = 'SANKC' THEN 1 ELSE 0 END)       AS sanction_cnt
    FROM v_loan l
    LEFT JOIN v_trans t 
           ON t.account_id = l.account_id 
          AND t.trans_date < l.loan_date
    GROUP BY l.loan_id
),
account_orders AS (
    SELECT account_id,
           COUNT(*)    AS standing_order_cnt,
           SUM(amount) AS monthly_fixed_outflow
    FROM `order`
    GROUP BY account_id
),
co_owners AS (
    SELECT account_id, COUNT(*) AS disp_cnt
    FROM disp
    GROUP BY account_id
)
SELECT l.loan_id,
       CASE WHEN l.status IN ('B', 'D') THEN 1 ELSE 0 END                 AS is_default,
       l.amount                                                           AS loan_amount,
       l.duration                                                         AS loan_duration,
       l.payments                                                         AS monthly_payment,
       DATEDIFF(l.loan_date, a.open_date)                                 AS account_tenure_days,
       COALESCE(co.disp_cnt, 1)                                           AS disp_cnt,
       CASE WHEN c.card_id IS NOT NULL THEN 1 ELSE 0 END                  AS has_credit_card,
       COALESCE(pt.txn_cnt, 0)                                            AS txn_cnt,
       COALESCE(pt.avg_balance, 0)                                        AS avg_balance,
       COALESCE(pt.min_balance, 0)                                        AS min_balance,
       COALESCE(pt.neg_bal_cnt, 0)                                        AS neg_bal_cnt,
       COALESCE(pt.sanction_cnt, 0)                                       AS sanction_cnt,
       ROUND(l.payments / NULLIF(pt.avg_balance, 0), 4)                   AS payment_to_balance_ratio,
       COALESCE(ao.monthly_fixed_outflow, 0)                              AS monthly_fixed_outflow,
       d.avg_salary                                                       AS district_avg_salary,
       d.unemployment_96                                                  AS district_unemp_96,
       (d.unemployment_96 - d.unemployment_95)                            AS district_unemp_diff
FROM v_loan l
JOIN v_account a            ON a.account_id = l.account_id
JOIN disp dp                ON dp.account_id = a.account_id AND dp.type = 'OWNER'
JOIN district d             ON d.district_id = a.district_id
LEFT JOIN v_card c          ON c.disp_id = dp.disp_id AND c.issued_date < l.loan_date
LEFT JOIN pre_loan_trans pt ON pt.loan_id = l.loan_id
LEFT JOIN account_orders ao ON ao.account_id = a.account_id
LEFT JOIN co_owners co      ON co.account_id = a.account_id;

-- expectation : total_loans = 682, default_loans = 76
SELECT COUNT(*) AS total_loans, SUM(is_default) AS default_loans
FROM v_loan_ml_features;