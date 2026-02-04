use database claims_db;

create or replace view stg.beneficiaries as
select
  beneficiary_id,
  birth_date,
  death_date,
  sex_code as sex,
  race_code as race,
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
  ingestion_ts
from raw.beneficiary_summary_raw;


create or replace view stg.claims as
select
  claim_id,
  beneficiary_id,
  provider_id,
  claim_from_date as service_date,
  claim_thru_date as thru_date,
  claim_payment_amount,
  primary_payer_paid_amount,
  'INPATIENT' as claim_type,
  drg_code as drg_code,
  ingestion_ts
from raw.inpatient_claims_raw

union all

select
  claim_id,
  beneficiary_id,
  provider_id,
  claim_from_date as service_date,
  claim_thru_date as thru_date,
  claim_payment_amount,
  primary_payer_paid_amount,
  'OUTPATIENT' as claim_type,
  null as drg_code,
  ingestion_ts
from raw.outpatient_claims_raw;



select claim_type, count(*) from stg.claims group by 1;

select
  count(*) as total,
  sum(case when claim_payment_amount = 0 then 1 else 0 end) as zero_paid
from stg.claims;


create or replace view stg.claim_procedures as
-- Inpatient DRG: one code per claim (when present)
select
  claim_id,
  'DRG' as procedure_type,
  drg_code as procedure_code,
  ingestion_ts
from raw.inpatient_claims_raw
where drg_code is not null

union all

-- Outpatient HCPCS: explode HCPCS_CD_1 ... HCPCS_CD_45 into rows
select
  o.claim_id,
  'HCPCS' as procedure_type,
  trim(proc.value::string) as procedure_code,
  o.ingestion_ts
from raw.outpatient_claims_raw o,
lateral flatten(input => array_construct(
  o.raw_record:"HCPCS_CD_1",  o.raw_record:"HCPCS_CD_2",  o.raw_record:"HCPCS_CD_3",
  o.raw_record:"HCPCS_CD_4",  o.raw_record:"HCPCS_CD_5",  o.raw_record:"HCPCS_CD_6",
  o.raw_record:"HCPCS_CD_7",  o.raw_record:"HCPCS_CD_8",  o.raw_record:"HCPCS_CD_9",
  o.raw_record:"HCPCS_CD_10", o.raw_record:"HCPCS_CD_11", o.raw_record:"HCPCS_CD_12",
  o.raw_record:"HCPCS_CD_13", o.raw_record:"HCPCS_CD_14", o.raw_record:"HCPCS_CD_15",
  o.raw_record:"HCPCS_CD_16", o.raw_record:"HCPCS_CD_17", o.raw_record:"HCPCS_CD_18",
  o.raw_record:"HCPCS_CD_19", o.raw_record:"HCPCS_CD_20", o.raw_record:"HCPCS_CD_21",
  o.raw_record:"HCPCS_CD_22", o.raw_record:"HCPCS_CD_23", o.raw_record:"HCPCS_CD_24",
  o.raw_record:"HCPCS_CD_25", o.raw_record:"HCPCS_CD_26", o.raw_record:"HCPCS_CD_27",
  o.raw_record:"HCPCS_CD_28", o.raw_record:"HCPCS_CD_29", o.raw_record:"HCPCS_CD_30",
  o.raw_record:"HCPCS_CD_31", o.raw_record:"HCPCS_CD_32", o.raw_record:"HCPCS_CD_33",
  o.raw_record:"HCPCS_CD_34", o.raw_record:"HCPCS_CD_35", o.raw_record:"HCPCS_CD_36",
  o.raw_record:"HCPCS_CD_37", o.raw_record:"HCPCS_CD_38", o.raw_record:"HCPCS_CD_39",
  o.raw_record:"HCPCS_CD_40", o.raw_record:"HCPCS_CD_41", o.raw_record:"HCPCS_CD_42",
  o.raw_record:"HCPCS_CD_43", o.raw_record:"HCPCS_CD_44", o.raw_record:"HCPCS_CD_45"
)) proc
where proc.value is not null
  and trim(proc.value::string) <> '';


select procedure_type, count(*) from stg.claim_procedures group by 1;
select * from stg.claim_procedures limit 20;

