"use client";

import { animate, inView, scroll } from "framer-motion";
import { useEffect, useRef, type ReactNode } from "react";

export function LandingMotion({ children }: { children: ReactNode }) {
  const page = useRef<HTMLElement>(null);

  useEffect(() => {
    const root = page.current;
    if (!root) return;
    const preference = window.matchMedia("(prefers-reduced-motion: reduce)");
    let stop = () => {};

    function configure() {
      stop();
      stop = () => {};
      if (preference.matches || !root) return;

      const cleanup: (() => void)[] = [];
      const gallery = root.querySelector<HTMLElement>(".phoneGallery");
      const phones = gallery?.querySelector<HTMLElement>(".heroPhones");
      if (gallery && phones) {
        const lift = animate(phones, { y: [18, 0, -18], scale: [0.96, 1, 1.025] }, { ease: "linear" });
        const detach = scroll(lift, {
          target: gallery,
          offset: ["start end", "end start"],
        });
        cleanup.push(() => {
          detach();
          lift.cancel();
          phones.style.removeProperty("transform");
        });
      }

      const tiles = root.querySelectorAll<HTMLElement>(".tile");
      const disconnect = inView(Array.from(tiles), element => {
        const reveal = animate(element, { y: [18, 0], opacity: [0.82, 1] }, {
          duration: 0.42,
          ease: [0.22, 1, 0.36, 1],
        });
        cleanup.push(() => {
          reveal.cancel();
          if (element instanceof HTMLElement) {
            element.style.removeProperty("opacity");
            element.style.removeProperty("transform");
          }
        });
      }, { amount: 0.12 });
      cleanup.push(disconnect);
      stop = () => { cleanup.forEach(dispose => dispose()); };
    }

    configure();
    preference.addEventListener("change", configure);
    return () => {
      stop();
      preference.removeEventListener("change", configure);
    };
  }, []);

  return <main className="landing" id="top" ref={page}>{children}</main>;
}
