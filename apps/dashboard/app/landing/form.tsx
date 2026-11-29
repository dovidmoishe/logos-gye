"use client";
import axios from "axios";
import { useState, type FormEvent } from "react";
import { CircleCheck } from "lucide-react";

export function WaitlistForm() {
  const [state, setState] = useState<"idle" | "sending" | "joined">("idle");
  const [error, setError] = useState("");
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
  if (state === "joined")
    return (
      <div id="waitlist-email" className="joined" role="status" tabIndex={-1}>
        <CircleCheck /> You’re on the waitlist.
      </div>
    );
  return (
    <form onSubmit={join}>
      <label htmlFor="waitlist-email">Email address</label>
      <div className="entry">
        <input
          id="waitlist-email"
          name="email"
          type="email"
          placeholder="you@example.com"
          required
          autoComplete="email"
          maxLength={254}
        />
        <button disabled={state === "sending"}>
          {state === "sending" ? "Joining…" : "Join the waitlist"}{" "}
        </button>
      </div>
      {error ? (
        <p role="alert">{error}</p>
      ) : (
        <small>Get an email when Logos opens for iPhone and Android.</small>
      )}
    </form>
  );
}
