"use client";

import { SkyToggle } from "./lighting";
import Link from "next/link";
import { ArrowUpRight, Menu } from "lucide-react";
import { useEffect, useRef, useState, type ReactNode } from "react";

const sections = [
  ["protection", "Protection"],
  ["scripture", "Scripture"],
  ["partners", "Partners"],
  ["how", "How it works"],
];

export function LandingNavigation({ children }: { children: ReactNode }) {
  const menu = useRef<HTMLDetailsElement>(null);
  const marker = useRef<HTMLSpanElement>(null);
  const [current, setCurrent] = useState("");
  const [scrolled, setScrolled] = useState(false);

  useEffect(() => {
    if (!marker.current) return;
    const observer = new IntersectionObserver(([entry]) => {
      setScrolled(!entry.isIntersecting && entry.boundingClientRect.top < 0);
    });
    observer.observe(marker.current);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          const id = entry.target.id;
          setCurrent((previous) =>
            entry.isIntersecting ? id : previous === id ? "" : previous,
          );
        }
      },
      { rootMargin: "-25% 0px -50% 0px" },
    );
    for (const [id] of sections) {
      const section = document.getElementById(id);
      if (section) observer.observe(section);
    }
    return () => observer.disconnect();
  }, []);

  const links = sections.map(([id, label]) => (
    <a
      key={id}
      href={"#" + id}
      aria-current={current === id ? "location" : undefined}
    >
      {label}
    </a>
  ));

  useEffect(() => {
    const dismissOutside = (event: PointerEvent) => {
      if (menu.current?.open && !menu.current.contains(event.target as Node)) {
        menu.current.open = false;
      }
    };
    document.addEventListener("pointerdown", dismissOutside);
    return () => document.removeEventListener("pointerdown", dismissOutside);
  }, []);

  return (
    <>
      <span ref={marker} className="navScrollMarker" aria-hidden="true" />
      <header className="landingNav" data-scrolled={scrolled}>
        <nav aria-label="Main navigation">
          {children}
          <div className="navSections">{links}</div>
          <div className="navActions">
            <SkyToggle />
            <Link href="/dashboard" className="workspaceLink">
              Dashboard
            </Link>
            <a href="#waitlist-email" className="navJoin">
              Join waitlist <ArrowUpRight size={15} aria-hidden="true" />
            </a>
            <details
              ref={menu}
              className="mobileNavMenu"
              onBlur={(event) => {
                if (!event.currentTarget.contains(event.relatedTarget)) {
                  event.currentTarget.open = false;
                }
              }}
              onKeyDown={(event) => {
                if (event.key === "Escape" && event.currentTarget.open) {
                  event.currentTarget.open = false;
                  event.currentTarget.querySelector("summary")?.focus();
                }
              }}
            >
              <summary aria-label="Navigation menu">
                <Menu size={20} />
              </summary>
              <div
                className="mobileNavLinks"
                onClick={() => {
                  if (menu.current) menu.current.open = false;
                }}
              >
                {links}
                <Link href="/dashboard">
                  Dashboard <ArrowUpRight size={15} />
                </Link>
              </div>
            </details>
          </div>
        </nav>
      </header>
    </>
  );
}
