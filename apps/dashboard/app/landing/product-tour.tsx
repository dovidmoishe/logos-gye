"use client";

import { useState } from "react";
import { BookOpen, Leaf, UsersRound, Plus, Minus } from "lucide-react";

const features = [
  {
    title: "Read Scripture",
    shortTitle: "Scripture",
    body: "Stay with a single verse, open its chapter, or save it for another day.",
    image: "scripture",
    alt: "The Logos reader open to Psalm 23",
    icon: BookOpen,
  },
  {
    title: "Take a pause",
    shortTitle: "Pause",
    body: "Take a breath and check in with how you feel. Your check-in stays on your phone.",
    image: "check-in",
    alt: "A breathing prompt and private check-in on the Logos Check in screen",
    icon: Leaf,
  },
  {
    title: "Invite a partner",
    shortTitle: "Partners",
    body: "Choose someone you trust. With your permission, they can receive a weekly protection summary.",
    image: "weekly-report",
    alt: "An example weekly protection report showing the counts a partner can receive",
    icon: UsersRound,
  },
];

export function ProductTour() {
  const [selected, setSelected] = useState(0);
  const active = features[selected];
  return (
    <section
      id="inside"
      aria-labelledby="inside-title"
      className="landingInside"
    >
      <div className="tourCopy">
        <h2 id="inside-title">Inside Logos</h2>
        <div
          className="tourFeatures"
          role="group"
          aria-label="Choose an app preview"
        >
          {features.map(({ title, shortTitle, body, icon: Icon }, index) => (
            <div className="tourFeature" key={title}>
              <button
                type="button"
                aria-pressed={selected === index}
                aria-controls="app-preview"
                onClick={() => setSelected(index)}
              >
                <Icon size={20} strokeWidth={1.6} aria-hidden="true" />
                <span className="tourTitle">{title}</span>
                <span className="tourShortTitle">{shortTitle}</span>
                {selected === index ? (
                  <Minus size={16} aria-hidden="true" />
                ) : (
                  <Plus size={16} aria-hidden="true" />
                )}
              </button>
              {selected === index && <p>{body}</p>}
            </div>
          ))}
        </div>
      </div>
      <figure
        className="tourStage"
        data-screen={active.image}
        id="app-preview"
        aria-label={active.alt}
      >
        <img
          key={active.image}
          className="tourScreen"
          loading="lazy"
          src={"/landing/" + active.image + ".webp"}
          alt={active.alt}
          width="630"
          height="1368"
        />
      </figure>
    </section>
  );
}
