# Cart Abandonment Pattern Analysis

An analysis of about 109.6 million e-commerce events (October–November 2019) to find where shoppers drop off, how much value is at stake, and what a product team should look at first.

**Tools:** Python (Pandas) · PostgreSQL · Power BI

<img width="1196" height="672" alt="Dashboard screenshot" src="https://github.com/user-attachments/assets/903eae68-f3bb-4a80-ad60-5d55839bf202" />



## Summary

- **61.99%** of carted items were not purchased in the same session.
- These items are worth an estimated **₹4,548 crore** (about $489.8 million).
- **Electronics** accounts for about **71%** of that value.
- Only **3.84%** of viewed items were added to the cart.

## Business question

Where are customers dropping off most, and what should the product team fix first?

## Data

| | |
|---|---|
| Source | [REES46 multi-category store event data (Kaggle)](https://www.kaggle.com/datasets/mkechinov/ecommerce-behavior-data-from-multi-category-store) |
| Period | 1 October to 30 November 2019 (UTC) |
| Raw events | 109,950,743 |
| Events after cleaning | 109,563,336 |
| Event types | `view`, `cart`, `purchase` |

The raw data is not included in this repository because of its size.

## Approach

1. **Clean (Pandas):** profiled a sample, then processed both months in chunks of 1 million rows.
2. **Model (PostgreSQL):** collapsed the event log into one row per session and product (69,564,120 rows), with flags for viewed, carted and purchased.
3. **Analyse (PostgreSQL):** measured conversion, abandonment and abandoned value by category, price band, hour and month.
4. **Visualise (Power BI):** built DAX measures and a one-page dashboard on a 3,603-row summary table.

### Cleaning rules

- Removed rows with no session ID or with a price of 0 or less. The latter included 4,558 cart and purchase events.
- Removed exact duplicate rows, assuming they were repeated logs.
- Labelled missing category and brand values as `unknown`.

## Metric definitions

| Term | Definition |
|---|---|
| Item | One product within one session |
| Abandoned item | Carted but not purchased in the same session |
| Abandonment rate | Abandoned items ÷ carted items |
| View-to-cart rate | Viewed-and-carted items ÷ viewed items |
| Abandoned value | Price of abandoned items, one unit each, at ₹92.86 per USD (Google, 25 December 2026) |

## Findings

### Core funnel

| Metric | Value |
|---|---|
| Viewed items | 69,545,822 |
| Carted items | 2,678,516 |
| Carted and purchased | 1,018,015 |
| Abandoned items | 1,660,501 |
| Cart-to-purchase rate | 38.01% |
| Purchased items with no cart event | 34.25% |

### Category

| Category | Abandonment rate | Abandoned value (₹ crore) |
|---|---|---|
| Electronics | 56.73% | 3,246 |
| Unknown | 69.39% | 514 |
| Appliances | 65.34% | 366 |
| Computers | 67.09% | 279 |

Electronics has a lower abandonment rate than these categories but far more money at stake.

### Price, time and month

- Items priced **$200–1,000** hold about **59%** of abandoned value.
- The abandonment rate stays near 61% for items from $50 to $1,000, and is 58.53% from $1,000 to $2,000.
- By hour (UTC), the rate is highest at 01:00 (**81.88%**) and lowest at 12:00 (**55.26%**).
- The rate rose from **51.46%** in October to **65.22%** in November. The cause has not been verified.

## Recommendations

| Priority | Action | Metric to track |
|---|---|---|
| 1 | Test a simpler cart-to-purchase flow for electronics, starting with $200–1,000 items | Electronics cart-to-purchase rate (now 43.27%) |
| 2 | Investigate purchases with no cart event (Buy Now or missing tracking) | Purchases without cart % |
| 3 | Fix category tagging, as about 24% of carted items are `unknown` | Share of carted items with no category |

These are hypotheses to test. The data shows where and when abandonment happens, not why.

## Limitations

- There is no device, payment or address data, so device patterns and later checkout steps could not be analysed.
- A purchase made in a later session still counts as abandoned in the earlier one.
- The flags do not check the order of events.
- The hour is when the session first touched the product, not necessarily when it was carted.
- There is no quantity column, so abandoned value is an estimate and not confirmed lost revenue.
- Duplicates split across cleaning chunks were not re-checked. Repeated rows do not change the funnel flags.
- In the dashboard funnel, "Carted" counts items that were viewed and carted.
