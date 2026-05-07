/* PROJECT: Financial Snapshot Engine (Trial Balance / Balancete)
   DESCRIPTION: Generates a complete YTD (Year-To-Date) matrix for Financial Statements.
   TECH: Snowflake Dynamic Tables & CTE-based Modeling.
   DATA SOURCE: SAP S/4HANA (ACDOCA, SKA1, SKB1).
*/

CREATE OR REPLACE DYNAMIC TABLE FIN_DATA.ANALYTICS.TF_TRIAL_BALANCE
  TARGET_LAG = '1 day'
  WAREHOUSE = INFORMATICA_WH
AS

-- Mapping account prefixes to high-level financial groups (Asset, Liability, Revenue, etc.)
WITH CTE_ACCOUNT_GROUPS AS (
    SELECT '1' AS prefix, '1' AS group_code, 'ASSET' AS group_name UNION ALL
    SELECT '2', '2', 'LIABILITY' UNION ALL
    SELECT '3', '3', 'REVENUE' UNION ALL
    SELECT '4', '4', 'EXPENSE' UNION ALL
    SELECT '5', '5', 'COSTS' UNION ALL
    SELECT '6', '6', 'NET_RESULT' UNION ALL
    SELECT '7', '7', 'COMPENSATION' UNION ALL
    SELECT '8', '8', 'CONTROL' UNION ALL
    SELECT '9', '9', 'CONTROL' UNION ALL
    SELECT '0', '0', 'ACCOUNT_GROUP'
),

-- Standard Chart of Accounts Detail (SAP SKA1/SKB1/T001)
CTE_CHART_OF_ACCOUNTS AS (
    SELECT
        SKA1.KTOPL AS chart_of_accounts_id,
        SKB1.BUKRS AS company_code,
        T001.BUTXT AS company_name,
        MCS.group_code AS synthetic_group_id,
        MCS.group_name AS synthetic_group_name,
        SKA1.SAKNR AS account_id,
        SKA1.KTOKS AS account_group_id,
        SKA1.XBILK AS is_balance_sheet_flag,
        SKB1.XKRES AS is_reconciliation_account,
        SKB1.FSTAG AS field_status_group,
        CASE 
            WHEN SKA1.XBILK = 'X' THEN 'BALANCE_SHEET'
            ELSE 'PROFIT_LOSS'
        END AS account_type,
        SKAT.TXT50 AS account_description
    FROM ERP_RAW.SKA1 AS SKA1
    LEFT JOIN ERP_RAW.SKAT AS SKAT
        ON SKA1.KTOPL = SKAT.KTOPL AND SKA1.SAKNR = SKAT.SAKNR AND SKAT.SPRAS = 'P'
    LEFT JOIN ERP_RAW.SKB1 AS SKB1 ON SKA1.SAKNR = SKB1.SAKNR
    LEFT JOIN ERP_RAW.T001 AS T001 ON SKB1.BUKRS = T001.BUKRS
    LEFT JOIN CTE_ACCOUNT_GROUPS AS MCS ON SKA1.SAKNR LIKE MCS.prefix || '%'
    WHERE SKA1.KTOPL = 'PC3C'
),

-- Dynamic Date Generator: Ensures the report covers all months since 2023
CTE_DATE_MATRIX AS (
    SELECT 
        YEAR_GEN.year_val,
        MONTH_GEN.month_val
    FROM (
        SELECT TO_VARCHAR(2023 + SEQ4()) AS year_val
        FROM TABLE(GENERATOR(ROWCOUNT => 10))
        WHERE TO_NUMBER(year_val) <= YEAR(CURRENT_DATE())
    ) AS YEAR_GEN
    CROSS JOIN (
        SELECT RIGHT('00' || SEQ4(), 2) AS month_val
        FROM TABLE(GENERATOR(ROWCOUNT => 13))
        WHERE SEQ4() > 0 AND SEQ4() <= 12
    ) AS MONTH_GEN
),

-- Extracting unique combinations of Company / Account / Business Area (Division)
CTE_BUSINESS_COMBINATIONS AS (
    SELECT DISTINCT
        A.RBUKRS AS company_code,
        A.RACCT AS account_id,
        A.RBUSA AS business_area_id -- Division (RBUSA from ACDOCA)
    FROM ERP_RAW.ACDOCA AS A
    INNER JOIN CTE_CHART_OF_ACCOUNTS AS P 
        ON A.RBUKRS = P.company_code AND A.RACCT = P.account_id
    WHERE A.RLDNR <> '0E'
),

-- Monthly Raw Balances from ACDOCA
CTE_MONTHLY_BALANCES AS (
    SELECT
        RBUKRS AS company_code,
        RACCT AS account_id,
        RBUSA AS business_area_id,
        RIGHT(FISCYEARPER, 2) AS month_val,
        LEFT(FISCYEARPER, 4) AS year_val,
        SUM(HSL) AS monthly_amount
    FROM ERP_RAW.ACDOCA
    WHERE RLDNR <> '0E' AND LEFT(FISCYEARPER, 4) >= '2023'
    GROUP BY 1, 2, 3, 4, 5
),

-- Calculating Cumulative YTD (Year-To-Date) Values
CTE_FINAL_CALCULATION AS (
    SELECT
        M.year_val,
        M.month_val,
        M.company_code,
        M.business_area_id,
        M.account_id,
        COALESCE(B.monthly_amount, 0) AS periodic_amount,
        SUM(COALESCE(B.monthly_amount, 0)) OVER (
            PARTITION BY M.company_code, M.business_area_id, M.account_id, M.year_val
            ORDER BY TO_NUMBER(M.month_val)
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_ytd_amount
    FROM (
        SELECT * FROM CTE_BUSINESS_COMBINATIONS CROSS JOIN CTE_DATE_MATRIX
    ) M
    LEFT JOIN CTE_MONTHLY_BALANCES B
        ON M.company_code = B.company_code 
        AND M.account_id = B.account_id 
        AND M.business_area_id = B.business_area_id
        AND M.year_val = B.year_val
        AND M.month_val = B.month_val
)

-- Final Selection with formatting and master data joining
SELECT
    COA.chart_of_accounts_id,
    FC.year_val,
    FC.month_val,
    FC.company_code,
    COA.company_name,
    FC.business_area_id,
    FC.account_id,
    COA.account_description,
    ROUND(FC.cumulative_ytd_amount, 2) AS balance_amount,
    COA.synthetic_group_id,
    COA.synthetic_group_name,
    COA.account_group_id,
    COA.is_balance_sheet_flag,
    COA.is_reconciliation_account,
    COA.account_type
FROM CTE_FINAL_CALCULATION FC
LEFT JOIN CTE_CHART_OF_ACCOUNTS COA
    ON FC.account_id = COA.account_id AND FC.company_code = COA.company_code
ORDER BY 2, 3, 4, 6, 7;