"use client";

import Link from "next/link";
import { ArrowUpRight, Shield } from "lucide-react";
import { useEffect, useRef, useState, type ReactNode } from "react";

export function LandingNavigation({ children }: { children: ReactNode }) {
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

  return (
    <>
      <span ref={marker} className="navScrollMarker" aria-hidden="true" />
      <header className="landingNav" data-scrolled={scrolled}>
        <nav aria-label="Main navigation">
          {children}
          <div className="navSections">
            <a className="insideLink" href="#inside">
              Inside<span className="insideWord"> Logos</span>
            </a>
            <a
              className="protectionLink"
              href="#protection"
              aria-label="Protection"
              title="Protection"
            >
              <Shield size={16} aria-hidden="true" />
              <span>Protection</span>
            </a>
          </div>
          <div className="navActions">
            <Link href="/dashboard" className="workspaceLink">
              Dashboard
            </Link>
            <a href="#waitlist-email" className="navJoin">
              Join waitlist <ArrowUpRight size={15} aria-hidden="true" />
            </a>
          </div>
        </nav>
      </header>
    </>
  );
}
