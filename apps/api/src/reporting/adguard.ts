import { createHmac, timingSafeEqual } from "node:crypto";
import express from "express";
import * as dns from "dns-packet";
import { Database } from "../db/connection";
import { digest } from "../session";
import { recordBlock } from "./live";
import { reportScope } from "./week";

const adultList = 1001;
const diagnostic = "nudity.testcategory.com";

function config() {
  const origin = process.env.ADGUARD_PUBLIC_ORIGIN;
  const upstream = process.env.ADGUARD_INTERNAL_ORIGIN;
  const secret = process.env.ADGUARD_DEVICE_SECRET;
  if (!origin || !upstream || !secret || secret.length < 32) return;
  const url = new URL(origin);
  if (url.protocol !== "https:" || url.href !== url.origin + "/")
    throw new Error("ADGUARD_PUBLIC_ORIGIN must be an HTTPS origin");
  return { origin: url.origin, upstream, secret };
}

function signature(id: string, secret: string) {
  return createHmac("sha256", secret)
    .update("resolver:" + id)
    .digest("base64url");
}

// This handle is scoped to one installation and cannot be used as a login credential.
export function deviceResolver(id: string, sessionDigest: string) {
  const settings = config();
  if (!settings) return null;
  const handle = digest(sessionDigest + ":" + id);
  const payload = id + "." + handle;
  return settings.origin + "/dns-query/" + payload + "." + signature(payload, settings.secret);
}

const liveSession = `join account_sessions session on session.owner=d.owner
  and session.expires_at > (extract(epoch from clock_timestamp()) * 1000)
  and encode(sha256(convert_to(session.digest || ':' || d.id, 'UTF8')), 'hex')=$2`;

async function reportingState(db: Database, device: string, handle: string | undefined, time: number) {
  if (!handle) return null;
  if (db.pool.waitingCount > 0) return undefined;
  try {
    const { rows } = await db.pool.query<{ needs_hour: boolean | null }>(
      `select (
         select bool_or(
           (s.agreement_id is null or s.gateway_account='adguard') and
           not exists (select 1 from agreement_resolver_hours h where h.agreement_id=a.id and h.hour_start=$5)
         ) from account_agreements a
         left join agreement_reporting_sources s on s.agreement_id=a.id
         where a.owner=d.owner and a.reporting_device=d.id and a.status='Connected' and a.scope=$3 and a.accepted_at <= $4
           and (s.agreement_id is null or s.device_id=d.id)
       ) as needs_hour from devices d ${liveSession} where d.id=$1 and d.installation_id is not null`,
      [device, handle, reportScope, time, Math.floor(time / 3600000) * 3600000],
    );
    return rows[0] ?? null;
  } catch {
    return undefined;
  }
}

async function recordObservation(
  db: Database,
  device: string,
  handle: string,
  blockedDomain: string | null,
  time: number,
  secret: string,
) {
  const client = await db.pool.connect();
  try {
    await client.query("begin");
    // Revocation during the upstream lookup must win before attribution starts.
    const current = await client.query(
      `select d.id from devices d ${liveSession} where d.id=$1 for update of d for share of session`,
      [device, handle],
    );
    if (!current.rowCount) {
      await client.query("commit");
      return;
    }
    // Moving the same phone from Gateway keeps its history. A second phone cannot claim the agreement.
    await client.query(
      `insert into agreement_reporting_sources(agreement_id,device_id,registered_at,gateway_account,registration,adult_policy)
       select a.id,d.id,$2,'adguard',d.id,'adult' from devices d join account_agreements a on a.owner=d.owner and a.reporting_device=d.id
       where d.id=$1 and d.installation_id is not null and a.status='Connected' and a.scope=$3 and a.accepted_at <= $2
       order by a.id for update of a,d
       on conflict (agreement_id) do update set gateway_account=excluded.gateway_account,
         registration=excluded.registration,adult_policy=excluded.adult_policy,registered_at=excluded.registered_at
       where agreement_reporting_sources.device_id=excluded.device_id and agreement_reporting_sources.gateway_account <> 'adguard' and $4 `,
      [device, time, reportScope, blockedDomain !== null],
    );
    await client.query(
      `insert into agreement_resolver_hours(agreement_id,hour_start)
       select s.agreement_id,$2 from agreement_reporting_sources s
       join account_agreements a on a.id=s.agreement_id and a.reporting_device=s.device_id
       where s.device_id=$1 and s.gateway_account='adguard' and s.registered_at <= $3
         and a.status='Connected' and a.scope=$4 and a.accepted_at <= $3
       on conflict do nothing`,
      [device, Math.floor(time / 3600000) * 3600000, time, reportScope],
    );
    if (blockedDomain) await recordBlock(
      client,
      {
        account: "adguard",
        registration: device,
        policy: "adult",
        time,
        domain: blockedDomain,
      },
      Date.now(),
      secret,
    );
    await client.query("commit");
  } catch (error) {
    await client.query("rollback");
    throw error;
  } finally {
    client.release();
  }
}

export function adguardResolver(db: Database) {
  const router = express.Router();
  router.all(
    "/:token",
    express.raw({ type: "application/dns-message", limit: 65535 }),
    async (req, res) => {
      res.set("Cache-Control", "no-store");
      if (req.method !== "GET" && req.method !== "POST")
        return void res.sendStatus(405);
      const settings = config();
      if (!settings) return void res.sendStatus(503);
      const match = /^([0-9a-f-]{36})(?:\.([a-f0-9]{64}))?\.([\w-]{43})$/.exec(req.params.token);
      if (
        !match ||
        !timingSafeEqual(
          Buffer.from(match[3]),
          Buffer.from(signature(match[2] ? match[1] + "." + match[2] : match[1], settings.secret)),
        )
      )
        return void res.sendStatus(403);
      const device = match[1];
      const encoded = req.query.dns;
      const wire: Buffer | undefined =
        req.method === "GET"
          ? typeof encoded === "string" &&
            encoded.length <= 87380 &&
            /^[\w-]+$/.test(encoded)
            ? Buffer.from(encoded, "base64url")
            : undefined
          : req.body;
      if (!Buffer.isBuffer(wire)) return void res.sendStatus(400);
      let query: dns.Packet;
      try {
        query = dns.decode(wire);
        if (query.type !== "query" || query.questions?.length !== 1)
          throw Error();
      } catch {
        return void res.sendStatus(400);
      }
      const time = Date.now();
      try {
        const reply = await fetch(new URL("/dns-query", settings.upstream), {
          method: "POST",
          headers: {
            "content-type": "application/dns-message",
            accept: "application/dns-message",
          },
          body: new Uint8Array(wire),
          signal: AbortSignal.timeout(5000),
          redirect: "error",
        });
        if (
          !reply.ok ||
          reply.headers.get("content-type")?.split(";")[0] !==
            "application/dns-message"
        )
          return void res.sendStatus(502);
        const bytes = Buffer.from(await reply.arrayBuffer());
        const answer = dns.decode(bytes);
        const question = query.questions![0];
        const echoed = answer.questions?.[0];
        if (answer.type !== "response" || answer.id !== query.id || answer.questions?.length !== 1 ||
            echoed?.type !== question.type || echoed?.name.toLowerCase() !== question.name.toLowerCase())
          return void res.sendStatus(502);
        const domain = question.name.toLowerCase().replace(/\.$/, "");
        if (domain === diagnostic) {
          const status = await fetch(
            new URL("/control/filtering/status", settings.upstream),
            { signal: AbortSignal.timeout(3000) },
          );
          if (!status.ok) return void res.sendStatus(503);
          const filtering = (await status.json()) as {
            enabled: boolean;
            filters: { id: number; enabled: boolean; rules_count: number }[];
          };
          if (
            !filtering.enabled ||
            !filtering.filters.some(
              (f) => f.id === adultList && f.enabled && f.rules_count > 0,
            )
          )
            return void res.sendStatus(503);
        }
        const sendAnswer = () => res.type("application/dns-message").send(bytes);
        // Keep DNS responsive if Postgres is slow. After the budget expires only reporting waits.
        const deadline = setTimeout(() => { if (!res.destroyed) sendAnswer(); }, 250);
        const reporting = await reportingState(db, device, match[2], time).finally(() => clearTimeout(deadline));
        if (!res.headersSent && !res.destroyed) {
          if (reporting === null) res.set("X-Logos-Reporting", "disconnected");
          sendAnswer();
        }
        if (reporting?.needs_hour == null || !match[2]) return;
        const responseCode = bytes.readUInt16BE(2) & 0x0f;
        if (responseCode !== 0 && responseCode !== 3) return;
        let blockedDomain: string | null = null;
        if (domain !== diagnostic && answer.answers?.some(
          (a) => (a.type === "A" && a.data === "0.0.0.0") || (a.type === "AAAA" && a.data === "::"),
        )) {
          const check = new URL(
            "/control/filtering/check_host",
            settings.upstream,
          );
          check.searchParams.set("name", domain);
          check.searchParams.set("qtype", question.type);
          const result = await fetch(check, {
            signal: AbortSignal.timeout(3000),
            redirect: "error",
          });
          if (!result.ok) throw Error();
          const rule = (await result.json()) as {
            reason?: string;
            rules?: { filter_list_id: number }[];
          };
          if (
            rule.reason === "FilteredBlackList" &&
            rule.rules?.some((r) => r.filter_list_id === adultList)
          )
            blockedDomain = domain;
        }
        if (blockedDomain || reporting.needs_hour)
          await recordObservation(db, device, match[2], blockedDomain, time, settings.secret);
      } catch {
        if (!res.headersSent) res.sendStatus(502);
        else console.warn("AdGuard block reporting unavailable.");
      }
    },
  );
  return router;
}
