-- ============================================================
-- Berka Dataset | MySQL 8.0 Prerequisites
-- Purpose: Creating indexes, establishing a "date-converted" sorting layer view, verifying data content
-- Execution Method: Execute by selecting segments one by one.
-- ============================================================

-- [Step 1]： INSERT INDEX
CREATE INDEX idx_trans_account ON trans(account_id);
CREATE INDEX idx_loan_account  ON loan(account_id);
CREATE INDEX idx_disp_account  ON disp(account_id);
CREATE INDEX idx_disp_client   ON disp(client_id);
CREATE INDEX idx_card_disp     ON card(disp_id);
CREATE INDEX idx_order_account ON `order`(account_id);

-- [Step 2]：Create view and transform YYMMDD to Standard DATE
-- original date time between '1993' and '1998' 
CREATE OR REPLACE VIEW v_account AS
SELECT account_id, district_id, frequency,
       STR_TO_DATE(LPAD(`date`, 6, '0'), '%y%m%d') AS open_date
FROM account;

CREATE OR REPLACE VIEW v_loan AS
SELECT loan_id, account_id,
       STR_TO_DATE(LPAD(`date`, 6, '0'), '%y%m%d') AS loan_date,
       amount, duration, payments, status
FROM loan;

CREATE OR REPLACE VIEW v_trans AS
SELECT trans_id, account_id,
       STR_TO_DATE(LPAD(`date`, 6, '0'), '%y%m%d') AS trans_date,
       type, operation, amount, balance, k_symbol, bank,
       account AS partner_account
FROM trans;

CREATE OR REPLACE VIEW v_card AS
SELECT card_id, disp_id, type,
       STR_TO_DATE(SUBSTRING(issued, 1, 6), '%y%m%d') AS issued_date
FROM card;

-- [Step 3]：confirm if the results are 0 or not
SELECT COUNT(*) AS bad_account_dates FROM v_account WHERE open_date  IS NULL;
SELECT COUNT(*) AS bad_loan_dates    FROM v_loan    WHERE loan_date  IS NULL;
SELECT COUNT(*) AS bad_trans_dates   FROM v_trans   WHERE trans_date IS NULL;
SELECT COUNT(*) AS bad_card_dates    FROM v_card    WHERE issued_date IS NULL;

-- [Step 4]：Review the materials（add the result to the dictionary）
SELECT 'account' AS tbl, COUNT(*) AS cnt FROM account
UNION ALL SELECT 'client', COUNT(*) FROM client
UNION ALL SELECT 'disp',   COUNT(*) FROM disp
UNION ALL SELECT 'card',   COUNT(*) FROM card
UNION ALL SELECT 'loan',   COUNT(*) FROM loan
UNION ALL SELECT 'trans',  COUNT(*) FROM trans
UNION ALL SELECT 'order',  COUNT(*) FROM `order`
UNION ALL SELECT 'district', COUNT(*) FROM district;

-- loan status
SELECT status, COUNT(*) AS cnt 
FROM loan GROUP BY status ORDER BY status;

-- transaction type
SELECT type, COUNT(*) AS cnt FROM trans GROUP BY type;
SELECT operation, COUNT(*) AS cnt FROM trans GROUP BY operation;

-- Account Associate Type
SELECT type, COUNT(*) AS cnt FROM disp GROUP BY type;

-- check date time and range
SELECT MIN(open_date)   AS min_d, MAX(open_date)   AS max_d FROM v_account;
SELECT MIN(loan_date)   AS min_d, MAX(loan_date)   AS max_d FROM v_loan;
SELECT MIN(trans_date)  AS min_d, MAX(trans_date)  AS max_d FROM v_trans;
SELECT MIN(issued_date) AS min_d, MAX(issued_date) AS max_d FROM v_card;

-- check View if it already exist --
SHOW FULL TABLES WHERE Table_type = 'VIEW';

