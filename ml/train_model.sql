-- Train fraud detection classifier using Snowflake Cortex ML
-- Split by time: train on data before March 2020

USE DATABASE FRAUD_DETECTION_DB;
USE SCHEMA MARTS;

-- Create training dataset with temporal split
CREATE OR REPLACE TABLE FRAUD_TRAINING_DATA AS
-- IDs and the timestamp are left out on purpose: Cortex treats every column as an
-- input and derives calendar features from timestamps, which the later test
-- period has never seen.
SELECT
    transaction_amount,
    customer_avg_amount,
    amount_z_score,
    txns_last_24h,
    txns_last_7d,
    minutes_since_last_txn,
    hour_of_day,
    is_weekend,
    customer_age,
    merchant_category,
    distance_from_home_km,
    is_new_max_amount,
    merchant_fraud_rate,
    is_late_night,
    account_age_days,
    is_fraud
FROM MARTS.FCT_FRAUD_FEATURES
WHERE TRANSACTION_TIMESTAMP < '2020-03-01'
  AND IS_FRAUD IS NOT NULL;

-- Check class distribution
SELECT 
    is_fraud,
    COUNT(*) as count,
    COUNT(*) * 100.0 / SUM(COUNT(*)) OVER () as percentage
FROM FRAUD_TRAINING_DATA
GROUP BY is_fraud;

-- Train classification model
-- Cortex handles the imbalanced dataset automatically
CREATE OR REPLACE SNOWFLAKE.ML.CLASSIFICATION FRAUD_MODEL(
    INPUT_DATA => SYSTEM$REFERENCE('TABLE', 'MARTS.FRAUD_TRAINING_DATA'),
    TARGET_COLNAME => 'IS_FRAUD',
    CONFIG_OBJECT => {
        'evaluate': TRUE,
        'on_error': 'ABORT'
    }
);

-- View training logs
CALL FRAUD_MODEL!SHOW_TRAINING_LOGS();

-- View evaluation metrics
-- Execute this after training completes:
CALL FRAUD_MODEL!SHOW_EVALUATION_METRICS();

-- View overall metrics and feature importance
CALL FRAUD_MODEL!SHOW_GLOBAL_EVALUATION_METRICS();
CALL FRAUD_MODEL!SHOW_FEATURE_IMPORTANCE();

-- Create model registry table to track versions and performance
CREATE TABLE IF NOT EXISTS MODEL_REGISTRY (
    model_name VARCHAR(100),
    model_version VARCHAR(50),
    training_date TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    training_data_size INT,
    fraud_rate FLOAT,
    precision_score FLOAT,
    recall_score FLOAT,
    f1_score FLOAT,
    auc_roc FLOAT,
    threshold_used FLOAT,
    notes VARCHAR(500)
);
