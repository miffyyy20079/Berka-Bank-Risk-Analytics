## IFRS 9 Expected Credit Loss (ECL) Methodology

Based on the **PKDD'99 Berka Czech Bank Dataset**, this module implements an end-to-end **IFRS 9 Expected Credit Loss (ECL)** impairment pipeline entirely in SQL. Anchored to a specific `reporting_date` balance sheet snapshot, the model enforces strict temporal filtering to prevent data leakage and computes loan-level credit loss provisions under the standard expected loss framework:

$$ECL = EAD \times PD_{\text{applied}} \times LGD$$

### 1. Active Portfolio Snapshot & Behavioral Feature Engineering

* **Active Exposure Filtering**: Isolates active loans as of the reporting date (`loan_date <= reporting_date` and `DATE_ADD(loan_date, INTERVAL duration MONTH) > reporting_date`), excluding unoriginated future loans and matured contracts.
* **Repayment Discipline & Early Warning Signals (EWS)**: Reconciles actual installment payments (`paid_cnt`) from the transaction ledger (`trans`) against scheduled elapsed months (`months_elapsed`) to derive delinquency duration (`arrears_months`), while extracting sanction interest charges (`k_symbol LIKE 'SANKC%'`) as behavioral distress flags.

### 2. Three-Stage Credit Risk Allocation

Loans are segmented into three impairment stages based on credit deterioration as of the reporting date, determining the applicable loss measurement horizon:

| Risk Stage | Credit Quality Definition | Measurement Horizon | Applied PD ($PD_{\text{applied}}$) Logic |
| :--- | :--- | :--- | :--- |
| **Stage 1** | Performing loans with no Significant Increase in Credit Risk (SICR) | **12-Month ECL** | Applies 12-month empirical Probability of Default ($PD_{12m}$) |
| **Stage 2** | Significant Increase in Credit Risk (SICR — e.g., active arrears or penalty flags) | **Lifetime ECL** | Converts $PD_{12m}$ into cumulative Lifetime PD over the remaining contract tenor |
| **Stage 3** | Credit-impaired or defaulted exposures | **Full Impairment** | Default event has occurred; PD is locked at **100% (`1.0`)** |

### 3. Core Risk Parameter Estimation

#### Exposure at Default (EAD — Scheduled Amortized Principal)

* **Stripping Future Unearned Interest**: Reverse-engineers the monthly Effective Interest Rate (`eir_monthly`) from loan principal, tenor, and installment amounts, applying an annuity amortization schedule to derive the theoretical remaining principal at the reporting date.
* **Claim Integrity Principle**: Computes EAD using scheduled elapsed months (`months_elapsed`) rather than actual paid installments. Past-due unpaid principal remains a legally enforceable bank claim and is preserved within the exposure base rather than deducted.

#### Probability of Default (PD) Calibration & Lifetime Conversion

* **Empirical Calibration & Regulatory PD Floor**: Computes $PD_{12m}$ from historical default outcomes (`status IN ('B', 'D')`) per stage, enforcing a regulatory floor via `GREATEST(..., pd_floor)` to prevent zero-PD underestimation.
* **Stage 2 Lifetime PD Conversion**: Assuming independent annual default probabilities, projects 12-month PD across the remaining loan duration (floored at 1 year):

$$PD_{\text{lifetime}} = 1 - (1 - PD_{12m})^{\max(\text{remaining months}/12,\ 1)}$$

#### Loss Given Default (LGD)

* Applies a parameterized LGD assumption (default **45%**) tailored to unsecured consumer lending, reflecting expected net loss severity after legal collections and recovery efforts.

### 4. Financial Disclosure & Model Governance

* **Accounting Summary (`WITH ROLLUP`)**: Aggregates loan-level risk metrics into financial statement disclosure format, translating risk parameters into **Gross Carrying Amount**, **Exposure-Weighted Average PD**, **Loss Allowance**, **Coverage Ratio**, and **Net Carrying Amount**.
* **Small Sample Bias & Low Default Portfolio (LDP) Limitations**: Because the Berka dataset contains 682 total loans, slicing into a single reporting date snapshot across three stages yields small subgroup sample sizes where empirical default rates are sensitive to single-loan volatility. In production banking environments, low-default segments require external credit bureau benchmarks (e.g., JCIC historical default rates), multi-period cohort pooling, or expert calibration overlays rather than relying solely on single-snapshot internal ratios.
