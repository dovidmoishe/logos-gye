import { Database } from "../db/connection";
import { monday, reportScope, week } from "./week";

// Successful device DNS responses establish observations, never continuous coverage.
// Only a newly inserted report may enqueue an email, including on concurrent runs.
export async function publishHostedWeek(database: Database, now: number) {
  const end = monday(now);
  // Allow in-flight queries and their classification requests to finish at rollover.
  if (now - end < 60000) return;
  await database.pool.query(
    `with eligible as (
       select a.id, s.registered_at from account_agreements a
       join agreement_reporting_sources s on s.agreement_id=a.id
       where a.reporting_device=s.device_id and a.status='Connected' and a.scope=$4 and a.accepted_at <= $1
         and s.gateway_account='adguard' and s.registered_at < $2
         and not exists (select 1 from agreement_weekly_reports r where r.agreement_id=a.id and r.week_start=$1)
       order by a.id for update of a,s
     ), published as (
       insert into agreement_weekly_reports(agreement_id,week_start,grouped_requests,observed_hours)
       select e.id,$1,
         (select count(*) from (
           select occurred_at - lag(occurred_at) over(partition by domain_key order by occurred_at) as gap
           from agreement_live_blocks where agreement_id=e.id
             and occurred_at >= greatest($1::bigint,e.registered_at) and occurred_at < $2
         ) events where gap is null or gap > 300000),
         (select count(*) from agreement_resolver_hours where agreement_id=e.id and hour_start >= $1 and hour_start < $2)
       from eligible e on conflict do nothing returning agreement_id,week_start
     )
     insert into partner_mail(agreement_id,kind,period,next_attempt)
     select agreement_id,'weekly',week_start,$3 from published`,
    [end - week, end, now, reportScope],
  );
}
