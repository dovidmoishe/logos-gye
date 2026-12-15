"use client";

import { gsap } from "gsap";
import {
  useLayoutEffect,
  useRef,
  useState,
  type CSSProperties,
  type PointerEvent,
} from "react";

const screens = [
  {
    name: "Check in",
    image: "check-in",
    alt: "A breathing prompt and private check-in",
  },
  {
    name: "Scripture",
    image: "scripture",
    alt: "The Scripture reader open to Psalm 23",
  },
  {
    name: "Weekly report",
    image: "weekly-report",
    alt: "A sample partner report with grouped counts",
  },
];

function position(index: number, selected: number) {
  return ((index - selected + screens.length + 1) % screens.length) - 1;
}

export function PhonePreview() {
  const [selected, setSelected] = useState(1);
  const [target, setTarget] = useState(1);
  const gallery = useRef<HTMLDivElement>(null);
  const drag = useRef<{ id: number; x: number; width: number } | null>(null);
  const offset = useRef(0);
  const slide = useRef<gsap.core.Tween | null>(null);
  const previous = useRef(target);
  const viewport = useRef<HTMLDivElement>(null);

  function move(distance: number) {
    offset.current = distance;
    viewport.current?.style.setProperty("--slide", distance + "%");
  }

  function settle(direction: number) {
    slide.current?.kill();
    const next = (selected + direction + screens.length) % screens.length;
    setTarget(next);
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) {
      move(0);
      setSelected(next);
      return;
    }
    const state = { distance: offset.current };
    slide.current = gsap.to(state, {
      distance: -direction * 100,
      duration: 0.44,
      ease: "power3.out",
      onUpdate: () => move(state.distance),
      onComplete: () => {
        slide.current = null;
        setSelected(next);
      },
    });
  }

  useLayoutEffect(() => {
    move(0);
    return () => {
      slide.current?.kill();
    };
  }, [selected]);

  useLayoutEffect(() => {
    const root = gallery.current!;

    const buttons = root.querySelectorAll("button");
    const from = previous.current;
    previous.current = target;
    const media = gsap.matchMedia();
    if (from !== target)
      media.add("(prefers-reduced-motion: no-preference)", () => {
        gsap.from(buttons[target].querySelector("span"), {
          x: buttons[from].offsetLeft - buttons[target].offsetLeft,
          scaleX: buttons[from].offsetWidth / buttons[target].offsetWidth,
          transformOrigin: "left center",
          ease: "power3.out",
          duration: 0.35,
        });
      });
    return () => media.revert();
  }, [target]);

  function release(event: PointerEvent<HTMLDivElement>) {
    const origin = drag.current;
    if (!origin || event.pointerId !== origin.id) return;
    drag.current = null;
    const distance = (event.clientX - origin.x) / origin.width;
    settle(
      event.type === "pointerup" && Math.abs(distance) > 0.16
        ? -Math.sign(distance)
        : 0,
    );
  }
  return (
    <div ref={gallery} className="phoneGallery">
      <div
        className="previewControls"
        role="group"
        aria-label="Choose a Logos screen"
      >
        {screens.map((screen, index) => (
          <button
            key={screen.image}
            type="button"
            aria-pressed={target === index}
            aria-controls="phone-previews"
            onClick={() => settle(position(index, selected))}
          >
            {target === index && <span aria-hidden="true" />}
            {screen.name}
          </button>
        ))}
      </div>
      <div
        ref={viewport}
        className="heroPhones"
        id="phone-previews"
        onPointerDown={(event) => {
          if (!event.isPrimary || event.button !== 0) return;
          slide.current?.kill();
          const width = event.currentTarget.clientWidth;
          event.currentTarget.setPointerCapture(event.pointerId);
          drag.current = {
            id: event.pointerId,
            x: event.clientX - (offset.current * width) / 100,
            width,
          };
        }}
        onPointerMove={(event) => {
          const origin = drag.current;
          if (
            !origin ||
            event.pointerId !== origin.id ||
            matchMedia("(prefers-reduced-motion: reduce)").matches
          )
            return;
          move(
            gsap.utils.clamp(
              -100,
              100,
              ((event.clientX - origin.x) / origin.width) * 100,
            ),
          );
        }}
        onPointerUp={release}
        onPointerCancel={release}
        onLostPointerCapture={release}
      >
        {screens.map((screen, index) => (
          <img
            key={screen.image}
            className="phone"
            style={{ "--position": position(index, selected) } as CSSProperties}
            src={"/landing/" + screen.image + ".webp"}
            width="630"
            height="1368"
            aria-hidden={index !== selected}
            alt={screen.alt}
            draggable={false}
          />
        ))}
      </div>
    </div>
  );
}
