-- =====================================================================
-- Automobile Insurance Complaints Analysis: MySQL 8 rewrite
--
-- The original analysis (automobile_insurance_analysis.sql) ran on
-- MySQL 5.7, which has no CTEs or window functions, so rank movement
-- was computed with self-joins. This file rewrites the key queries
-- with CTEs and window functions (LAG, LEAD, RANK, MAX OVER). Results
-- match the original queries.
--
-- Requires MySQL 8.0+ (also runs on PostgreSQL / SQL Server with
-- minor syntax changes).
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. Duplicate-year detection
-- Compares each insurer's row with its previous year using LAG(),
-- instead of a self-join across every pair of years.
-- ---------------------------------------------------------------------
WITH yearly AS (
  SELECT NAIC,
         Filing_Year,
         Total_Complaints,
         Premiums_Written,
         Ranking,
         LAG(Filing_Year)      OVER w AS prev_year,
         LAG(Total_Complaints) OVER w AS prev_complaints,
         LAG(Premiums_Written) OVER w AS prev_premiums,
         LAG(Ranking)          OVER w AS prev_ranking
  FROM auto_table
  WINDOW w AS (PARTITION BY NAIC ORDER BY Filing_Year)
)
SELECT prev_year, Filing_Year, COUNT(*) AS identical_rows
FROM yearly
WHERE Total_Complaints = prev_complaints
  AND Premiums_Written = prev_premiums
  AND Ranking          = prev_ranking
GROUP BY prev_year, Filing_Year
ORDER BY identical_rows DESC;


-- Related check: any insurer listed more than once in the same year?
-- Finds NAIC 34460 (AutoOne -> Maidstone) with two separate 2014 rows.
WITH counts AS (
  SELECT NAIC, Filing_Year, Company_Name,
         COUNT(*) OVER (PARTITION BY NAIC, Filing_Year) AS rows_that_year
  FROM auto_table
  WHERE Filing_Year <= 2015
)
SELECT NAIC, Filing_Year, Company_Name, rows_that_year
FROM counts
WHERE rows_that_year > 1;


-- ---------------------------------------------------------------------
-- 2. Market trend with year-over-year change
-- Surfaces the 2014 spike (+32%) and reversal (-32%) in one query.
-- ---------------------------------------------------------------------
WITH market AS (
  SELECT Filing_Year,
         SUM(Total_Complaints)  AS complaints,
         SUM(Upheld_Complaints) AS upheld,
         SUM(Premiums_Written)  AS premiums
  FROM auto_table
  WHERE Filing_Year <= 2015
  GROUP BY Filing_Year
)
SELECT Filing_Year,
       complaints,
       ROUND(upheld * 100.0 / complaints, 2) AS upheld_pct,
       ROUND(premiums, 2)                    AS premiums_m,
       ROUND(complaints / premiums, 3)       AS complaints_per_million,
       ROUND((complaints - LAG(complaints) OVER (ORDER BY Filing_Year)) * 100.0
             / LAG(complaints) OVER (ORDER BY Filing_Year), 1) AS complaints_yoy_pct,
       ROUND((premiums - LAG(premiums) OVER (ORDER BY Filing_Year)) * 100.0
             / LAG(premiums) OVER (ORDER BY Filing_Year), 1)   AS premiums_yoy_pct
FROM market
ORDER BY Filing_Year;


-- ---------------------------------------------------------------------
-- 3. Balanced-panel robustness check
-- Same trend, restricted to the 129 insurers present in all 7 years.
-- ---------------------------------------------------------------------
WITH base AS (
  SELECT *
  FROM auto_table
  WHERE Filing_Year <= 2015
),
core AS (
  SELECT NAIC
  FROM base
  GROUP BY NAIC
  HAVING COUNT(DISTINCT Filing_Year) = 7
)
SELECT b.Filing_Year,
       COUNT(DISTINCT b.NAIC)            AS insurers,
       ROUND(SUM(b.Premiums_Written), 2) AS total_premiums,
       SUM(b.Total_Complaints)           AS complaints,
       ROUND(SUM(b.Total_Complaints) / SUM(b.Premiums_Written), 3) AS complaints_per_million
FROM base b
JOIN core c ON c.NAIC = b.NAIC
GROUP BY b.Filing_Year
ORDER BY b.Filing_Year;


-- ---------------------------------------------------------------------
-- 4. Year-over-year rank movement
-- LAG() replaces the self-join on NAIC with an offset year.
-- ---------------------------------------------------------------------
WITH ranked AS (
  SELECT Company_Name,
         NAIC,
         Filing_Year,
         Ranking,
         Premiums_Written,
         LAG(Ranking)     OVER (PARTITION BY NAIC ORDER BY Filing_Year) AS prior_rank,
         LAG(Filing_Year) OVER (PARTITION BY NAIC ORDER BY Filing_Year) AS prior_year
  FROM auto_table
  WHERE Filing_Year <= 2015
)
SELECT Company_Name,
       Filing_Year,
       prior_rank,
       Ranking,
       prior_rank - Ranking AS improvement,
       ROUND(Premiums_Written, 2) AS premiums_m
FROM ranked
WHERE prior_year = Filing_Year - 1          -- consecutive years only
ORDER BY ABS(prior_rank - Ranking) DESC
LIMIT 20;


-- ---------------------------------------------------------------------
-- 5. 2009 -> 2015 movers, filtered to insurers > $50M in both years
-- Conditional aggregation pivots the two years onto one row.
-- ---------------------------------------------------------------------
WITH endpoints AS (
  SELECT NAIC,
         MAX(Company_Name) AS company,
         MAX(CASE WHEN Filing_Year = 2009 THEN Ranking END)          AS rank_2009,
         MAX(CASE WHEN Filing_Year = 2015 THEN Ranking END)          AS rank_2015,
         MAX(CASE WHEN Filing_Year = 2009 THEN Premiums_Written END) AS prem_2009,
         MAX(CASE WHEN Filing_Year = 2015 THEN Premiums_Written END) AS prem_2015
  FROM auto_table
  WHERE Filing_Year IN (2009, 2015)
  GROUP BY NAIC
)
SELECT company,
       rank_2009,
       rank_2015,
       rank_2009 - rank_2015 AS improvement,
       ROUND(prem_2009, 1)   AS prem_2009,
       ROUND(prem_2015, 1)   AS prem_2015,
       ROUND((prem_2015 - prem_2009) * 100.0 / prem_2009, 1) AS premium_change_pct
FROM endpoints
WHERE prem_2009 > 50
  AND prem_2015 > 50
ORDER BY ABS(rank_2009 - rank_2015) DESC
LIMIT 15;


-- ---------------------------------------------------------------------
-- 6. Improvement candidate
-- RANK() orders insurers by average ratio; LEAD() shows how far each
-- one sits above the next (Country-Wide: 3.3x the next worst).
-- ---------------------------------------------------------------------
WITH company_stats AS (
  SELECT NAIC,
         MAX(Company_Name)      AS company,
         AVG(Ratio)             AS avg_ratio,
         SUM(Total_Complaints)  AS complaints,
         SUM(Upheld_Complaints) AS upheld,
         AVG(Premiums_Written)  AS avg_premiums
  FROM auto_table
  WHERE Filing_Year <= 2015
  GROUP BY NAIC
  HAVING AVG(Premiums_Written) > 50
)
SELECT RANK() OVER (ORDER BY avg_ratio DESC)  AS worst_rank,
       company,
       ROUND(avg_ratio, 4)                    AS avg_ratio,
       ROUND(avg_ratio / LEAD(avg_ratio) OVER (ORDER BY avg_ratio DESC), 2) AS times_next_worst,
       complaints,
       ROUND(upheld * 100.0 / complaints, 2)  AS upheld_pct,
       ROUND(avg_premiums, 2)                 AS avg_premiums_m
FROM company_stats
ORDER BY avg_ratio DESC
LIMIT 10;


-- ---------------------------------------------------------------------
-- 7. Country-Wide trajectory: distance from its own peak
-- A running MAX() shows deterioration to 2013, then the 78% recovery.
-- ---------------------------------------------------------------------
SELECT Filing_Year,
       Ratio,
       Total_Complaints,
       Upheld_Complaints,
       Premiums_Written,
       Ranking,
       MAX(Ratio) OVER (ORDER BY Filing_Year) AS peak_ratio_to_date,
       ROUND((Ratio - MAX(Ratio) OVER (ORDER BY Filing_Year)) * 100.0
             / MAX(Ratio) OVER (ORDER BY Filing_Year), 1) AS pct_below_peak
FROM auto_table
WHERE NAIC = 10839
  AND Filing_Year <= 2015
ORDER BY Filing_Year;


-- ---------------------------------------------------------------------
-- 8. Upheld rate among the 20 highest-volume insurers
-- Shows the GEICO (~3-4%) vs Allstate (~16-19%) gap.
-- ---------------------------------------------------------------------
WITH volume AS (
  SELECT NAIC,
         MAX(Company_Name)      AS company,
         SUM(Total_Complaints)  AS complaints,
         SUM(Upheld_Complaints) AS upheld
  FROM auto_table
  WHERE Filing_Year <= 2015
  GROUP BY NAIC
),
top20 AS (
  SELECT *,
         RANK() OVER (ORDER BY complaints DESC) AS volume_rank
  FROM volume
)
SELECT volume_rank,
       company,
       complaints,
       upheld,
       ROUND(upheld * 100.0 / complaints, 2) AS upheld_pct,
       RANK() OVER (ORDER BY upheld * 1.0 / complaints DESC) AS upheld_rate_rank
FROM top20
WHERE volume_rank <= 20
ORDER BY volume_rank;
