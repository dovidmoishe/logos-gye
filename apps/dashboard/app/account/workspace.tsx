"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import axios from "axios";
import Link from "next/link";
import { accountAPI as client, emailAuthAPI } from "../../lib/account";
import { AccountAgreements, ReportPreview } from "./agreements";
import { WorkspaceShell, type Section } from "./shell";
import { BookOpen, Smartphone } from "lucide-react";

import { DeviceRow, type Device } from "./devices";

type Account = { username: string; devices: Device[] };
export function AccountWorkspace({ section }: { section: Section }) {
  const [account, setAccount] = useState<Account | null>(null),
    [loading, setLoading] = useState(true);
  const [legacy, setLegacy] = useState(false);
  const [notice, setNotice] = useState("");
  const [sentTo, setSentTo] = useState<string | null>(null);
  const [code, setCode] = useState("");
  const [email, setEmail] = useState("");
  const [busy, setBusy] = useState(false),
    [error, setError] = useState("");
  const [username, setUsername] = useState(""),
    [password, setPassword] = useState(""),
    [name, setName] = useState("My iPhone");
  const [enrollment, setEnrollment] = useState<{
    id: string;
    code: string;
    expiresAt: number;
  } | null>(null);
  const challenge = useRef("");
  const refreshVersion = useRef(0);
  const refresh = useCallback(async () => {
    const version = ++refreshVersion.current;
    try {
      const result = await client.get<Account>("");
      if (version === refreshVersion.current) setAccount(result.data);
    } catch (e) {
      if (version !== refreshVersion.current) return;
      if (axios.isAxiosError(e) && e.response?.status === 401) {
        setAccount(null);
        setEnrollment(null);
      } else throw e;
    }
  }, []);
  async function action(fn: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      await fn();
    } catch (e) {
      setError(
        axios.isAxiosError(e) && typeof e.response?.data?.message === "string"
          ? e.response.data.message
          : e instanceof Error
            ? e.message
            : "Request failed. Please try again.",
      );
    } finally {
      setBusy(false);
    }
  }
  function resetCode() {
    setCode("");
    challenge.current = "";
    setSentTo(null);
    setNotice("");
    setError("");
  }
  async function sendCode(address: string) {
    const { data } = await emailAuthAPI.post<{ challenge: string }>(
      "/otp",
      { email: address },
      { timeout: 30000 },
    );
    challenge.current = data.challenge;
    setSentTo(address);
    setCode("");
  }
  useEffect(() => {
    let mounted = true;
    const load = () => {
      void refresh()
        .catch(() => {
          if (mounted) setError("Unable to load your account.");
        })
        .finally(() => {
          if (mounted) setLoading(false);
        });
    };
    load();
    window.addEventListener("focus", load);
    return () => {
      mounted = false;
      ++refreshVersion.current;
      window.removeEventListener("focus", load);
    };
  }, [refresh]);
  const pages = {
    overview: {
      lead: "Your ",
      emphasis: "workspace",
      intro: "Your devices, partners, and weekly reports in one place.",
    },
    partners: {
      lead: "Accountability ",
      emphasis: "partners",
      intro: "Choose who receives your reports and whose reports you receive.",
    },
    devices: {
      lead: "Your ",
      emphasis: "devices",
      intro: "Review connected phones and their latest protection checks.",
    },
    privacy: {
      lead: "Privacy & ",
      emphasis: "sharing",
      intro: "See what your partner receives and manage their access.",
    },
  };
  const page = pages[section];
  return (
    <WorkspaceShell
      section={section}
      busy={busy}
      username={account?.username}
      logout={() =>
        void action(async () => {
          await client.delete("/session");
          setAccount(null);
          setEnrollment(null);
          setUsername("");
          setEmail("");
          setLegacy(false);
          resetCode();
        })
      }
    >
      <div className="heading workspace-heading">
        <div>
          <h1>
            {!loading && !account ? (
              <>
                Sign in to <em>Logos</em>
              </>
            ) : (
              <>
                {page.lead}
                <em>{page.emphasis}</em>
              </>
            )}
          </h1>
          {(account || loading) && <p>{page.intro}</p>}
        </div>
      </div>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      {loading ? (
        <p>Loading…</p>
      ) : !account ? (
        <>
          <div className="signin-spread">
            <form
              className="panel account-form workspace-signin"
              onSubmit={(e) => {
                e.preventDefault();
                if (busy) return;
                void action(async () => {
                  setNotice("");
                  if (legacy) {
                    await client.post("/login", { username, password });
                  } else if (sentTo) {
                    await emailAuthAPI.post("/verify", {
                      email: sentTo,
                      token: code,
                      challenge: challenge.current,
                      client: "web",
                    });
                  } else {
                    await sendCode(email.trim());
                    return;
                  }
                  setPassword("");
                  resetCode();
                  await refresh();
                });
              }}
            >
              <h2>
                {legacy
                  ? "Pilot sign-in"
                  : sentTo
                    ? "Check your email"
                    : "Continue with email"}
              </h2>
              {!legacy && !sentTo && (
                <p className="signin-hint">
                  We’ll email you a six-digit sign-in code.
                </p>
              )}
              {notice && <p role="status">{notice}</p>}
              {legacy ? (
                <>
                  <label>
                    Pilot username
                    <input
                      required
                      autoComplete="username"
                      value={username}
                      onChange={(e) => setUsername(e.target.value)}
                    />
                  </label>
                  <label>
                    Password
                    <input
                      required
                      type="password"
                      autoComplete="current-password"
                      maxLength={128}
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                    />
                  </label>
                </>
              ) : sentTo ? (
                <>
                  <p>Enter the 6-digit code sent to {sentTo}.</p>
                  <label>
                    Verification code
                    <input
                      autoFocus
                      required
                      type="text"
                      inputMode="numeric"
                      autoComplete="one-time-code"
                      pattern="[0-9]{6}"
                      maxLength={6}
                      value={code}
                      onChange={(e) =>
                        setCode(e.target.value.replace(/[^0-9]/g, ""))
                      }
                    />
                  </label>
                </>
              ) : (
                <label>
                  Email
                  <input
                    required
                    type="email"
                    autoComplete="email"
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                  />
                </label>
              )}
              <button
                className="primary"
                disabled={busy || Boolean(sentTo && code.length !== 6)}
              >
                {legacy ? "Sign in" : sentTo ? "Verify code" : "Send code"}
              </button>
              {sentTo ? (
                <>
                  <button
                    type="button"
                    className="textlink"
                    disabled={busy}
                    onClick={() =>
                      void action(async () => {
                        setNotice("");
                        await sendCode(sentTo);
                        setNotice("A new code was sent.");
                      })
                    }
                  >
                    Resend code
                  </button>
                  <button
                    type="button"
                    className="textlink"
                    disabled={busy}
                    onClick={resetCode}
                  >
                    Use another email
                  </button>
                </>
              ) : (
                <button
                  type="button"
                  className="textlink"
                  disabled={busy}
                  onClick={() => {
                    resetCode();
                    setPassword("");
                    setLegacy(!legacy);
                  }}
                >
                  {legacy
                    ? "Use a Logos account"
                    : "Use my existing pilot username"}
                </button>
              )}
            </form>
            <div className="signin-journal">
              <BookOpen size={23} aria-hidden="true" />
              <blockquote>
                The LORD is my shepherd; I shall not want.
              </blockquote>
              <p>Psalm 23:1 · KJV</p>
              <img
                src="/landing/keepsakes.webp"
                width="1340"
                height="432"
                alt=""
              />
            </div>
          </div>
          <details className="panel public-report">
            <summary>Preview a weekly report</summary>
            <ReportPreview />
          </details>
        </>
      ) : section === "partners" ? (
        <AccountAgreements key={account.username} username={account.username} devices={account.devices} />
      ) : section === "privacy" ? (
        <>
          <section className="panel permission-sheet">
            <h2>Consent &amp; access</h2>
            <dl>
              <div>
                <dt>Weekly reports</dt>
                <dd>
                  Once you both agree, a partner can see grouped counts of
                  blocked adult-site requests. Site names stay out of the
                  report.
                </dd>
              </div>
              <div>
                <dt>Check-in emails</dt>
                <dd>
                  You and your partner can each opt in to an email after a
                  block. Either person can turn those emails off.
                </dd>
              </div>
              <div>
                <dt>Private check-ins</dt>
                <dd>Your personal check-ins stay on your phone.</dd>
              </div>
              <div>
                <dt>Partner access</dt>
                <dd>
                  You can end an agreement or cancel an invitation at any time.
                  <Link className="textlink" href="/dashboard/partners">
                    Manage agreements →
                  </Link>
                </dd>
              </div>
              <div>
                <dt>Account deletion</dt>
                <dd><Link className="textlink" href="/delete-account">Delete your Logos account</Link></dd>
              </div>
            </dl>
          </section>
          <details className="panel public-report">
            <summary>Preview a weekly report</summary>
            <ReportPreview />
          </details>
        </>
      ) : section === "overview" ? (
        <AccountAgreements
          key={account.username}
          username={account.username}
          overviewDevices={account.devices}
          devices={account.devices}
        />
      ) : (
        <>
          <section className="panel">
            <div className="panelhead">
              <h2>Enrolled devices</h2>
              <button
                className="textlink"
                disabled={busy}
                onClick={() => action(refresh)}
              >
                Refresh
              </button>
            </div>
            {account.devices.length === 0 ? (
              <div className="quiet-empty">
                <Smartphone size={24} />
                <h3>No devices yet</h3>
                <small>Sign in to Logos on your phone to connect it.</small>
              </div>
            ) : (
              <ul className="workspace-devices">
                {account.devices.map((d) => (
                  <DeviceRow key={d.id} device={d}>
                    <button
                      className="textlink"
                      disabled={busy}
                      onClick={() =>
                        action(async () => {
                          await client.delete("/devices/" + d.id);
                          if (enrollment?.id === d.id) setEnrollment(null);
                          await refresh();
                        })
                      }
                    >
                      Disconnect
                    </button>
                  </DeviceRow>
                ))}
              </ul>
            )}
          </section>
          <details className="panel pairing-options">
            <summary>Connect an older or guest app</summary>
            <form
              className="panel account-form"
              onSubmit={(e) => {
                e.preventDefault();
                void action(async () => {
                  setEnrollment((await client.post("/devices", { name })).data);
                  await refresh();
                });
              }}
            >
              <h2>Enroll an iPhone</h2>
              <small>Signed in as {account.username}</small>
              <label>
                Device name
                <input
                  required
                  maxLength={80}
                  value={name}
                  onChange={(e) => setName(e.target.value)}
                />
              </label>
              <button disabled={busy} className="primary">
                Create pairing pass
              </button>
            </form>
            {enrollment &&
              account.devices.some(
                (d) => d.id === enrollment.id && d.state === "pending",
              ) && (
                <section className="panel account-form">
                  <h2>Pair on your iPhone</h2>
                  <p>
                    In Logos, open Protection → Dashboard connection. Paste this
                    pass before{" "}
                    {new Date(enrollment.expiresAt).toLocaleTimeString()}.
                  </p>
                  <input
                    aria-label="Pairing pass"
                    readOnly
                    value={
                      (process.env.NEXT_PUBLIC_PAIRING_ORIGIN ||
                        window.location.origin) +
                      "#" +
                      enrollment.code
                    }
                    onFocus={(e) => e.target.select()}
                  />
                  <small>
                    Single use. Your phone needs a trusted HTTPS address for
                    this dashboard. Localhost works in the iOS simulator.
                  </small>
                </section>
              )}
          </details>
        </>
      )}
    </WorkspaceShell>
  );
}
