"use client";

import { Lighting } from "./lighting";
import { gsap } from "gsap";
import { ScrollTrigger } from "gsap/ScrollTrigger";
import { useLayoutEffect, useState, useRef, type ReactNode } from "react";

export function LandingMotion({ children }: { children: ReactNode }) {
  const [night, change] = useState(true);
  const page = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    gsap.registerPlugin(ScrollTrigger);
    const root = page.current!;
    const media = gsap.matchMedia();
    media.add("(prefers-reduced-motion: no-preference)", () => {
      const select = gsap.utils.selector(root);
      if (window.scrollY === 0) {
        gsap
          .timeline({ defaults: { ease: "power3.out", duration: 0.85 } })
          .from(select(".heroCopy > *"), { opacity: 0, y: 22, stagger: 0.085 })
          .from(
            select(".phoneGallery"),
            { opacity: 0, y: 36, rotate: 2 },
            0.12,
          );
      }
      gsap.to(select(".heroPhones"), {
        yPercent: -7,
        ease: "none",
        scrollTrigger: {
          trigger: select(".hero")[0],
          start: "top top",
          end: "bottom top",
          scrub: 0.45,
        },
      });
      for (const row of select(".chapter, .steps, .faq, .join")) {
        gsap.from(row.children, {
          y: 32,
          opacity: 0.2,
          stagger: 0.1,
          duration: 0.8,
          ease: "power3.out",
          scrollTrigger: { trigger: row, start: "top 92%", once: true },
        });
      }
      const answers = select(".faq details, .chapter details");
      function reveal(this: HTMLDetailsElement) {
        if (this.open)
          gsap.fromTo(
            this.querySelector("p"),
            { height: 0, opacity: 0 },
            {
              height: "auto",
              opacity: 1,
              duration: 0.32,
              ease: "power2.out",
              clearProps: "height,opacity",
              overwrite: true,
            },
          );
      }
      answers.forEach((el) => el.addEventListener("toggle", reveal));
      return () =>
        answers.forEach((el) => el.removeEventListener("toggle", reveal));
    });
    return () => media.revert();
  }, []);
  return (
    <Lighting.Provider value={{ night, change }}>
      <main
        data-sky={night ? "night" : "dawn"}
        className="landing"
        id="top"
        ref={page}
      >
        {children}
      </main>
    </Lighting.Provider>
  );
}
