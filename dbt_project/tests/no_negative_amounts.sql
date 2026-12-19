-- Transaction amounts should be non-negative.
select transaction_id
from {{ ref('fct_fraud_features') }}
where transaction_amount < 0
