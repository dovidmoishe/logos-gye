"use client";

import axios from "axios";
import Link from "next/link";
import { useEffect, useState, type FormEvent } from "react";
import { accountAPI, emailAuthAPI } from "../../lib/account";

type Stage =
  | { kind: "loading" }
  | { kind: "email" }
  | { kind: "code"; email: string; challenge: string }
  | { kind: "legacy" }
  | { kind: "confirm"; username: string }
  | { kind: "deleted" };

export function DeletionForm() {
  const [stage, setStage] = useState<Stage>({ kind: "loading" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    const controller = new AbortController();
    accountAPI.get<{ username: string }>("", { signal: controller.signal }).then(
      ({ data }) => setStage({ kind: "confirm", username: data.username }),
      () => {
        if (!controller.signal.aborted) setStage({ kind: "email" });
      },
    );
    return () => controller.abort();
  }, []);

  function go(next: Stage) {
    setError("");
    setStage(next);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    setBusy(true);
    setError("");
    try {
      switch (stage.kind) {
        case "email": {
          const email = String(data.get("email")).trim();
          const result = await emailAuthAPI.post<{ challenge: string }>("/otp", { email }, { timeout: 30000 });
          setStage({ kind: "code", email, challenge: result.data.challenge });
          break;
        }
        case "code": {
          const result = await emailAuthAPI.post<{ user: { email: string } }>("/verify", {
            email: stage.email,
            challenge: stage.challenge,
            token: String(data.get("code")).trim(),
            client: "web",
            existingOnly: true,
          });
          setStage({ kind: "confirm", username: result.data.user.email });
          break;
        }
        case "legacy": {
          const result = await accountAPI.post<{ username: string }>("/login", {
            username: String(data.get("username")),
            password: String(data.get("password")),
          });
          setStage({ kind: "confirm", username: result.data.username });
          break;
        }
        case "confirm":
          await accountAPI.post("/delete", { confirmation: "DELETE" });
          setStage({ kind: "deleted" });
          break;
      }
    } catch (failure) {
      if (stage.kind === "confirm" && axios.isAxiosError(failure) && failure.response?.status === 401) {
        setStage({ kind: "email" });
        setError("Your session expired. Verify your email to continue.");
      } else {
        const detail: unknown = axios.isAxiosError(failure) ? failure.response?.data?.message : undefined;
        setError(typeof detail === "string" ? detail : "Could not complete the request. Please try again.");
      }
    } finally {
      setBusy(false);
    }
  }

  if (stage.kind === "loading") return <p role="status">Checking your session…</p>;
  if (stage.kind === "deleted") {
    return <section aria-live="polite"><h2>Your account was deleted</h2><Link href="/">Back to Logos</Link></section>;
  }

  return (
    <form key={stage.kind} onSubmit={submit}>
      <fieldset disabled={busy}>
        {stage.kind === "email" && <>
          <label htmlFor="delete-email">Email address</label>
          <input id="delete-email" name="email" type="email" autoComplete="email" required />
          <button type="submit">Send verification code</button>
          <button className="link-button" type="button" onClick={() => go({ kind: "legacy" })}>Use an older username account</button>
        </>}
        {stage.kind === "code" && <>
          <p>Enter the code sent to <strong>{stage.email}</strong>.</p>
          <label htmlFor="delete-code">Email code</label>
          <input id="delete-code" name="code" inputMode="numeric" autoComplete="one-time-code" pattern="[0-9]{6}|[0-9]{8}" maxLength={8} required />
          <button type="submit">Verify email</button>
          <button className="link-button" type="button" onClick={() => go({ kind: "email" })}>Change email or request a new code</button>
        </>}
        {stage.kind === "legacy" && <>
          <label htmlFor="delete-username">Username</label>
          <input id="delete-username" name="username" autoComplete="username" required />
          <label htmlFor="delete-password">Password</label>
          <input id="delete-password" name="password" type="password" autoComplete="current-password" required />
          <button type="submit">Verify account</button>
          <button className="link-button" type="button" onClick={() => go({ kind: "email" })}>Use email instead</button>
        </>}
        {stage.kind === "confirm" && <>
          <p>Signed in as <strong>{stage.username}</strong>.</p>
          <label className="delete-confirmation"><input type="checkbox" required /> I understand that this permanently deletes my account.</label>
          <button className="delete-button" type="submit">Permanently delete account</button>
          <Link href="/dashboard/privacy">Cancel</Link>
        </>}
      </fieldset>
      {busy && <p role="status">Working…</p>}
      {error && <p role="alert">{error}</p>}
    </form>
  );
}
