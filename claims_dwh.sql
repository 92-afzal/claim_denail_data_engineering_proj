use database claims_db;

create or replace table dwh.dim_date (
  date_key number primary key, -- YYYYMMDD
  date_value date,
  year number,
  month number,
  day number,
  day_of_week number
);

-- 2007-01-01 to ~2011-12-31 (2000 days is enough)
insert into dwh.dim_date
select
  to_number(to_char(d, 'YYYYMMDD')) as date_key,
  d as date_value,
  year(d),
  month(d),
  day(d),
  dayofweek(d)
from (
  select dateadd(day, seq4(), '2007-01-01'::date) as d
  from table(generator(rowcount => 2000))
);


create or replace table dwh.dim_beneficiary (
  beneficiary_key number autoincrement primary key,
  beneficiary_id string unique,
  birth_date date,
  death_date date,
  sex string,
  race string,
  esrd_indicator string,
  state_code string,
  county_code string,
  updated_at timestamp_ntz
);

merge into dwh.dim_beneficiary t
using (
  select distinct
    beneficiary_id, birth_date, death_date, sex, race,
    esrd_indicator, state_code, county_code
  from stg.beneficiaries
) s
on t.beneficiary_id = s.beneficiary_id
when matched then update set
  birth_date = s.birth_date,
  death_date = s.death_date,
  sex = s.sex,
  race = s.race,
  esrd_indicator = s.esrd_indicator,
  state_code = s.state_code,
  county_code = s.county_code,
  updated_at = current_timestamp
when not matched then insert (
  beneficiary_id, birth_date, death_date, sex, race,
  esrd_indicator, state_code, county_code, updated_at
) values (
  s.beneficiary_id, s.birth_date, s.death_date, s.sex, s.race,
  s.esrd_indicator, s.state_code, s.county_code, current_timestamp
);


create or replace table dwh.dim_provider (
  provider_key number autoincrement primary key,
  provider_id string unique,
  updated_at timestamp_ntz
);

merge into dwh.dim_provider t
using (
  select distinct provider_id
  from stg.claims
  where provider_id is not null
) s
on t.provider_id = s.provider_id
when not matched then insert (provider_id, updated_at)
values (s.provider_id, current_timestamp);

create or replace table dwh.dim_procedure (
  procedure_key number autoincrement primary key,
  procedure_type string,
  procedure_code string,
  updated_at timestamp_ntz,
  unique (procedure_type, procedure_code)
);

merge into dwh.dim_procedure t
using (
  select distinct procedure_type, procedure_code
  from stg.claim_procedures
  where procedure_code is not null
) s
on t.procedure_type = s.procedure_type
and t.procedure_code = s.procedure_code
when not matched then insert (procedure_type, procedure_code, updated_at)
values (s.procedure_type, s.procedure_code, current_timestamp);


create or replace table dwh.fact_claims (
  claim_key number autoincrement primary key,
  claim_id string,
  beneficiary_key number,
  provider_key number,
  service_date_key number,
  thru_date_key number,
  claim_payment_amount number(18,2),
  primary_payer_paid_amount number(18,2),
  claim_type string,
  ingestion_ts timestamp_ntz
);

insert into dwh.fact_claims (
  claim_id, beneficiary_key, provider_key,
  service_date_key, thru_date_key,
  claim_payment_amount, primary_payer_paid_amount,
  claim_type, ingestion_ts
)
select
  c.claim_id,
  b.beneficiary_key,
  p.provider_key,
  sd.date_key as service_date_key,
  td.date_key as thru_date_key,
  c.claim_payment_amount,
  c.primary_payer_paid_amount,
  c.claim_type,
  c.ingestion_ts
from stg.claims c
left join dwh.dim_beneficiary b on c.beneficiary_id = b.beneficiary_id
left join dwh.dim_provider p on c.provider_id = p.provider_id
left join dwh.dim_date sd on sd.date_value = c.service_date
left join dwh.dim_date td on td.date_value = c.thru_date;


create or replace table dwh.fact_claim_procedures (
  claim_id string,
  procedure_key number,
  claim_type string,
  ingestion_ts timestamp_ntz
);

insert into dwh.fact_claim_procedures
select
  cp.claim_id,
  dp.procedure_key,
  c.claim_type,
  greatest(cp.ingestion_ts, c.ingestion_ts) as ingestion_ts
from stg.claim_procedures cp
join stg.claims c on c.claim_id = cp.claim_id
join dwh.dim_procedure dp
  on dp.procedure_type = cp.procedure_type
 and dp.procedure_code = cp.procedure_code;

create or replace table dwh.fact_denials (
  denial_key number autoincrement primary key,
  claim_id string,
  beneficiary_key number,
  provider_key number,
  denial_date_key number,
  denial_reason_code string,
  derived_from_rule string,
  claim_type string,
  ingestion_ts timestamp_ntz
);

insert into dwh.fact_denials (
  claim_id, beneficiary_key, provider_key, denial_date_key,
  denial_reason_code, derived_from_rule, claim_type, ingestion_ts
)
select
  c.claim_id,
  b.beneficiary_key,
  p.provider_key,
  d.date_key as denial_date_key,
  'ZERO_PAYMENT' as denial_reason_code,
  'claim_payment_amount = 0' as derived_from_rule,
  c.claim_type,
  c.ingestion_ts
from stg.claims c
left join dwh.dim_beneficiary b on c.beneficiary_id = b.beneficiary_id
left join dwh.dim_provider p on c.provider_id = p.provider_id
left join dwh.dim_date d on d.date_value = c.service_date
where c.claim_payment_amount = 0;

create or replace table ops.dq_results (
  test_name string,
  test_time timestamp_ntz,
  failed_rows number,
  sample_query string
);

insert into ops.dq_results
select
  'fact_claims_null_claim_id' as test_name,
  current_timestamp as test_time,
  count(*) as failed_rows,
  'select * from dwh.fact_claims where claim_id is null' as sample_query
from dwh.fact_claims
where claim_id is null;

-- Duplicate claim_ids (should be rare;)
insert into ops.dq_results
select
  'fact_claims_duplicate_claim_id' as test_name,
  current_timestamp as test_time,
  count(*) as failed_rows,
  'select claim_id,count(*) from dwh.fact_claims group by 1 having count(*)>1' as sample_query
from (
  select claim_id
  from dwh.fact_claims
  group by 1
  having count(*) > 1
);


-- Missing dimension joins
insert into ops.dq_results
select
  'fact_claims_missing_beneficiary_dim' as test_name,
  current_timestamp as test_time,
  count(*) as failed_rows,
  'select * from dwh.fact_claims where beneficiary_key is null' as sample_query
from dwh.fact_claims
where beneficiary_key is null;

-- Denials count should match zero-paid count from STG
insert into ops.dq_results
select
  'denials_match_zero_paid' as test_name,
  current_timestamp as test_time,
  abs(z.zero_paid - d.denials) as failed_rows,
  'compare stg.claims zero_paid vs dwh.fact_denials' as sample_query
from
  (select count(*) as zero_paid from stg.claims where claim_payment_amount = 0) z,
  (select count(*) as denials from dwh.fact_denials) d;

-- Review results:
select * from ops.dq_results order by test_time desc;


