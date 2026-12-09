"use client";

import { gsap } from "gsap";
import { useLayoutEffect, useRef, useState } from "react";

const screens = [
  { name: "Check in", image: "check-in", alt: "A breathing prompt and private check-in" },
  { name: "Scripture", image: "scripture", alt: "The Scripture reader open to Psalm 23" },
  { name: "Weekly report", image: "weekly-report", alt: "A sample partner report with grouped counts" },
];

export function PhonePreview() {
  const [selected, setSelected] = useState(1);
  const gallery = useRef<HTMLDivElement>(null);
  const touch = useRef<{ x: number; y: number } | null>(null);
  const animate = useRef(false);

  useLayoutEffect(() => {
    const phones = gallery.current?.querySelectorAll<HTMLImageElement>("img");
    if (!phones) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");

    function arrange() {
      phones?.forEach((phone, index) => {
        const position = (index - selected + screens.length + 1) % screens.length - 1;
        gsap.set(phone, { zIndex: position === 0 ? 1 : 0 });
        gsap.to(phone, {
          "--position": position,
          "--depth": Math.abs(position),
          opacity: position === 0 ? 1 : 0.76,
          duration: animate.current && !reduced.matches ? 0.42 : 0,
          ease: "power3.out",
          overwrite: true,
        });
      });
    }
    arrange();
    reduced.addEventListener("change", arrange);
    return () => {
      reduced.removeEventListener("change", arrange);
      gsap.killTweensOf(phones);
    };
  }, [selected]);

  return <div className="phoneGallery">
    <div className="previewControls" role="group" aria-label="Choose a Logos screen">
      {screens.map((screen, index) => <button key={screen.image} type="button"
        aria-pressed={selected === index} aria-controls="phone-previews"
        onClick={event => { animate.current = event.detail > 0; setSelected(index); }}>
        {screen.name}
      </button>)}
    </div>
    <div className="heroPhones" id="phone-previews" ref={gallery}
      onTouchStart={event => {
        const point = event.touches[0];
        touch.current = { x: point.clientX, y: point.clientY };
      }}
      onTouchCancel={() => { touch.current = null; }}
      onTouchEnd={event => {
        if (!touch.current) return;
        const point = event.changedTouches[0];
        const dx = point.clientX - touch.current.x;
        const dy = point.clientY - touch.current.y;
        touch.current = null;
        if (Math.abs(dx) > 40 && Math.abs(dx) > Math.abs(dy) * 1.5) {
          animate.current = true;
          setSelected(current => (current + (dx < 0 ? 1 : -1) + screens.length) % screens.length);
        }
      }}>
      {screens.map((screen, index) => <img key={screen.image} className="phone"
        src={'/landing/' + screen.image + '.webp'} width="630" height="1368"
        aria-hidden={index !== selected} alt={screen.alt} draggable={false} />)}
    </div>
  </div>;
}
