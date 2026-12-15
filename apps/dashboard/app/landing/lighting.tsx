"use client";

import { Moon, Sun } from "lucide-react";
import { createContext, useContext, useRef, type MouseEvent } from "react";
import { flushSync } from "react-dom";

export const Lighting = createContext({
  night: true,
  change: (_night: boolean) => {},
});

export function SkyToggle() {
  const { night, change } = useContext(Lighting);
  const next = night ? "dawn" : "night";
  const busy = useRef(false);

  async function switchLight(event: MouseEvent<HTMLButtonElement>) {
    if (busy.current) return;
    const button = event.currentTarget;
    busy.current = true;
    try {
      const art = new Image();
      art.src = "/landing/" + next + ".webp";
      await art.decode().catch(() => {});
      if (!button.isConnected) return;
      if (
        !document.startViewTransition ||
        matchMedia("(prefers-reduced-motion: reduce)").matches
      ) {
        change(!night);
        return;
      }
      const { left, top, width, height } = button.getBoundingClientRect();
      const root = document.documentElement;
      root.classList.add("changing-sky");
      root.style.setProperty(
        "--sky-origin",
        left + width / 2 + "px " + (top + height / 2) + "px",
      );
      try {
        await document.startViewTransition(() =>
          flushSync(() => change(!night)),
        ).finished;
      } finally {
        root.classList.remove("changing-sky");
        root.style.removeProperty("--sky-origin");
      }
    } finally {
      busy.current = false;
    }
  }

  return (
    <button
      type="button"
      className="skyToggle"
      onClick={switchLight}
      aria-label={"Switch to " + next}
      title={"Switch to " + next}
    >
      {night ? <Sun size={19} /> : <Moon size={18} />}
    </button>
  );
}
