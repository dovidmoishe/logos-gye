"use client";

import axios from "axios";
import Link from "next/link";
import { useEffect, useRef, useState, type FormEvent } from "react";
import { CircleCheck } from "lucide-react";

export function WaitlistForm() {
  const [state, setState] = useState<"idle" | "sending" | "joined">("idle");
  const [error, setError] = useState("");
  const confirmation = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (state === "joined") confirmation.current?.focus();
  }, [state]);

  async function join(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (state !== "idle") return;
    const email = new FormData(event.currentTarget).get("email");
    setState("sending");
    setError("");
    try {
      await axios.post("/api/waitlist", { email }, { timeout: 12000 });
      setState("joined");
    } catch (e) {
      const status = axios.isAxiosError(e) && e.response?.status;
      setError(
        status === 429
          ? "Too many attempts. Try again in a minute."
          : status === 400
            ? "Check your email address."
            : "We couldn’t save your email. Please try again.",
      );
      setState("idle");
    }
  }

  const joined = state === "joined";
  return (
    <div>
      <div
        id={joined ? "waitlist-email" : undefined}
        className={joined ? "joined" : undefined}
        ref={confirmation}
        role="status"
        tabIndex={-1}
      >
        {joined && <><CircleCheck aria-hidden="true" /> You’re on the waitlist.</>}
      </div>
      <form onSubmit={join} hidden={joined}>
        <label htmlFor="waitlist-email">Email address</label>
        <div className="entry">
          <input
            id={joined ? undefined : "waitlist-email"}
            name="email"
            type="email"
            placeholder="Email address"
            required
            autoComplete="email"
            maxLength={254}
          />
          <button aria-disabled={state === "sending"}>
            {state === "sending" ? "Joining…" : "Join the waitlist"}
          </button>
        </div>
        <p role="alert">{error}</p>
        <small>Get an email when Logos opens for iPhone and Android.</small>
      </form>
      <p><Link href="/privacy">Privacy, support, and leaving the waitlist</Link></p>
    </div>
  );
}
