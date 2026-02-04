use database claims_db;

alter table dwh.fact_claims
add column if not exists record_hash string;

merge into dwh.fact_claims t
using (
  select
    c.claim_id,
    b.beneficiary_key,
    p.provider_key,
    sd.date_key as service_date_key,
    td.date_key as thru_date_key,
    c.claim_payment_amount,
    c.primary_payer_paid_amount,
    c.claim_type,
    c.ingestion_ts,

    sha1(
      to_varchar(c.claim_id) ||
      to_varchar(b.beneficiary_key) ||
      to_varchar(p.provider_key) ||
      to_varchar(sd.date_key) ||
      to_varchar(td.date_key) ||
      to_varchar(c.claim_payment_amount) ||
      to_varchar(c.primary_payer_paid_amount) ||
      to_varchar(c.claim_type)
    ) as record_hash

  from stg.claims c
  left join dwh.dim_beneficiary b on c.beneficiary_id = b.beneficiary_id
  left join dwh.dim_provider p on c.provider_id = p.provider_id
  left join dwh.dim_date sd on sd.date_value = c.service_date
  left join dwh.dim_date td on td.date_value = c.thru_date
) s
on t.claim_id = s.claim_id

when matched and t.record_hash <> s.record_hash then
  update set
    beneficiary_key = s.beneficiary_key,
    provider_key = s.provider_key,
    service_date_key = s.service_date_key,
    thru_date_key = s.thru_date_key,
    claim_payment_amount = s.claim_payment_amount,
    primary_payer_paid_amount = s.primary_payer_paid_amount,
    claim_type = s.claim_type,
    ingestion_ts = s.ingestion_ts,
    record_hash = s.record_hash

when not matched then
  insert (
    claim_id,
    beneficiary_key,
    provider_key,
    service_date_key,
    thru_date_key,
    claim_payment_amount,
    primary_payer_paid_amount,
    claim_type,
    ingestion_ts,
    record_hash
  )
  values (
    s.claim_id,
    s.beneficiary_key,
    s.provider_key,
    s.service_date_key,
    s.thru_date_key,
    s.claim_payment_amount,
    s.primary_payer_paid_amount,
    s.claim_type,
    s.ingestion_ts,
    s.record_hash
  );


alter table dwh.fact_denials
add column if not exists record_hash string;


merge into dwh.fact_denials t
using (
  select
    c.claim_id,
    b.beneficiary_key,
    p.provider_key,
    d.date_key as denial_date_key,
    'ZERO_PAYMENT' as denial_reason_code,
    'claim_payment_amount = 0' as derived_from_rule,
    c.claim_type,
    c.ingestion_ts,

    sha1(
      to_varchar(c.claim_id) ||
      'ZERO_PAYMENT' ||
      to_varchar(d.date_key)
    ) as record_hash

  from stg.claims c
  left join dwh.dim_beneficiary b on c.beneficiary_id = b.beneficiary_id
  left join dwh.dim_provider p on c.provider_id = p.provider_id
  left join dwh.dim_date d on d.date_value = c.service_date
  where c.claim_payment_amount = 0
) s
on t.claim_id = s.claim_id
and t.denial_reason_code = s.denial_reason_code

when matched and t.record_hash <> s.record_hash then
  update set
    beneficiary_key = s.beneficiary_key,
    provider_key = s.provider_key,
    denial_date_key = s.denial_date_key,
    claim_type = s.claim_type,
    ingestion_ts = s.ingestion_ts,
    record_hash = s.record_hash

when not matched then
  insert (
    claim_id,
    beneficiary_key,
    provider_key,
    denial_date_key,
    denial_reason_code,
    derived_from_rule,
    claim_type,
    ingestion_ts,
    record_hash
  )
  values (
    s.claim_id,
    s.beneficiary_key,
    s.provider_key,
    s.denial_date_key,
    s.denial_reason_code,
    s.derived_from_rule,
    s.claim_type,
    s.ingestion_ts,
    s.record_hash
  );

merge into dwh.fact_claim_procedures t
using (
  select
    cp.claim_id,
    dp.procedure_key,
    c.claim_type,
    greatest(cp.ingestion_ts, c.ingestion_ts) as ingestion_ts
  from stg.claim_procedures cp
  join stg.claims c on c.claim_id = cp.claim_id
  join dwh.dim_procedure dp
    on dp.procedure_type = cp.procedure_type
   and dp.procedure_code = cp.procedure_code
) s
on t.claim_id = s.claim_id
and t.procedure_key = s.procedure_key

when not matched then
  insert (claim_id, procedure_key, claim_type, ingestion_ts)
  values (s.claim_id, s.procedure_key, s.claim_type, s.ingestion_ts);
merge into dwh.fact_claim_procedures t
using (
  select
    cp.claim_id,
    dp.procedure_key,
    c.claim_type,
    greatest(cp.ingestion_ts, c.ingestion_ts) as ingestion_ts
  from stg.claim_procedures cp
  join stg.claims c on c.claim_id = cp.claim_id
  join dwh.dim_procedure dp
    on dp.procedure_type = cp.procedure_type
   and dp.procedure_code = cp.procedure_code
) s
on t.claim_id = s.claim_id
and t.procedure_key = s.procedure_key

when not matched then
  insert (claim_id, procedure_key, claim_type, ingestion_ts)
  values (s.claim_id, s.procedure_key, s.claim_type, s.ingestion_ts);


call system$wait(5); -- optional pause

select count(*) from dwh.fact_claims;
select count(*) from dwh.fact_denials;
select count(*) from dwh.fact_claim_procedures;


