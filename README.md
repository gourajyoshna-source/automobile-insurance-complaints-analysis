# Automobile Insurance Complaints Analysis .

**New York State auto insurers, 2009–2015 · MySQL · Power BI**

An end-to-end analysis of the New York State Department of Financial Services (DFS) annual automobile insurer complaint rankings. The project covers profiling and cleaning the data in SQL, investigating complaint and premium trends, and building a three-page Power BI dashboard on a star-schema model.

*Completed as part of my Data Analyst internship with DataMites (project CDACL-001).*

![Overview dashboard](images/dashboard_overview.png)

---

## Business questions

1. How often do the different complaint types occur, and how have they changed over time?
2. How have premiums moved, and how do they relate to complaint volume?
3. Which insurer would benefit most from operational improvement, and what does a comparison of five representative companies show?

## Key findings

| | |
|---|---|
| **−55%** | Total complaints fell from 6,808 (2009) to 3,043 (2015) |
| **+26%** | Premiums written grew from $9.71bn to $12.28bn |
| **−65%** | Complaints per $1M of premium fell from 0.701 to 0.248, and the trend holds on the balanced panel of 129 insurers |
| **~4×** | Allstate's complaints are upheld about four times as often as GEICO's (≈15.6% vs ≈3.4%) |
| **0.446** | Country-Wide Insurance had the worst average complaint ratio among insurers writing more than $50M, 3.3× the next worst |

- **The upheld rate has no trend.** It moves between 9.2% and 15.3% with no direction, even though total volume halved.
- **2014 is an anomaly.** Complaints rose 32% and then fell 32% the following year, with no matching movement in premiums. This is flagged as an open question.
- **Country-Wide turned itself around.** Its ratio deteriorated to a peak of 0.825 in 2013, then fell 78% by 2015 while premiums stayed flat.
- **The ratio is unreliable for small insurers.** Progressive Northern dropped 147 places in one year on only six complaints because its premium base had shrunk 99%. All company rankings therefore use a $50M premium threshold.
- **The biggest movers survive that filter.** Preferred Mutual rose from 107th to 4th while growing its premiums, and Nationwide Mutual fell from 1st to 122nd.

## Data quality work

Profiling 1,358 rows (219 insurers, filing years 2009–2016) turned up the following issues:

| Issue | How it was handled |
|---|---|
| **2016 is an exact duplicate of 2015** (158 matching rows, found with a self-join) | 2016 was dropped and every query is filtered to `Filing_Year <= 2015` |
| Six insurers changed name mid-period (e.g. AIG Property Casualty → Chartis) | NAIC number is used as the identity key |
| Unbalanced panel: only 129 of 219 insurers appear in every year | Trends were re-checked on the balanced subset |
| NAIC 34460 (AutoOne → Maidstone) has two separate rows in 2014, the year of the rename | Flagged, with both rows kept. Insurer counts use `COUNT(DISTINCT NAIC)` so the company is not counted twice |
| `FIELD11` and `FIELD12` are empty on every row | Dropped from the model |
| Integrity checks: no NULLs, and totals equal the sum of their components | Passed, so no fixes were needed |

## Approach

**SQL (MySQL 5.7)**
- Profiling, integrity and duplicate checks
- Aggregations for complaint mix, premium trends and per-company metrics
- MySQL 5.7 has no CTEs or window functions, so year-over-year rank movement is calculated with **self-joins on NAIC using an offset year** instead of `LAG()`
- [`modern_sql_version.sql`](sql/modern_sql_version.sql) rewrites the key queries for MySQL 8 using **CTEs and window functions** (`LAG`, `LEAD`, `RANK`, running `MAX() OVER`, and a named `WINDOW` clause), with results matching the originals

**Power BI**
- Star schema with `DimCompany` (219 rows) and `DimYear` (7 rows) linked to `Fact_Complaints` (1,200 rows) through one-to-many, single-direction relationships
- Eight DAX measures: Total Complaints, Upheld Complaints, Premiums, Upheld Rate, Complaints per $M, Avg Ratio, Company Count, and Premium YoY %. The YoY measure uses `VAR` with `SELECTEDVALUE`/`CALCULATE` because the year dimension holds integers rather than dates
- Every dashboard figure was validated against the SQL output

## Dashboard

| Company Deep Dive | Five Company Comparison |
|---|---|
| ![Company deep dive](images/dashboard_company_deep_dive.png) | ![Five company comparison](images/dashboard_five_company_comparison.png) |

1. **Overview:** market-level KPIs, premiums against complaints, and complaint mix by outcome, with a year slicer
2. **Company Deep Dive:** a slicer to pick any of the 219 insurers, with ratio and rank trends and a detail table
3. **Five Company Comparison:** Country-Wide, Nationwide Mutual, Preferred Mutual, GEICO General and Allstate, shown as multi-line trends and a heat-mapped matrix

## Recommendations

1. **Investigate the Country-Wide turnaround.** Whatever changed in 2013–14 could serve as a playbook for other high-ratio carriers.
2. **Apply a premium threshold to published rankings.** Small-book insurers produce extreme ratios that can mislead readers.
3. **Publish the upheld rate alongside the ratio.** It shows differences in dispute handling that neither raw counts nor the ratio reveal.

## Repository structure

```
├── sql/
│   ├── automobile_insurance_analysis.sql   # original analysis (MySQL 5.7)
│   └── modern_sql_version.sql              # key queries rewritten with CTEs and window functions (MySQL 8)
├── data/
│   ├── insurance_main.csv                  # cleaned fact table, 2009–2015 (1,200 rows)
│   └── five_company_comparison.csv         # comparison-set extract
├── powerbi/
│   └── automobile_insurance_dashboard.pbix
├── presentation/
│   ├── automobile_insurance_presentation.pdf
│   └── automobile_insurance_presentation.pptx
├── report/
│   ├── automobile_insurance_analysis_report.pdf
│   └── automobile_insurance_analysis_report.docx
└── images/                                 # dashboard screenshots
```

## How to use

- **SQL:** load `data/insurance_main.csv` into MySQL as `auto_table` and run the queries section by section.
- **Power BI:** open the `.pbix` in Power BI Desktop. If it asks, point the data source to the CSVs in `data/`.
- **Slides and report:** the PDFs preview directly on GitHub.

## Limitations

- The data contains no causal variables (claims handling, staffing, pricing, regulation), so every relationship described here is associative.
- Premium inflation partly confounds the complaints-per-$M metric.
- The $50M premium threshold is a judgment call, and a different cut-off would change the company lists.
- Complaint categories are DFS adjudication outcomes. Any change in how DFS classified complaints would look like a change in insurer behaviour.

## Tools

MySQL 5.7 · MySQL Workbench · Power BI Desktop (Power Query, DAX) · PowerPoint

---

**Jyoshna Goura** · Data Analyst · [GitHub](https://github.com/gourajyoshna-source) · gourajyoshna@gmail.com
