create database if not exists claims_db;

use database claims_db;

create schema if not exists ops;
create schema if not exists raw;
create schema if not exists stg;
create schema if not exists dwh;

CREATE OR REPLACE FILE FORMAT OPS.CSV_FMT
  TYPE = CSV
  FIELD_DELIMITER = ','
  SKIP_HEADER = 1
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  NULL_IF = ('', 'NULL');


CREATE OR REPLACE STAGE OPS.CLAIMS_S3_STAGE
  URL = 's3://claim-denial/claims_pipeline/'
  CREDENTIALS = (
    AWS_KEY_ID = 'AKIAXTT7ZMF6YK4HR7VE'
    AWS_SECRET_KEY = '**************'
  )
  FILE_FORMAT = OPS.CSV_FMT;


-- Drop the old stage
DROP STAGE IF EXISTS OPS.CLAIMS_S3_STAGE;

-- Create new stage with correct bucket name AND region
CREATE OR REPLACE STAGE OPS.CLAIMS_S3_STAGE
  URL = 's3://claims-denials/claims_pipeline/'
  CREDENTIALS = (
    AWS_KEY_ID = 'AKIAXTT7ZMF6YK4HR7VE'
    AWS_SECRET_KEY = '******************'
  )
  FILE_FORMAT = OPS.CSV_FMT
  REGION = 'eu-north-1';  -- IMPORTANT: Match your bucket region!

  
LIST @OPS.CLAIMS_S3_STAGE;




create or replace table raw.inpatient_claims_raw (
  ingestion_ts timestamp_ntz default current_timestamp,
  source_file string,

  beneficiary_id string,        -- DESYNPUF_ID
  claim_id string,              -- CLM_ID
  provider_id string,           -- PRVDR_NUM

  claim_from_date date,         -- CLM_FROM_DT
  claim_thru_date date,         -- CLM_THRU_DT
  admission_date date,          -- CLM_ADMSN_DT
  discharge_date date,          -- NCH_BENE_DSCHRG_DT

  drg_code string,              -- CLM_DRG_CD

  claim_payment_amount number(18,2),      -- CLM_PMT_AMT
  primary_payer_paid_amount number(18,2), -- NCH_PRMRY_PYR_CLM_PD_AMT

  raw_record variant            -- full row for future use
);



LIST @OPS.CLAIMS_S3_STAGE;

-- Try listing a specific subdirectory
LIST @OPS.CLAIMS_S3_STAGE/inpatient/;


SELECT COUNT(*) FROM RAW.INPATIENT_CLAIMS_RAW;
SELECT * FROM RAW.INPATIENT_CLAIMS_RAW LIMIT 10;


-- Null checks
SELECT COUNT(*) FROM RAW.INPATIENT_CLAIMS_RAW WHERE claim_id IS NULL;


-- Payment patterns
SELECT
  COUNT(*) AS total,
  SUM(CASE WHEN allowed_amount = 0 THEN 1 ELSE 0 END) AS zero_paid
FROM RAW.INPATIENT_CLAIMS_RAW;

-- Date ranges
SELECT MIN(service_date), MAX(service_date)
FROM RAW.INPATIENT_CLAIMS_RAW;

-- stg views, standardization layer
CREATE OR REPLACE VIEW STG.CLAIMS AS
SELECT
  claim_id,
  beneficiary_id,
  provider_id,
  service_date,
  billed_amount,
  allowed_amount,
  'INPATIENT' AS claim_type,
  ingestion_ts
FROM RAW.INPATIENT_CLAIMS_RAW

UNION ALL

SELECT
  claim_id,
  beneficiary_id,
  provider_id,
  service_date,
  billed_amount,
  allowed_amount,
  'OUTPATIENT' AS claim_type,
  ingestion_ts
FROM RAW.OUTPATIENT_CLAIMS_RAW;

--------------------------------------------------------------------------------------------------
create or replace table raw.inpatient_claims_raw (
  ingestion_ts timestamp_ntz default current_timestamp,
  source_file string,

  beneficiary_id string,            -- DESYNPUF_ID
  claim_id string,                  -- CLM_ID
  provider_id string,               -- PRVDR_NUM

  claim_from_date date,             -- CLM_FROM_DT
  claim_thru_date date,             -- CLM_THRU_DT
  admission_date date,              -- CLM_ADMSN_DT
  discharge_date date,              -- NCH_BENE_DSCHRG_DT

  drg_code string,                  -- CLM_DRG_CD

  claim_payment_amount number(18,2),      -- CLM_PMT_AMT
  primary_payer_paid_amount number(18,2), -- NCH_PRMRY_PYR_CLM_PD_AMT

  raw_record variant
);

copy into raw.inpatient_claims_raw (
  source_file,
  beneficiary_id,
  claim_id,
  provider_id,
  claim_from_date,
  claim_thru_date,
  admission_date,
  discharge_date,
  drg_code,
  claim_payment_amount,
  primary_payer_paid_amount,
  raw_record
)
from (
  select
    metadata$filename,

    $1,   -- DESYNPUF_ID
    $2,   -- CLM_ID
    $6,   -- PRVDR_NUM

    try_to_date($4, 'YYYYMMDD'),   -- CLM_FROM_DT
    try_to_date($5, 'YYYYMMDD'),   -- CLM_THRU_DT
    try_to_date($12, 'YYYYMMDD'),  -- CLM_ADMSN_DT
    try_to_date($19, 'YYYYMMDD'),  -- NCH_BENE_DSCHRG_DT

    $20,  -- CLM_DRG_CD

    try_to_number($7),  -- CLM_PMT_AMT
    try_to_number($8),  -- NCH_PRMRY_PYR_CLM_PD_AMT

    object_construct(*)
  from @ops.claims_s3_stage/inpatient/
)
on_error = 'continue';


-- verification
select count(*) from raw.inpatient_claims_raw;

select
  min(claim_from_date),
  max(claim_from_date)
from raw.inpatient_claims_raw;

select
  count(*) as total,
  sum(case when claim_payment_amount = 0 then 1 else 0 end) as zero_paid
from raw.inpatient_claims_raw;

select * from raw.inpatient_claims_raw limit 10;

create or replace table raw.outpatient_claims_raw (
  ingestion_ts timestamp_ntz default current_timestamp,
  source_file string,

  beneficiary_id string,            -- DESYNPUF_ID
  claim_id string,                  -- CLM_ID
  provider_id string,               -- PRVDR_NUM

  claim_from_date date,             -- CLM_FROM_DT
  claim_thru_date date,             -- CLM_THRU_DT

  claim_payment_amount number(18,2),      -- CLM_PMT_AMT
  primary_payer_paid_amount number(18,2), -- NCH_PRMRY_PYR_CLM_PD_AMT

  raw_record variant
);

copy into raw.outpatient_claims_raw (
  source_file,
  beneficiary_id,
  claim_id,
  provider_id,
  claim_from_date,
  claim_thru_date,
  claim_payment_amount,
  primary_payer_paid_amount,
  raw_record
)
from (
  select
    metadata$filename,

    $1,   -- DESYNPUF_ID
    $2,   -- CLM_ID
    $6,   -- PRVDR_NUM

    try_to_date($4, 'YYYYMMDD'),  -- CLM_FROM_DT
    try_to_date($5, 'YYYYMMDD'),  -- CLM_THRU_DT

    try_to_number($7),  -- CLM_PMT_AMT
    try_to_number($8),  -- NCH_PRMRY_PYR_CLM_PD_AMT

    object_construct(*)
  from @ops.claims_s3_stage/outpatient/
)
on_error = 'continue';

-- Total rows
select count(*) from raw.outpatient_claims_raw;

-- Date sanity
select
  min(claim_from_date),
  max(claim_from_date)
from raw.outpatient_claims_raw;

-- Zero payment analysis
select
  count(*) as total,
  sum(case when claim_payment_amount = 0 then 1 else 0 end) as zero_paid
from raw.outpatient_claims_raw;

-- Quick sample
select * from raw.outpatient_claims_raw limit 10;
---------

-- beneficiary summary
create or replace table raw.beneficiary_summary_raw (
  ingestion_ts timestamp_ntz default current_timestamp,
  source_file string,

  beneficiary_id string,          -- DESYNPUF_ID

  birth_date date,                -- BENE_BIRTH_DT
  death_date date,                -- BENE_DEATH_DT

  sex_code string,                -- BENE_SEX_IDENT_CD
  race_code string,               -- BENE_RACE_CD
  esrd_indicator string,          -- BENE_ESRD_IND

  state_code string,              -- SP_STATE_CODE
  county_code string,             -- BENE_COUNTY_CD

  hi_coverage_months number,      -- BENE_HI_CVRAGE_TOT_MONS
  smi_coverage_months number,     -- BENE_SMI_CVRAGE_TOT_MONS
  hmo_coverage_months number,     -- BENE_HMO_CVRAGE_TOT_MONS
  plan_coverage_months number,    -- PLAN_CVRG_MOS_NUM

  has_alzheimers number,           -- SP_ALZHDMTA
  has_chf number,                  -- SP_CHF
  has_chronic_kidney_disease number, -- SP_CHRNKIDN
  has_cancer number,               -- SP_CNCR
  has_copd number,                 -- SP_COPD
  has_depression number,           -- SP_DEPRESSN
  has_diabetes number,             -- SP_DIABETES
  has_ischemic_heart number,       -- SP_ISCHMCHT
  has_osteoporosis number,         -- SP_OSTEOPRS
  has_rheumatoid_arthritis number, -- SP_RA_OA
  has_stroke number,               -- SP_STRKETIA

  medicare_reimbursement_ip number, -- MEDREIMB_IP
  beneficiary_responsibility_ip number, -- BENRES_IP
  primary_payer_payment_ip number, -- PPPYMT_IP

  medicare_reimbursement_op number, -- MEDREIMB_OP
  beneficiary_responsibility_op number, -- BENRES_OP
  primary_payer_payment_op number, -- PPPYMT_OP

  medicare_reimbursement_car number, -- MEDREIMB_CAR
  beneficiary_responsibility_car number, -- BENRES_CAR
  primary_payer_payment_car number -- PPPYMT_CAR
);


copy into raw.beneficiary_summary_raw (
  source_file,
  beneficiary_id,
  birth_date,
  death_date,
  sex_code,
  race_code,
  esrd_indicator,
  state_code,
  county_code,
  hi_coverage_months,
  smi_coverage_months,
  hmo_coverage_months,
  plan_coverage_months,
  has_alzheimers,
  has_chf,
  has_chronic_kidney_disease,
  has_cancer,
  has_copd,
  has_depression,
  has_diabetes,
  has_ischemic_heart,
  has_osteoporosis,
  has_rheumatoid_arthritis,
  has_stroke,
  medicare_reimbursement_ip,
  beneficiary_responsibility_ip,
  primary_payer_payment_ip,
  medicare_reimbursement_op,
  beneficiary_responsibility_op,
  primary_payer_payment_op,
  medicare_reimbursement_car,
  beneficiary_responsibility_car,
  primary_payer_payment_car
)
from (
  select
    metadata$filename,

    $1,   -- DESYNPUF_ID
    try_to_date($2, 'YYYYMMDD'),  -- BENE_BIRTH_DT
    try_to_date($3, 'YYYYMMDD'),  -- BENE_DEATH_DT
    $4,   -- BENE_SEX_IDENT_CD
    $5,   -- BENE_RACE_CD
    $6,   -- BENE_ESRD_IND
    $7,   -- SP_STATE_CODE
    $8,   -- BENE_COUNTY_CD
    try_to_number($9),   -- BENE_HI_CVRAGE_TOT_MONS
    try_to_number($10),  -- BENE_SMI_CVRAGE_TOT_MONS
    try_to_number($11),  -- BENE_HMO_CVRAGE_TOT_MONS
    try_to_number($12),  -- PLAN_CVRG_MOS_NUM
    try_to_number($13),  -- SP_ALZHDMTA
    try_to_number($14),  -- SP_CHF
    try_to_number($15),  -- SP_CHRNKIDN
    try_to_number($16),  -- SP_CNCR
    try_to_number($17),  -- SP_COPD
    try_to_number($18),  -- SP_DEPRESSN
    try_to_number($19),  -- SP_DIABETES
    try_to_number($20),  -- SP_ISCHMCHT
    try_to_number($21),  -- SP_OSTEOPRS
    try_to_number($22),  -- SP_RA_OA
    try_to_number($23),  -- SP_STRKETIA
    try_to_number($24),  -- MEDREIMB_IP
    try_to_number($25),  -- BENRES_IP
    try_to_number($26),  -- PPPYMT_IP
    try_to_number($27),  -- MEDREIMB_OP
    try_to_number($28),  -- BENRES_OP
    try_to_number($29),  -- PPPYMT_OP
    try_to_number($30),  -- MEDREIMB_CAR
    try_to_number($31),  -- BENRES_CAR
    try_to_number($32)   -- PPPYMT_CAR
  from @ops.claims_s3_stage/beneficiary/
)
on_error = 'continue';


-- Row count
select count(*) from raw.beneficiary_summary_raw;

-- Sample rows
select * from raw.beneficiary_summary_raw limit 10;

-- Sanity checks
select
  min(birth_date),
  max(birth_date)
from raw.beneficiary_summary_raw;

select
  count(*) as total,
  sum(case when death_date is not null then 1 else 0 end) as deceased
from raw.beneficiary_summary_raw;
