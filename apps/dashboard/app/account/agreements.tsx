"use client";
import { useCallback, useEffect, useState } from "react";
import axios from "axios";
import Link from "next/link";
import { DeviceRow, type Device } from "./devices";
import {
  ArrowUpRight,
  Smartphone,
  Check,
  ClipboardList,
  Mail,
  Plus,
  RefreshCw,
  UsersRound,
  X,
} from "lucide-react";
import { accountAPI as api } from "../../lib/account";

const scope = "weekly-blocked-counts-v1";
type Agreement = {
  id: string;
  owner: string;
  recipient: string;
  reportingDeviceId: string | null;
  reportingDeviceName: string | null;
  needsRenewal: boolean;
  ownerAlerts: boolean;
  ownerGap: boolean;
  partnerGap: boolean;
  partnerAlerts: boolean;
  canShareBack?: boolean;
  expiresAt: number;
  createdAt: number;
  status: "Pending" | "Connected" | "Expired" | "Revoked" | "Declined";
};

type LiveActivity = {
  status: "off" | "awaiting_source" | "awaiting_events" | "observed";
  groupedRequests: number | null;
};

type WeeklyReport = {
  status: "awaiting_first_week" | "available" | "unavailable";
  weekStart: number;
  weekEnd: number;
  observations?: {
    coverage: "unknown" | "gaps" | "sampled_each_hour";
    groupedRequests: number | null;
  };
  groupedRequests: number | null;
};
function weeklySummary(report: WeeklyReport) {
  const observed = report.observations;
  if (observed) {
    if (observed.coverage === "unknown")
      return "No DNS activity was recorded. Coverage is unknown for this week.";
    const coverage =
      observed.coverage === "gaps"
        ? "Some hours had no DNS observations."
        : "DNS activity was sampled every hour.";
    return `Grouped blocked requests observed: ${observed.groupedRequests}. ${coverage} Activity between observations is unknown.`;
  }
  if (report.status === "awaiting_first_week")
    return "The first full calendar week after agreement is still in progress.";
  if (report.status === "unavailable")
    return "No report data is available for this week.";
  return "Grouped blocked requests: " + report.groupedRequests;
}

function WeekResult({
  report,
  activity,
}: {
  report: WeeklyReport;
  activity: LiveActivity;
}) {
  const date = (n: number) =>
    new Date(n).toLocaleDateString(undefined, {
      month: "short",
      day: "numeric",
      timeZone: "UTC",
    });
  return (
    <div className="sample" role="status">
      {activity.status !== "off" && (
        <>
          <strong>This week so far</strong>
          <p>
            {activity.status === "observed"
              ? "Grouped requests observed: " + activity.groupedRequests
              : activity.status === "awaiting_source"
                ? "Activity reporting hasn’t been connected for the designated phone yet."
                : "Waiting for the first reported block."}
          </p>
        </>
      )}
      <strong>
        {date(report.weekStart)} – {date(report.weekEnd - 1)} · UTC
      </strong>
      <p>{weeklySummary(report)}</p>
    </div>
  );
}
export function ReportPreview() {
  return (
    <section className="panel report-panel">
      <div className="panelhead">
        <span className="icon-box">
          <ClipboardList size={21} />
        </span>
        <span className="chip">Preview</span>
      </div>
      <h2>Weekly report</h2>
      <p>
        Partners agree to see grouped, blocked adult-category DNS requests
        observed on one designated phone during the week.
      </p>
      <div className="report-count">
        <span>Grouped requests observed</span>
        <strong>—</strong>
      </div>
      <small>
        Activity between DNS observations is unknown. Background activity can generate requests.
      </small>
      <div className="scope-note">
        Partners see the weekly count. Both can also enable live counts and
        check-in emails. Domain names and personal check-ins stay private.
      </div>
    </section>
  );
}

export function AccountAgreements({
  username,
  overviewDevices,
  devices,
}: {
  username: string;
  overviewDevices?: Device[];
  devices: Device[];
}) {
  const [opened, setOpened] = useState<{
    id: string;
    report: WeeklyReport;
    activity: LiveActivity;
  } | null>(null);
  const [rows, setRows] = useState<Agreement[]>([]);
  const [deviceId, setDeviceId] = useState("");
  const [returnDevice, setReturnDevice] = useState("");
  const [recipient, setRecipient] = useState("");
  const [consent, setConsent] = useState(false);
  const [confirmShare, setConfirmShare] = useState<string | null>(null);
  const [adding, setAdding] = useState(false);
  const [busy, setBusy] = useState(true);
  const [loaded, setLoaded] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const run = useCallback(
    async (call: () => Promise<{ data: Agreement[] }>) => {
      setBusy(true);
      setError("");
      setNotice("");
      setOpened(null);
      setReportId(null);
      try {
        setRows((await call()).data);
        setLoaded(true);
        return true;
      } catch (e) {
        setError(
          axios.isAxiosError(e) && typeof e.response?.data?.message === "string"
            ? e.response.data.message
            : "Unable to load agreements. Please try again.",
        );
        return false;
      } finally {
        setBusy(false);
      }
    },
    [],
  );
  const load = useCallback(() => run(() => api.get("/agreements")), [run]);
  useEffect(() => {
    void load();
  }, [load]);
  async function respond(id: string, action: "accept" | "decline" | "revoke", deviceId?: string | null) {
    if (await run(() => api.patch("/agreements/" + id, { action, scope, deviceId }))) {
      setNotice(
        action === "accept"
          ? "Invitation accepted."
          : action === "decline"
            ? "Invitation declined."
            : "Access revoked.",
      );
    }
  }
  const [reportId, setReportId] = useState<string | null>(null);
  useEffect(() => {
    if (!reportId) return;
    let active = true;
    let timer: ReturnType<typeof setTimeout>;
    async function loadReport() {
      try {
        const [report, activity] = await Promise.all([
          api.get<WeeklyReport>("/agreements/" + reportId + "/report"),
          api.get<LiveActivity>("/agreements/" + reportId + "/activity"),
        ]);
        if (active) {
          setOpened({
            id: reportId!,
            report: report.data,
            activity: activity.data,
          });
          timer = setTimeout(loadReport, 15000);
        }
      } catch {
        if (active) {
          setOpened(null);
          setReportId(null);
          setError(
            "Report unavailable. Refresh your agreements to check access.",
          );
        }
      }
    }
    void loadReport();
    return () => {
      active = false;
      clearTimeout(timer);
    };
  }, [reportId]);
  function openReport(id: string) {
    setError("");
    setOpened(null);
    setReportId(id === reportId ? null : id);
  }
  const reportingPhones = devices.filter((device) => device.state === "paired");
  function phonePicker(value: string, onChange: (id: string) => void) {
    return (
      <label className="reporting-phone">
        Reporting phone
        <select required value={value} onChange={(event) => onChange(event.target.value)}>
          <option value="">Choose a connected phone</option>
          {reportingPhones.map((device) => (
            <option key={device.id} value={device.id}>
              {device.name} · {device.id.slice(-6)}{device.checkedAt ? " · Checked " + new Date(device.checkedAt).toLocaleString() : ""}
            </option>
          ))}
        </select>
      </label>
    );
  }
  function agreement(row: Agreement) {
    const outgoing = row.owner === username;
    const reverse = current.find(
      (other) => other.owner === row.recipient && other.recipient === row.owner,
    );
    const offerReturn = !outgoing && row.status === "Connected" && !reverse;
    let sharingDetail = "Weekly grouped counts";
    if (row.status === "Pending") {
      const expires = new Date(row.expiresAt).toLocaleDateString(undefined, {
        month: "short",
        day: "numeric",
      });
      sharingDetail = "Invitation expires " + expires;
    } else if (row.status === "Connected" && reverse) {
      sharingDetail =
        reverse.status === "Connected"
          ? "Sharing both ways"
          : "Return invitation pending";
    }
    return (
      <li className="agreement" key={row.id}>
        <div className="person-line">
          <span className="icon-box">
            {row.status === "Pending" ? (
              <Mail size={18} />
            ) : (
              <UsersRound size={18} />
            )}
          </span>
          <div>
            <strong>{outgoing ? row.recipient : row.owner}</strong>
            <small>
              {row.status === "Pending"
                ? outgoing
                  ? "Waiting for their response"
                  : "Invited you to receive their report"
                : outgoing
                  ? "Your weekly report"
                  : "Their weekly report"}
            </small>
          </div>
          <span className="chip" data-status={row.status}>
            {row.status}
          </span>
        </div>
        <small className="agreement-detail">{sharingDetail}</small>
        {row.reportingDeviceName && (
          <small className="agreement-detail">Reporting phone · {row.reportingDeviceName}</small>
        )}
        {row.needsRenewal && (row.status === "Connected" || row.status === "Pending") && (
          <p className="agreement-detail">Send a new invitation to confirm the reporting phone and recipient.</p>
        )}
        <div className="row-actions">
          {outgoing && row.needsRenewal && (row.status === "Connected" || row.status === "Pending") && (
            <button className="secondary" disabled={busy} onClick={() => {
              setRecipient(row.recipient);
              setDeviceId("");
              setConsent(false);
              setAdding(true);
            }}>Renew invitation</button>
          )}
          {row.status === "Pending" && !outgoing && (
            <>
              <button
                className="primary"
                disabled={busy || row.needsRenewal}
                onClick={() => respond(row.id, "accept", row.reportingDeviceId)}
              >
                <Check size={15} /> Accept invitation
              </button>
              <button
                className="secondary"
                disabled={busy}
                onClick={() => respond(row.id, "decline")}
              >
                Decline
              </button>
            </>
          )}
          {row.status === "Connected" && (
            <button
              disabled={busy}
              className="secondary"
              aria-expanded={reportId === row.id}
              onClick={() => openReport(row.id)}
            >
              {reportId === row.id
                ? "Close weekly report"
                : "View weekly report"}
            </button>
          )}
          {outgoing && row.status === "Pending" && (
            <button
              className="textlink"
              disabled={busy}
              onClick={() => respond(row.id, "revoke")}
            >
              Cancel invitation
            </button>
          )}
        </div>
        {opened?.id === row.id && (
          <WeekResult report={opened.report} activity={opened.activity} />
        )}
        {row.status === "Connected" && (
          <details className="sharing-settings">
            <summary>Sharing settings</summary>
            {row.status === "Connected" && !row.needsRenewal && row.recipient.includes("@") && (
              <div className="agreement-detail">
                <label className="consent">
                  <input
                    type="checkbox"
                    disabled={busy}
                    checked={outgoing ? row.ownerAlerts : row.partnerAlerts}
                    onChange={(e) => {
                      const enabled = e.target.checked;
                      void run(() =>
                        api.patch("/agreements/" + row.id + "/alerts", {
                          enabled,
                        }),
                      );
                    }}
                  />
                  Check-in emails
                </label>
                <small>
                  {row.ownerAlerts && row.partnerAlerts
                    ? "Both agreed. The partner can receive at most one check-in email per hour. Additional blocks still count."
                    : "When both agree, share this week’s observed count and email the partner after a filter block. Up to one email per hour."}
                </small>
                <label className="consent">
                  <input type="checkbox" disabled={busy || (outgoing && !row.ownerGap)}
                    checked={outgoing ? row.ownerGap : row.partnerGap}
                    onChange={(event) => {
                      const enabled = event.target.checked;
                      void run(() => api.patch("/agreements/" + row.id + "/protection-gaps", { enabled }));
                    }} />
                  Protection-gap emails
                </label>
                <small>
                  {outgoing && !row.ownerGap && "Enable this on the designated reporting phone. "}
                  The phone checks DNS plus Screen Time access on iPhone or permission for selected app pauses on Android.
                  When both agree, the partner receives an email if a setting is off or after 48 hours without an update.
                  Offline phones and delayed background checks can miss updates.
                </small>
              </div>
            )}
            {offerReturn && (
              <div className="agreement-detail">
                {row.canShareBack ? (
                  confirmShare === row.id ? (
                    <>
                      <p>
                        Invite {row.owner} to see weekly blocked-request counts
                        from the phone you choose. Sharing starts when they accept.
                      </p>
                      {phonePicker(returnDevice, setReturnDevice)}
                      <div className="row-actions">
                        <button
                          className="primary"
                          disabled={busy || !returnDevice}
                          onClick={async () => {
                            if (
                              await run(() =>
                                api.post(
                                  "/agreements/" + row.id + "/share-back",
                                  { scope, deviceId: returnDevice },
                                ),
                              )
                            ) {
                              setConfirmShare(null);
                              setReturnDevice("");
                              setNotice(
                                "Invitation sent. Your partner can accept it in Logos.",
                              );
                            }
                          }}
                        >
                          Send invitation
                        </button>
                        <button
                          className="textlink"
                          disabled={busy}
                          onClick={() => setConfirmShare(null)}
                        >
                          Cancel
                        </button>
                      </div>
                    </>
                  ) : (
                    <button
                      className="secondary"
                      disabled={busy}
                      onClick={() => setConfirmShare(row.id)}
                    >
                      Share my report too
                    </button>
                  )
                ) : (
                  <small>
                    To share your report back, first sign in to Logos on your
                    iPhone.
                  </small>
                )}
              </div>
            )}
            <button
              className="textlink"
              disabled={busy}
              onClick={() => respond(row.id, "revoke")}
            >
              {outgoing
                ? "Stop sharing my report"
                : "Stop receiving this report"}
            </button>
          </details>
        )}
      </li>
    );
  }
  const current = rows.filter(
    (a) => a.status === "Connected" || a.status === "Pending",
  );
  const past = rows.filter(
    (a) => a.status !== "Connected" && a.status !== "Pending",
  );
  const connected = new Set(
    current
      .filter((a) => a.status === "Connected")
      .map((a) => (a.owner === username ? a.recipient : a.owner)),
  ).size;
  const pending = current.filter((a) => a.status === "Pending").length;
  const phones = overviewDevices
    ?.filter((d) => d.state === "paired")
    .sort((a, b) => (b.checkedAt ?? 0) - (a.checkedAt ?? 0));
  return (
    <>
      {phones && (
        <div className="account-stats" aria-label="Account summary">
          {[
            {
              title: "Connected devices",
              value: phones.length,
              Icon: Smartphone,
              href: "/dashboard/devices",
            },
            {
              title: "Connected partners",
              value: loaded ? connected : "—",
              Icon: UsersRound,
              href: "/dashboard/partners",
            },
            {
              title: "Pending invitations",
              value: loaded ? pending : "—",
              Icon: Mail,
              href: "/dashboard/partners",
            },
          ].map(({ title, value, Icon, href }) => (
            <Link key={title} href={href} className="account-stat">
              <span>
                <Icon size={17} />
                {title}
              </span>
              <strong>{value}</strong>
              <ArrowUpRight size={15} aria-hidden="true" />
            </Link>
          ))}
        </div>
      )}
      <div className="dashboard-grid agreement-layout">
        <div>
          <section className="panel partner-directory">
            <div className="panelhead directory-head">
              <div>
                <h2>Your partners</h2>
                {loaded && !phones && (
                  <small>
                    {connected} connected · {pending} pending
                  </small>
                )}
              </div>
              <div className="directory-tools">
                <button
                  className="icon-button"
                  aria-label="Refresh agreements"
                  disabled={busy}
                  onClick={load}
                >
                  <RefreshCw size={16} />
                </button>
                {!adding && (
                  <button
                    className="primary"
                    disabled={busy}
                    onClick={() => {
                      setAdding(true);
                      setNotice("");
                    }}
                  >
                    <Plus size={16} />
                    Add partner
                  </button>
                )}
              </div>
            </div>
            {error && (
              <p role="alert" className="error">
                {error}
              </p>
            )}
            {notice && (
              <p role="status" className="notice">
                {notice}
              </p>
            )}
            {!loaded && busy && <p role="status">Loading agreements…</p>}
            {adding && (
              <form
                className="account-form invite-form"
                onSubmit={async (e) => {
                  e.preventDefault();
                  if (!consent || busy || !deviceId) return;
                  if (
                    await run(() =>
                      api.post("/agreements", {
                        username: recipient.trim(),
                        scope,
                        deviceId,
                      }),
                    )
                  ) {
                    setAdding(false);
                    setConsent(false);
                    setRecipient("");
                    setDeviceId("");
                    setNotice(
                      "Invitation ready. Your partner can sign in to Logos to respond.",
                    );
                  }
                }}
              >
                <div className="panelhead">
                  <h3>Invite a partner</h3>
                  <button
                    type="button"
                    className="icon-button"
                    disabled={busy}
                    aria-label="Close invitation"
                    onClick={() => {
                      setAdding(false);
                      setConsent(false);
                      setRecipient("");
                      setDeviceId("");
                    }}
                  >
                    <X size={16} />
                  </button>
                </div>
                <label>
                  Partner email or pilot username
                  <input
                    autoFocus
                    required
                    maxLength={254}
                    value={recipient}
                    onChange={(e) => {
                      setRecipient(e.target.value);
                      setConsent(false);
                    }}
                  />
                </label>
                {phonePicker(deviceId, (id) => { setDeviceId(id); setConsent(false); })}
                {!reportingPhones.length && <small>Connect a phone in Logos before inviting a partner.</small>}
                <small>
                  The invitation appears in their Logos account for seven days.
                  Email invitations link to Partners. Counts are visible after
                  sign-in.
                </small>
                <details>
                  <summary>How reporting works</summary>
                  <small>
                    On a designated phone using Logos DNS or an enrolled Gateway
                    connection, Logos counts blocked requests. Logos groups
                    retries by domain and keeps the weekly total for 30 days.
                    Either person can end sharing and remove the stored totals.
                  </small>
                </details>
                <label className="consent">
                  <input
                    type="checkbox"
                    checked={consent}
                    onChange={(e) => setConsent(e.target.checked)}
                  />
                  I agree to share weekly grouped counts from the selected
                  phone once they accept.
                </label>
                <button
                  className="primary"
                  disabled={busy || !consent || !deviceId || !recipient.trim()}
                >
                  Create invitation
                </button>
              </form>
            )}
            {loaded &&
              (current.length ? (
                <>
                  {[
                    {
                      title: "Invitations",
                      items: current.filter((a) => a.status === "Pending"),
                    },
                    {
                      title: "Reports you share",
                      items: current.filter(
                        (a) => a.status === "Connected" && a.owner === username,
                      ),
                    },
                    {
                      title: "Reports you receive",
                      items: current.filter(
                        (a) => a.status === "Connected" && a.owner !== username,
                      ),
                    },
                  ]
                    .filter((group) => group.items.length)
                    .map((group) => (
                      <section key={group.title} className="report-direction">
                        <h3>{group.title}</h3>
                        <ul>{group.items.map(agreement)}</ul>
                      </section>
                    ))}
                </>
              ) : (
                <div className="quiet-empty">
                  <UsersRound size={24} />
                  <h3>No partners yet</h3>
                  <small>Choose someone you trust to check in with.</small>
                </div>
              ))}
          </section>
          {past.length > 0 && (
            <details className="panel">
              <summary>Past agreements ({past.length})</summary>
              <ul>{past.map(agreement)}</ul>
            </details>
          )}
        </div>
        {phones ? (
          <section className="panel checks-panel">
            <div className="panelhead">
              <h2>Device checks</h2>
              <Link
                className="icon-button"
                href="/dashboard/devices"
                aria-label="Manage devices"
              >
                <ArrowUpRight size={16} />
              </Link>
            </div>
            {phones.length ? (
              <ul className="workspace-devices">
                {phones.slice(0, 3).map((device) => (
                  <DeviceRow key={device.id} device={device} />
                ))}
              </ul>
            ) : (
              <p>
                Sign in on your phone to connect it. Its latest safe check will
                appear here.
              </p>
            )}
            {phones.length > 3 && (
              <Link className="textlink" href="/dashboard/devices">
                View all devices →
              </Link>
            )}
          </section>
        ) : (
          <aside className="panel report-panel">
            <h2>What gets shared</h2>
            <p>
              Your partner sees a weekly count of grouped filter blocks. Website
              names and personal check-ins stay private.
            </p>
            <details>
              <summary>How two-way sharing works</summary>
              <p>
                Once you receive someone’s report, connect your own iPhone and
                choose “Share my report too.” They can then accept your
                invitation. Either direction can be ended separately.
              </p>
            </details>
          </aside>
        )}
      </div>
    </>
  );
}
