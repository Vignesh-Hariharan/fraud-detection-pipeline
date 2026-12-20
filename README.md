# Fraud Detection Pipeline

[![CI](https://github.com/Vignesh-Hariharan/fraud-detection-pipeline/actions/workflows/ci.yml/badge.svg)](https://github.com/Vignesh-Hariharan/fraud-detection-pipeline/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Python 3.11+](https://img.shields.io/badge/Python-3.11%2B-3776AB.svg)](https://www.python.org/)
[![Snowflake](https://img.shields.io/badge/Snowflake-29B5E8.svg)](https://www.snowflake.com/)
[![dbt](https://img.shields.io/badge/dbt-FF694B.svg)](https://www.getdbt.com/)
[![Cortex ML](https://img.shields.io/badge/Snowflake-Cortex%20ML-29B5E8.svg)](https://docs.snowflake.com/en/guides-overview-ml-functions)

An end-to-end ML pipeline for detecting fraudulent credit card transactions using Snowflake, dbt, and Python.

The 5-feature baseline scored as well as the 15-feature model. Tracing why turned
up leaky features: customer aggregates computed over the full dataset, a merchant
fraud rate built from the label itself, and ID columns passed into Cortex. The
baseline carried some of the same problems, so the comparison couldn't say which
features actually helped. V2 rebuilds the leaky aggregations from prior rows only
and measures what changes. Walkthrough in [Key Learnings](#key-learnings).

## Project Context

- Complete data pipeline from raw data to predictions (1.3M Kaggle transactions)
- Modern data stack: Snowflake, dbt, Python, Snowflake Cortex ML
- Iterative feature engineering: built in two phases, then compared results
- Automated Slack alerting for high-risk transactions

## What This Pipeline Does

1. Loads 1.3M transaction records from Kaggle into Snowflake
2. Engineers 15 features using dbt (amount patterns, velocity, time, location)
3. Trains a classification model using Snowflake Cortex ML
4. Scores transactions and assigns risk levels
5. Sends Slack alerts for high-risk transactions

## Architecture

<p align="center">
  <img src="docs/images/architecture.svg" alt="Architecture: V1 loads Kaggle transactions to Snowflake, builds features in dbt, trains and scores with Cortex ML and alerts on Slack behind fail-fast gates; V2 rebuilds the features leaky and point-in-time in DuckDB and trains the same model on both" width="100%"/>
</p>

## Design decisions

- **Features in dbt, model in Cortex.** Features are versioned SQL with tests,
  next to the data, and Cortex trains inside Snowflake so nothing is exported to
  train. The trade-off is limited tuning: Cortex runs with its defaults.
- **Time-based split, not random.** Fraud patterns drift, and a random split lets
  the model learn from the future. The SQL trains on transactions before
  2020-03-01 and scores from that date on.
- **Feature groups added in stages.** Five features, then velocity, then customer
  and time, then the rest, each scored against the last. Comparing those runs is
  what exposed the leakage.
- **Fail-fast runner.** A failed dbt test, duplicate transaction IDs or an empty
  prediction table stops `run_pipeline.py` before anything reaches Slack. A wrong
  alert costs more than a late one.
- **High alert threshold.** Only `p(fraud) >= 0.9` is posted, favoring precision
  for a channel a person reads; lower bands stay in the table for review.
- **Leakage measured, not just described.** V2 rebuilds the leaky features with
  expanding windows over prior rows (ties broken by transaction ID so reruns
  match) and trains the same model on both versions. It runs on DuckDB, so anyone
  can reproduce it without Snowflake.

What I'd change for production: build the point-in-time features in dbt as
incremental models on transaction time, compute merchant rates only from labels
old enough to have settled, ingest with Snowpipe, record each training run in the
model registry, and monitor score drift.

## Tech Stack

- **Data Warehouse**: Snowflake
- **Transformation**: dbt
- **Language**: Python 3.11
- **ML**: Snowflake Cortex ML
- **Alerting**: Slack webhooks
- **Testing**: pytest + dbt tests

## Dataset

Using the **Kaggle Credit Card Fraud Detection Dataset**:
- **Creator**: [Kartik Shenoy](https://www.kaggle.com/kartik2112)
- **Source**: https://www.kaggle.com/datasets/kartik2112/fraud-detection
- 1.3M transactions from 2019-2020
- ~0.5–0.6% fraud rate (imbalanced)
- Simulated data for education/research
- Generated using [Sparkov Data Generation](https://github.com/namebrandon/Sparkov_Data_Generation) tool by Brandon Harris

## Features

### Phase 1 (10 features)
- **Amount**: transaction_amount, customer_avg_amount, amount_z_score
- **Velocity**: txns_last_24h, txns_last_7d, minutes_since_last_txn
- **Time**: hour_of_day, is_weekend
- **Customer**: customer_age, merchant_category

### Phase 2 (5 features)
- distance_from_home_km
- is_new_max_amount
- merchant_fraud_rate
- is_late_night
- account_age_days

See `docs/FEATURE_NOTES.md` for rationale and implementation details.

## Quick Start

The leakage study (V2) runs locally with no accounts. Python 3.11; it downloads
`fraudTrain.csv` (266 MB) from HuggingFace on the first run and takes under a
minute after that:

```bash
git clone https://github.com/Vignesh-Hariharan/fraud-detection-pipeline.git
cd fraud-detection-pipeline
python -m venv venv && source venv/bin/activate
pip install -r v2/requirements.txt
python v2/leakage_experiment.py   # prints the comparison, writes v2/results.csv
```

The Snowflake pipeline (V1) needs the accounts below.

### 1. Prerequisites

- Python 3.11
- Snowflake account (free trial works)
- Kaggle account (Snowflake load only)
- Slack workspace (optional)

### 2. Installation

```bash
git clone https://github.com/Vignesh-Hariharan/fraud-detection-pipeline.git
cd fraud-detection-pipeline

python -m venv venv
source venv/bin/activate  # Windows: venv\Scripts\activate

pip install -r requirements.txt
```

### 3. Configuration

Set up Kaggle credentials:
```bash
mkdir -p ~/.kaggle
# Download kaggle.json from https://www.kaggle.com/settings/account
mv ~/Downloads/kaggle.json ~/.kaggle/
chmod 600 ~/.kaggle/kaggle.json
```

Set up environment variables:
```bash
cp .env.example .env
# Edit .env with your credentials
```

### 4. Initialize Snowflake

Run setup scripts in Snowflake console:
```sql
-- Execute sql/01_setup_snowflake.sql
-- Execute sql/02_setup_rbac.sql (optional)
```

### 5. Load Data

```bash
python -m scripts.load_data
```

Expected: ~1.3M rows loaded, fraud rate ~0.5–0.6%

### 6. Run dbt Models

```bash
cd dbt_project
cp profiles.yml.example ~/.dbt/profiles.yml
# Edit ~/.dbt/profiles.yml if needed

dbt run
dbt test
```

### 7. Train Models (Iterative)

```bash
# Train baseline
# Execute ml/baseline_model.sql in Snowflake

# Train full model
# Execute ml/train_model.sql in Snowflake

# Train experiments (its comparison queries need the full model)
# Execute ml/experiments.sql in Snowflake

# Compare all models
python -m scripts.compare_models
```


### 8. Generate Predictions

```bash
# Execute ml/generate_predictions.sql in Snowflake
```

### 9. Evaluate Model

```bash
python -m scripts.evaluate_model
```

### 10. Send Alerts (Optional)

```bash
# Test mode
python -m scripts.slack_alert --dry-run

# Send actual alerts
python -m scripts.slack_alert
```

## Model comparison

Measured end to end on Snowflake in December 2026: 1,296,675 transactions loaded,
dbt build with all 21 tests passing, four Cortex models trained on transactions
before 2020-03-01 and scored on the 271,832 transactions from that date on. Default
0.5 threshold.

```
Model                     Features    Precision    Recall       F1
--------------------------------------------------------------------------------
BASELINE                  5           81.1%        70.9%        75.6%
EXP2 (+ velocity)         8           75.4%        75.5%        75.5%
EXP3 (+ customer/time)    12          48.6%        76.7%        59.5%
FULL (all features)       15          75.3%        75.9%        75.6%
```

Adding features did not beat the five-feature baseline on F1, and EXP3 lost a lot
of precision. My guess for EXP3 is `account_age_days`: it only grows over time, so
every test value is larger than anything seen in training. I haven't tested that.
Cortex training is not seeded, so a rerun moves these numbers by a few points; a
second run of the full feature set gave 78% precision and 79% recall.

The first version of this project reported higher numbers (around 75–83% across
the board). Those were Cortex's own holdout scores, not a date split, and every
training table also included `transaction_id`, `customer_id` and the timestamp.
Passing those in was the biggest problem in the project: Cortex derives calendar
features from the timestamp, and every test date falls after the training dates.
Scored on the date split, the full model with those columns flagged 49,370
transactions to catch 981 frauds (2% precision). Without them it flags about 1,600
for roughly 1,250 caught.

## Project Structure

```
fraud-detection-pipeline/
├── config/                          # Snowflake config templates
├── data/                            # Dataset location
│   ├── sample_transactions.csv      # Sample for inspection
│   └── DATA_DICTIONARY.md           # Dataset documentation
├── dbt_project/                     # dbt transformation layer
│   ├── models/
│   │   ├── staging/                 # Clean raw data
│   │   ├── intermediate/            # Feature engineering
│   │   ├── marts/                   # Final tables
│   │   └── schema.yml               # dbt tests
├── docs/                            # Documentation
│   ├── FEATURE_NOTES.md             # Feature engineering rationale
│   └── images/                      # Screenshots
├── ml/                              # ML training and scoring
│   ├── train_model.sql              # Cortex ML training
│   ├── generate_predictions.sql     # Score test set
│   └── evaluate_model.sql           # Performance queries
├── scripts/                         # Python utilities
│   ├── load_data.py                 # Kaggle → Snowflake loader
│   ├── slack_alert.py               # Alert system
│   ├── evaluate_model.py            # Model evaluation
│   ├── run_pipeline.py              # End-to-end orchestration
│   └── utils/                       # Shared utilities
├── sql/                             # Database setup
│   ├── 01_setup_snowflake.sql       # Create database/schemas
│   └── 02_setup_rbac.sql            # Role-based access
├── tests/                           # Python tests
├── v2/                              # Point-in-time leakage experiment
└── requirements.txt                 # Dependencies
```

## Running the Full Pipeline

Automated execution:
```bash
python -m scripts.run_pipeline
```

This runs:
1. dbt transformations
2. Data quality checks
3. Prediction generation
4. Alert system

Can be scheduled with cron:
```bash
# Run daily at 6 AM
0 6 * * * cd /path/to/project && ./venv/bin/python -m scripts.run_pipeline
```

## Slack Alerts

The pipeline automatically alerts on CRITICAL risk transactions (90%+ fraud confidence).

### Example Alert

![Slack Alert Example](docs/images/slack_alert_example.png)

From an early run that scored June 2020 rows, which were inside the training period
at the time, so the 100% probabilities reflect the leaky features rather than real
performance.

### How It Works

1. **Query high-risk transactions** from Snowflake
2. **Format alert message** with transaction details
3. **Send to Slack** via webhook
4. **Includes**: Transaction ID, amount, probability, timestamp

### Run Alert Script

```bash
# Preview what would be sent (no actual alert)
python -m scripts.slack_alert --limit 5 --dry-run

# Send actual alert for top 5 critical transactions
python -m scripts.slack_alert --limit 5
```

### Production Considerations

This demo uses batch processing on historical data. In production, you would:
- Integrate with streaming data (Kafka, Snowpipe)
- Trigger alerts in real-time as transactions occur
- Add limits to prevent sending too many alerts (which people start to ignore)
- Include investigation links and action buttons

## Key Learnings

### The Main Finding: Why the 15-feature model lost

The 15-feature model did no better than the 5-feature baseline. Investigating why revealed three compounding problems:

1. **Point-in-time leakage.** `customer_avg_amount`, `amount_z_score`, and `is_different_city` (which compares against the customer's most common city) were computed in dbt over the *full* dataset before the train/test split. Training rows could therefore see statistics that included later transactions. The velocity features use preceding windows and were fine. `is_different_city` also turned out to be close to constant: in this dataset `city` is the cardholder's address, not where the purchase happened, so it differed for only 21 of 943 cards. The pipeline now uses `distance_from_home_km`, the distance from the cardholder's address to the merchant.
2. **Label-derived input.** `merchant_fraud_rate` is computed directly from the fraud label column across the full dataset. This means the model trained on a variable that already encodes the answer for some rows.
3. **ID columns passed to Cortex.** Every training table included `transaction_id`, and the full model also had `customer_id` and the timestamp. Measured on the date split, this was the most damaging of the three: the full model's precision was 2% with them and 75% without them. The training tables now leave them out.

A production version would compute all aggregations point-in-time over the training window only, exclude ID columns, and compute merchant risk rates on training rows only. These are standard safeguards that this project skipped on the first pass. Looking into why the larger model didn't beat the baseline is what surfaced them.

### What Worked
- **Iterative approach**: Starting simple and adding features incrementally
- **Time-based split**: The SQL trains on transactions before March 2020 and scores March 2020 onward. The first version used an October 2020 cutoff, past the end of `fraudTrain.csv`, which left nothing to score; V2 uses an 80/20 time split
- **Feature comparison**: It didn't isolate which features helped, but it exposed the leakage
- **Finding the right cutoff**: Testing different confidence thresholds for fraud flagging
- **dbt for features**: SQL-based feature engineering is fast, readable, and testable

### V2: the point-in-time correct version, and what it actually changed

Rather than leave the leakage as a note, [`v2/leakage_experiment.py`](v2/leakage_experiment.py)
rebuilds the leaked features two ways on 1,048,575 rows from the HuggingFace
`fraudTrain.csv`. That count is Excel's row limit; the mirror is truncated
there, so V2 ran on the first ~1.05M rows. Both versions use the same file, so
the comparison is like-for-like. The Sparkov source is listed as ~1.3M. Features
are built once the original way (aggregates over the whole dataset) and once
point-in-time (expanding windows that see only prior transactions). It trains
the same model on each with an 80/20 time-based split. It runs locally on
DuckDB + scikit-learn; no Snowflake needed.

Measured on the held-out later period, flagging the top 1% of transactions by risk:

| Metric | Leaky (V1) | Point-in-time (V2) |
| --- | ---: | ---: |
| ROC-AUC | 0.911 | 0.934 |
| Average precision | 0.455 | 0.508 |
| Precision @ top 1% | 0.393 | 0.407 |
| Recall @ top 1% | 0.721 | 0.746 |

The point-in-time features do better on every metric, most clearly on average
precision (0.508 vs 0.455). Leakage usually flatters a model, so this needs a
reason. My best guess: a customer's whole-dataset average blends in spending from
later months, so in the held-out period it describes them less well than an
average of what they had actually spent so far. The label leak through
`merchant_fraud_rate` is small here, because it averages across ~700 dense
merchants and one row moves its merchant's rate by ~0.07%. Both are hypotheses;
the experiment measures the gap, not its cause.

An earlier version of this table showed a mixed result. That run built hour,
weekday and customer age from `unix_time`, which in this file sits about seven
years before the real transaction dates and was being read in local time, so
those features were wrong for every row. V2 now takes calendar features from
`trans_date_trans_time` and keeps `unix_time` only for ordering and gaps.

The takeaway is the discipline, not the delta: computing `customer_avg_amount`,
`amount_z_score`, and `merchant_fraud_rate` over prior rows only is what makes the
reported numbers the ones you can actually reproduce in production. The velocity
features (`txns_last_24h`, `txns_last_7d`) were already point-in-time and are left
unchanged. V2 leaves out `distance_from_home_km` and `merchant_category` rather than
rebuilding them.

Two limits. V2 treats a transaction's fraud label as known as soon as the next
transaction happens; in practice chargebacks take days or weeks, so a production
merchant rate would only use labels old enough to have settled. And V1 and V2
differ in engine, model, feature set and split, so the V1 table above and this one
aren't a direct comparison. The V2 table compares leaky and point-in-time features
under the same setup.

Run it:

```bash
pip install -r v2/requirements.txt
python v2/leakage_experiment.py   # downloads the data, prints the table, writes v2/results.csv
```

## Limitations

This is a portfolio project, not production-ready. Known limitations:

1. **Batch processing only** - no real-time scoring
2. **No performance tracking** - model accuracy could get worse over time (as fraud patterns change) without us noticing
3. **Limited ML tuning** - using Cortex defaults
4. **Simulated data** - patterns may differ from real fraud
5. **No orchestration** - manual execution or basic scheduling
6. **Limited testing** - happy path focused
7. **Feature engineering** - the original Snowflake features leaked; the
   point-in-time correct rebuild and its measured impact are in
   [Key Learnings](#key-learnings) and [`v2/`](v2/leakage_experiment.py). The V1
   Snowflake pipeline was re-run end to end in December 2026 with the corrected
   date split, but its dbt features still use whole-dataset aggregates.


## Security Note

All credentials are stored in:
- `.env` file (git-ignored)
- Environment variables
- `config/*.yml` files (git-ignored)

Never commit:
- `.env`
- `config/snowflake_config.yml`
- `dbt_project/profiles.yml`
- Kaggle credentials

Use the `.example` template files instead.

## Testing

Run Python tests:
```bash
pytest tests/
```

Run dbt tests:
```bash
cd dbt_project
dbt test
```

## Documentation

- `docs/FEATURE_NOTES.md` - Feature engineering rationale and implementation
- Dataset: [Kaggle Credit Card Fraud Detection](https://www.kaggle.com/datasets/kartik2112/fraud-detection)

## Future Enhancements

Priority improvements for production:
1. Real-time scoring with Snowpipe and Tasks
2. Automated model retraining pipeline
3. Track model performance over time and get alerts when accuracy drops
4. Interactive fraud dashboard
5. Orchestration with Airflow/Prefect

## About

Portfolio project covering data engineering (loading, transformation, quality
checks), the ML workflow (training, evaluation, prediction), and automation
(alerts and monitoring) on Snowflake, dbt, and Python.

## License

Code is MIT (see [LICENSE](LICENSE)). The underlying Kaggle dataset is licensed under CC0: Public Domain.

