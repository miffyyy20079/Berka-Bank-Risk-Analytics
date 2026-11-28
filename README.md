# End-to-End Banking Risk Analytics, IFRS 9 Impairment & Default Prediction

An end-to-end financial analytics and credit risk modeling portfolio built on the **PKDD'99 Berka Czech Bank Dataset**. Starting from a unified SQL data foundation, this project bridges **financial accounting (IFRS 9 ECL)**, **customer lifecycle operations (dormancy segmentation)**, and **predictive credit risk modeling (SQL feature engineering + Machine Learning)**.

---

## Architecture & Workflow

```text
[PKDD'99 Berka Raw Tables]
           │
           ▼
    00_base_views.sql          ◀── Layer 0: Standardized Views & Ledger Definitions
           │
           ├──────────────────────────────┬──────────────────────────────┐
           ▼                              ▼                              ▼
 01_ifrs9_ecl_model.sql         02_Dormant_accounts.sql        03_loan_ml_features.sql
 [Finance & Risk: IFRS 9]       [Operations: Dormancy]         [Credit Risk: Feature Eng.]
           │                              │                              │
           ▼                              ▼                              ▼
 • 01_ecl_stage_summary.csv     • 04_dormant_accounts_         • loan_ml_features.csv
 • 02_pd_calibration.csv          detail.csv (Target List)               │
 • 03_lgd_stress_test.csv       • 05_client_activity_                    ▼
 • ifrs9_methodology.md           distribution (.csv / .png)   Loan_default_prediction.ipynb
   (Technical Whitepaper)                                      (LR vs. LightGBM Modeling)
```

### Tech Stack
* **Database & SQL Analytics:** MySQL (CTEs, Window Functions, Views, `WITH ROLLUP` Financial Reporting)
* **Machine Learning & Statistical Modeling:** Python (`pandas`, `numpy`, `scikit-learn`, `lightgbm`, `matplotlib`, `seaborn`)
* **Visualization & Reporting:** Google Sheets, Markdown Financial Disclosures

---

## Module 01: IFRS 9 Expected Credit Loss (ECL) Impairment Model
* **SQL Pipeline:** [`01_ifrs9_ecl_model.sql`](01_ifrs9_ecl_model.sql)
* **Full Methodology Whitepaper:** [`ifrs9_methodology.md`](ifrs9_methodology.md)
* **Output Reports:** [`01_ecl_stage_summary.csv`](outputs/01_ecl_stage_summary.csv) | [`02_pd_calibration.csv`](outputs/02_pd_calibration.csv) | [`03_lgd_stress_test.csv`](outputs/03_lgd_stress_test.csv)

Implements a point-in-time (`reporting_date = 1998-12-31`) impairment pipeline in SQL with strict temporal filtering to prevent data leakage, computing loan-level credit loss provisions under the standard expected loss framework:

$$ECL = EAD \times PD_{\text{applied}} \times LGD$$

* **Scheduled Amortized EAD:** Reverse-engineers monthly Effective Interest Rate (`eir_monthly`) to strip future unearned interest while preserving past-due unpaid principal within enforceable bank claims.
* **Three-Stage Risk Allocation:** Classifies active exposures into **Stage 1** (12-Month ECL), **Stage 2** (SICR triggered via arrears or penalty interest flags; Lifetime ECL conversion), and **Stage 3** (Defaulted; PD locked at $100\%$).

### IFRS 9 Financial Disclosure Summary (As of 1998-12-31)

| Risk Stage | Loans | Gross Carrying Amount | Weighted PD | LGD | Loss Allowance (ECL) | Coverage Ratio | Net Carrying Amount |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Stage 1 (12M ECL) | 343 | 37,653,041.03 | 3.79% | 45.00% | 642,187.42 | 1.71% | 37,010,853.61 |
| Stage 2 (Lifetime ECL) | 18 | 2,584,352.00 | 100.00% | 45.00% | 1,162,958.40 | 45.00% | 1,421,393.60 |
| Stage 3 (Defaulted) | 21 | 2,597,758.01 | 100.00% | 45.00% | 1,168,991.10 | 45.00% | 1,428,766.91 |
| **Total** | **382** | **42,835,151.04** | **15.43%** | **45.00%** | **2,974,136.92** | **6.94%** | **39,861,014.12** |

### Key Risk & Accounting Takeaways
* **Disproportionate Provision Concentration:** While **87.90%** (`37.65M`) of gross exposure remains healthy in Stage 1 with a `1.71%` coverage ratio, the remaining **12.10%** (`5.18M`) in Stage 2 and Stage 3 drives **78.41%** (`2.33M`) of total loss allowance (`2.97M`), lifting the portfolio-wide coverage ratio to **6.94%**.
* **Low Default Portfolio (LDP) Governance:** In this single-snapshot slice, all 18 loans flagged with SICR triggers in Stage 2 historically transitioned to default, yielding a `100.00%` empirical weighted PD. In production banking, low-default segments incorporate external credit bureau benchmarks (e.g., JCIC historical default rates) and multi-period cohort pooling alongside internal ratios.

---

## Module 02: Customer Activity & Dormant Account Segmentation
* **SQL Pipeline:** [`02_Dormant_accounts.sql`](02_Dormant_accounts.sql)
* **Output Reports:** [`04_dormant_accounts_detail.csv`](outputs/04_dormant_accounts_detail.csv) | [`05_client_activity_distribution.csv`](outputs/05_client_activity_distribution.csv)

Evaluates true customer engagement across all linked accounts (`disp`) as of `1998-12-31` by filtering out automated system transactions (`COALESCE(TRIM(k_symbol), '') = ''`) to isolate client-initiated activity.

![Client Activity Level Distribution](05_client_activity_distribution.png)

| Activity Level | Idle Days Definition | Clients | Share (%) |
| :--- | :--- | ---: | ---: |
| **1. Active** | $\le 90$ days | 5,332 | 99.31% |
| **2. Inactive** | $91\text{–}180$ days | 18 | 0.34% |
| **3. Dormant** | $181\text{–}365$ days | 8 | 0.15% |
| **4. Long-dormant** | $> 365$ days | 11 | 0.20% |
| **Total** | — | **5,369** | **100.00%** |

### Key Insights & Business Action
* **High Core Engagement:** After stripping recurring standing orders and bank interest entries, **99.31%** (`5,332`) of clients demonstrate genuine transaction activity within 90 days.
* **Targeted High-Touch Outreach:** Only **37 clients (`0.69%`)** fall into inactive or dormant tiers. Rather than spending budget on automated mass-marketing campaigns, relationship managers can export the 37-client action list directly from `04_dormant_accounts_detail.csv` for personalized 1-on-1 retention calls.

---

## Module 03: Loan Default Prediction (SQL Feature Engineering + ML)
* **SQL Feature Pipeline:** [`03_loan_ml_features.sql`](03_loan_ml_features.sql) $\rightarrow$ [`loan_ml_features.csv`](loan_ml_features.csv)
* **Modeling Notebook:** [`Loan_default_prediction.ipynb`](Loan_default_prediction.ipynb)

Combines SQL behavioral feature engineering with supervised machine learning to predict loan default risk (`status IN ('B', 'D')`, baseline default rate $\approx 10.9\%$) on a stratified holdout test set ($N = 137$).

* **Behavioral Feature Engineering:** Extracts account liquidity and cash-flow stress indicators prior to loan outcome, including negative balance frequency (`neg_bal_cnt`), historical minimum balance (`min_balance`), `payment_to_balance_ratio`, and `monthly_fixed_outflow`.
* **Overfitting Control & Model Comparison:** Evaluates a regularized **Logistic Regression** baseline against a constrained **LightGBM** classifier (`max_depth=2`, `num_leaves=4`) via 5-Fold Stratified Cross-Validation:
  * **LightGBM:** Achieves **0.8933** 5-Fold CV ROC-AUC and **0.9279** Test ROC-AUC, delivering higher Precision (`0.400` at threshold `0.5`) to minimize false alarms on creditworthy borrowers.
  * **Logistic Regression:** Delivers high Recall (`0.867` at threshold `0.5`) with transparent directional coefficients (`neg_bal_cnt` increasing risk; `min_balance` buffering risk), offering a strong high-sensitivity screening baseline.
* **Business Deployment:** Enables risk teams to calibrate classification probability thresholds dynamically based on the asymmetric cost tradeoff between missed defaults (False Negatives) and rejected good borrowers (False Positives).

---

## Repository Structure & Execution Order

```text
├── README.md                                  # Project overview, executive summaries & results
├── ifrs9_methodology.md                       # Detailed IFRS 9 ECL technical & governance whitepaper
├── 00_base_views.sql                          # Step 1: Create standardized base database views
├── 01_ifrs9_ecl_model.sql                     # Step 2a: Run IFRS 9 ECL staging, calibration & stress tests
├── 02_Dormant_accounts.sql                    # Step 2b: Run client dormancy segmentation & verification
├── 03_loan_ml_features.sql                    # Step 2c: Extract SQL behavioral features for ML
├── loan_ml_features.csv                       # Extracted feature dataset consumed by Python notebook
├── Loan_default_prediction.ipynb              # Step 3: Train, validate & interpret default prediction models
├── 05_client_activity_distribution.png        # Client activity tier distribution chart
└── outputs/                                   # Exported SQL disclosure & operational CSV tables
    ├── 01_ecl_stage_summary.csv
    ├── 02_pd_calibration.csv
    ├── 03_lgd_stress_test.csv
    ├── 04_dormant_accounts_detail.csv
    └── 05_client_activity_distribution.csv
```