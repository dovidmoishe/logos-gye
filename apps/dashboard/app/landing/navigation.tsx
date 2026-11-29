"use client";

import Link from "next/link";
import { ArrowUpRight, Menu } from "lucide-react";
import { useEffect, useRef, useState, type ReactNode } from "react";

export function LandingNavigation({ children }: { children: ReactNode }) {
  const menu = useRef<HTMLDetailsElement>(null);
  const marker = useRef<HTMLSpanElement>(null);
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
          <div className="navSections">
            <a className="insideLink" href="#inside">
              Inside Logos
            </a>
            <a className="protectionLink" href="#protection">
              Protection
            </a>
          </div>
          <div className="navActions">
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
                <a href="#inside">Inside Logos</a>
                <a href="#protection">Protection</a>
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
