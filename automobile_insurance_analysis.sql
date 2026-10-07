-- =====================================================================
-- Automobile Insurance Complaints Analysis (NY DFS, 2009-2015)
-- Database : project_automobile_insurance   Table : auto_table
-- Engine   : MySQL 5.7.43 (no CTEs or window functions, so year-over-year
--            logic uses self-joins on NAIC with an offset year)
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. Data profiling
-- ---------------------------------------------------------------------

SHOW TABLES;
DESCRIBE auto_table;

SELECT COUNT(*) AS row_count FROM auto_table;
SELECT DISTINCT Filing_Year FROM auto_table ORDER BY 1;
SELECT COUNT(DISTINCT NAIC) AS insurers, COUNT(DISTINCT Company_Name) AS company_names FROM auto_table;
SELECT * FROM auto_table LIMIT 10;

-- Null check across analytical columns
SELECT
  SUM(Upheld_Complaints IS NULL)           AS null_upheld,
  SUM(Question_of_Fact_Complaints IS NULL) AS null_qof,
  SUM(Not_Upheld_Complaints IS NULL)       AS null_not_upheld,
  SUM(Premiums_Written IS NULL)            AS null_premiums,
  SUM(Ratio IS NULL)                       AS null_ratio,
  SUM(Filing_Year IS NULL)                 AS null_year
FROM auto_table;

-- Integrity: total must equal the sum of its three components
SELECT COUNT(*) AS mismatched_rows
FROM auto_table
WHERE Total_Complaints <> (Upheld_Complaints + Question_of_Fact_Complaints + Not_Upheld_Complaints);

-- Trailing empty columns left over from the CSV import
SELECT FIELD11, FIELD12, COUNT(*) AS n FROM auto_table GROUP BY 1, 2;


-- ---------------------------------------------------------------------
-- 2. Company coverage and identity
-- ---------------------------------------------------------------------

-- How many years each insurer appears in (unbalanced panel check)
SELECT years_present, COUNT(*) AS companies
FROM (
  SELECT NAIC, COUNT(DISTINCT Filing_Year) AS years_present
  FROM auto_table
  GROUP BY NAIC
) t
GROUP BY years_present
ORDER BY 1;

SELECT Filing_Year, COUNT(*) AS companies_that_year FROM auto_table GROUP BY 1 ORDER BY 1;

-- Insurers that changed name mid-period (NAIC is used as the identity key)
SELECT NAIC,
       COUNT(DISTINCT Company_Name) AS name_variants,
       GROUP_CONCAT(DISTINCT Company_Name SEPARATOR ' | ') AS names
FROM auto_table
GROUP BY NAIC
HAVING name_variants > 1;


-- ---------------------------------------------------------------------
-- 3. Duplicate-year check
-- Result: 2016 is an exact copy of 2015 (158 matching rows), so every
-- query from here on is restricted to Filing_Year <= 2015.
-- ---------------------------------------------------------------------

SELECT COUNT(*) AS identical_rows
FROM auto_table a
JOIN auto_table b
  ON a.NAIC = b.NAIC
 AND a.Total_Complaints = b.Total_Complaints
 AND a.Premiums_Written = b.Premiums_Written
 AND a.Ranking = b.Ranking
WHERE a.Filing_Year = 2015
  AND b.Filing_Year = 2016;

-- Pairwise sweep: is the duplication limited to 2015/2016?
SELECT a.Filing_Year AS year_a, b.Filing_Year AS year_b, COUNT(*) AS matches
FROM auto_table a
JOIN auto_table b
  ON a.NAIC = b.NAIC
 AND a.Total_Complaints = b.Total_Complaints
 AND a.Premiums_Written = b.Premiums_Written
 AND a.Ranking = b.Ranking
WHERE a.Filing_Year < b.Filing_Year
GROUP BY 1, 2
ORDER BY matches DESC;


-- ---------------------------------------------------------------------
-- 4. Complaint diagnostic
-- ---------------------------------------------------------------------

-- Complaint mix and upheld rate by year
SELECT Filing_Year,
       SUM(Upheld_Complaints)           AS upheld,
       SUM(Question_of_Fact_Complaints) AS qof,
       SUM(Total_Complaints)            AS total,
       ROUND(SUM(Upheld_Complaints) / SUM(Total_Complaints) * 100, 2) AS upheld_pct
FROM auto_table
WHERE Filing_Year <= 2015
GROUP BY 1
ORDER BY 1;

-- Top 20 insurers by complaint volume, with upheld rate
SELECT NAIC,
       MAX(Company_Name)     AS company,
       SUM(Total_Complaints) AS total,
       ROUND(SUM(Upheld_Complaints) / SUM(Total_Complaints) * 100, 2) AS upheld_pct
FROM auto_table
WHERE Filing_Year <= 2015
GROUP BY NAIC
ORDER BY total DESC
LIMIT 20;


-- ---------------------------------------------------------------------
-- 5. Premium trends
-- ---------------------------------------------------------------------

-- Market-wide premiums vs complaints
SELECT Filing_Year,
       ROUND(SUM(Premiums_Written), 2) AS total_premiums,
       SUM(Total_Complaints)           AS complaints,
       ROUND(SUM(Total_Complaints) / SUM(Premiums_Written), 3) AS complaints_per_million,
       COUNT(*)                        AS companies
FROM auto_table
WHERE Filing_Year <= 2015
GROUP BY 1
ORDER BY 1;

-- Robustness check: balanced panel of the 129 insurers present every year
SELECT a.Filing_Year,
       ROUND(SUM(a.Premiums_Written), 2) AS total_premiums,
       SUM(a.Total_Complaints)           AS complaints,
       ROUND(SUM(a.Total_Complaints) / SUM(a.Premiums_Written), 3) AS complaints_per_million
FROM auto_table a
JOIN (
  SELECT NAIC
  FROM auto_table
  WHERE Filing_Year <= 2015
  GROUP BY NAIC
  HAVING COUNT(DISTINCT Filing_Year) = 7
) core ON a.NAIC = core.NAIC
WHERE a.Filing_Year <= 2015
GROUP BY 1
ORDER BY 1;


-- ---------------------------------------------------------------------
-- 6. Rank movement (self-joins in place of LAG())
-- ---------------------------------------------------------------------

-- Largest year-over-year rank swings
SELECT a.Company_Name,
       a.Filing_Year,
       a.Ranking,
       b.Ranking             AS prior_rank,
       b.Ranking - a.Ranking AS improvement
FROM auto_table a
JOIN auto_table b
  ON a.NAIC = b.NAIC
 AND b.Filing_Year = a.Filing_Year - 1
WHERE a.Filing_Year <= 2015
ORDER BY ABS(b.Ranking - a.Ranking) DESC
LIMIT 20;

-- First-to-last movement, 2009 vs 2015
SELECT f.Company_Name,
       f.Ranking             AS rank_2009,
       l.Ranking             AS rank_2015,
       f.Ranking - l.Ranking AS total_improvement
FROM auto_table f
JOIN auto_table l
  ON f.NAIC = l.NAIC
 AND f.Filing_Year = 2009
 AND l.Filing_Year = 2015
ORDER BY ABS(f.Ranking - l.Ranking) DESC
LIMIT 20;

-- Sanity check: Progressive Northern fell 147 places in one year
SELECT Filing_Year, Ranking, Ratio, Total_Complaints, Premiums_Written
FROM auto_table
WHERE NAIC = 38628 AND Filing_Year <= 2015
ORDER BY Filing_Year;

-- Movers filtered to insurers writing > $50M in both 2009 and 2015
-- (removes rank swings caused by a collapsing premium base)
SELECT f.Company_Name,
       f.Ranking             AS rank_2009,
       l.Ranking             AS rank_2015,
       f.Ranking - l.Ranking AS improvement,
       ROUND(f.Premiums_Written, 1) AS prem_2009,
       ROUND(l.Premiums_Written, 1) AS prem_2015
FROM auto_table f
JOIN auto_table l
  ON f.NAIC = l.NAIC
 AND f.Filing_Year = 2009
 AND l.Filing_Year = 2015
WHERE f.Premiums_Written > 50
  AND l.Premiums_Written > 50
ORDER BY ABS(f.Ranking - l.Ranking) DESC
LIMIT 15;


-- ---------------------------------------------------------------------
-- 7. Improvement candidate
-- ---------------------------------------------------------------------

-- Worst average complaint ratio among insurers averaging > $50M premiums
SELECT NAIC,
       MAX(Company_Name)       AS company,
       ROUND(AVG(Ratio), 4)    AS avg_ratio,
       SUM(Total_Complaints)   AS complaints,
       SUM(Upheld_Complaints)  AS upheld,
       ROUND(SUM(Upheld_Complaints) / SUM(Total_Complaints) * 100, 2) AS upheld_pct,
       ROUND(AVG(Premiums_Written), 2) AS avg_premiums,
       COUNT(*)                AS years_present
FROM auto_table
WHERE Filing_Year <= 2015
GROUP BY NAIC
HAVING avg_premiums > 50
ORDER BY avg_ratio DESC
LIMIT 15;

-- Country-Wide Insurance Company (NAIC 10839) trajectory
SELECT Filing_Year, Ratio, Total_Complaints, Upheld_Complaints, Premiums_Written, Ranking
FROM auto_table
WHERE NAIC = 10839 AND Filing_Year <= 2015
ORDER BY Filing_Year;


-- ---------------------------------------------------------------------
-- 8. Five-company comparison set and Power BI exports
-- ---------------------------------------------------------------------

-- Look up NAIC codes for the comparison set
SELECT DISTINCT NAIC, Company_Name
FROM auto_table
WHERE Company_Name LIKE '%Nationwide Mutual%'
   OR Company_Name LIKE '%Preferred Mutual%';

-- Export -> data/five_company_comparison.csv
-- Country-Wide, Nationwide Mutual, Preferred Mutual, GEICO General, Allstate
SELECT NAIC, Company_Name, Filing_Year, Ranking, Ratio,
       Upheld_Complaints, Question_of_Fact_Complaints, Not_Upheld_Complaints,
       Total_Complaints, Premiums_Written
FROM auto_table
WHERE NAIC IN (10839, 23787, 15024, 35882, 19232)
  AND Filing_Year <= 2015
ORDER BY Company_Name, Filing_Year;

-- Export -> data/insurance_main.csv (fact table for the Power BI model)
SELECT NAIC, Company_Name, Filing_Year, Ranking, Ratio,
       Upheld_Complaints, Question_of_Fact_Complaints, Not_Upheld_Complaints,
       Total_Complaints, Premiums_Written
FROM auto_table
WHERE Filing_Year <= 2015
ORDER BY NAIC, Filing_Year;
