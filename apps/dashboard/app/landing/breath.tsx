"use client";

import { gsap } from "gsap";
import { useEffect, useRef, useState } from "react";

export function Breath() {
  const orb = useRef<HTMLDivElement>(null);
  const [phase, setPhase] = useState("Take a breath");
  const active = phase === "Breathe in" || phase === "Breathe out";
  useEffect(() => {
    if (!active) return;
    const media = gsap.matchMedia();
    media.add(
      { reduce: "(prefers-reduced-motion: reduce)", all: "all" },
      (context) => {
        const scale = context.conditions?.reduce ? 1 : 1.42;
        setPhase("Breathe in");
        gsap
          .timeline({ defaults: { duration: 4, ease: "sine.inOut" } })
          .to(orb.current, { scale })
          .call(() => setPhase("Breathe out"))
          .to(orb.current, { scale: 1 })
          .call(() => setPhase("Well done"));
      },
    );
    return () => media.revert();
  }, [active]);
  return (
    <div className="breathDemo">
      <div ref={orb} className="breathOrb" />
      <strong aria-live="polite">{phase}</strong>
      <button
        type="button"
        onClick={() => setPhase(active ? "Take a breath" : "Breathe in")}
      >
        {active ? "Stop" : phase === "Well done" ? "Try again" : "Try a pause"}
      </button>
    </div>
  );
}
