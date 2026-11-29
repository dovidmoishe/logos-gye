"use client";

import { useEffect, useRef, useState, type PointerEvent } from "react";
import { BookOpen, ChevronLeft, ChevronRight, Pause, Play } from "lucide-react";

const verses = [
  "The LORD is my shepherd; I shall not want.",
  "He maketh me to lie down in green pastures: he leadeth me beside the still waters.",
  "He restoreth my soul: he leadeth me in the paths of righteousness for his name’s sake.",
];

type Direction = 1 | -1;
const interval = 7500;
const initial = { index: 0, previous: 0, direction: 1 as Direction, turn: 0 };
function deal(current: typeof initial, direction: Direction) {
  return {
    index: (current.index + direction + verses.length) % verses.length,
    previous: current.index,
    direction,
    turn: current.turn + 1,
  };
}

function CardText({ index }: { index: number }) {
  return (
    <>
      <div className="verseLabel">
        <BookOpen size={19} aria-hidden="true" />
        Daily Scripture
      </div>
      <div className="verseText">
        <div className="verseLines">
          <blockquote>{verses[index]}</blockquote>
          <span className="verseSizer" aria-hidden="true">
            {verses[2]}
          </span>
        </div>
        <p>
          Psalm 23:{index + 1} <span>· KJV</span>
        </p>
      </div>
    </>
  );
}

export function ScripturePreview() {
  const [deck, setDeck] = useState(initial);
  const [playback, setPlayback] = useState<"auto" | "requested" | "paused">(
    "paused",
  );
  const playing = playback !== "paused";
  const [inView, setInView] = useState(false);
  const [introduced, setIntroduced] = useState(false);
  const [hover, setHover] = useState(false);
  const [focused, setFocused] = useState(false);
  const [visible, setVisible] = useState(true);
  const [leaving, setLeaving] = useState(false);
  const stack = useRef<HTMLElement>(null);
  const drag = useRef<{ id: number; x: number; y: number } | null>(null);

  useEffect(() => {
    const motion = matchMedia("(prefers-reduced-motion: reduce)");
    setPlayback(motion.matches ? "paused" : "auto");
    const preferenceChanged = () => {
      if (motion.matches) {
        setPlayback("paused");
        setLeaving(false);
      }
    };
    const visibilityChanged = () => setVisible(!document.hidden);
    const observer = new IntersectionObserver(
      ([entry]) => {
        const onstage = entry.intersectionRatio >= 0.25;
        setInView(onstage);
        if (onstage) setIntroduced(true);
      },
      { threshold: [0, 0.25] },
    );
    if (stack.current) observer.observe(stack.current);
    visibilityChanged();
    motion.addEventListener("change", preferenceChanged);
    document.addEventListener("visibilitychange", visibilityChanged);
    return () => {
      observer.disconnect();
      motion.removeEventListener("change", preferenceChanged);
      document.removeEventListener("visibilitychange", visibilityChanged);
    };
  }, []);

  const cycling =
    visible &&
    inView &&
    (playback === "requested" || (playback === "auto" && !hover && !focused));
  useEffect(() => {
    if (!cycling) return;
    const timer = window.setTimeout(() => {
      setLeaving(!matchMedia("(prefers-reduced-motion: reduce)").matches);
      setDeck((current) => deal(current, 1));
    }, interval);
    return () => window.clearTimeout(timer);
  }, [cycling, deck.turn]);

  function move(direction: Direction) {
    setPlayback("paused");
    setLeaving(!matchMedia("(prefers-reduced-motion: reduce)").matches);
    setDeck((current) => deal(current, direction));
  }
  function resetDrag() {
    drag.current = null;
    stack.current?.style.removeProperty("--drag-x");
    stack.current?.style.removeProperty("--drag-angle");
  }
  function onDown(e: PointerEvent<HTMLElement>) {
    if (
      e.button !== 0 ||
      !e.isPrimary ||
      (e.target as HTMLElement).closest("button")
    )
      return;
    drag.current = { id: e.pointerId, x: e.clientX, y: e.clientY };
    e.currentTarget.setPointerCapture(e.pointerId);
  }
  function onMove(e: PointerEvent<HTMLElement>) {
    const start = drag.current;
    if (!start || start.id !== e.pointerId) return;
    const dx = e.clientX - start.x,
      dy = e.clientY - start.y;
    if (Math.abs(dy) > 18 && Math.abs(dy) > Math.abs(dx)) {
      resetDrag();
      return;
    }
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const pull = Math.max(-48, Math.min(48, dx * 0.35));
    e.currentTarget.style.setProperty("--drag-x", pull + "px");
    e.currentTarget.style.setProperty("--drag-angle", pull / 12 + "deg");
  }
  function onUp(e: PointerEvent<HTMLElement>) {
    const start = drag.current;
    if (!start || start.id !== e.pointerId) return;
    const dx = e.clientX - start.x,
      dy = e.clientY - start.y;
    resetDrag();
    if (Math.abs(dx) > 38 && Math.abs(dx) > Math.abs(dy) * 1.3)
      move(dx < 0 ? 1 : -1);
  }

  // Keep the real controls mounted through each deal so keyboard focus survives.
  const counter = (index: number) =>
    String(index + 1).padStart(2, "0") +
    " / " +
    String(verses.length).padStart(2, "0");
  return (
    <section
      ref={stack}
      className="verseStack"
      aria-label="Try the Scripture reader"
      data-introduced={introduced}
      data-first={deck.turn === 0}
      data-direction={deck.direction === 1 ? "next" : "previous"}
      tabIndex={0}
      onPointerDown={onDown}
      onPointerMove={onMove}
      onPointerUp={onUp}
      onPointerCancel={resetDrag}
      onLostPointerCapture={resetDrag}
      onPointerEnter={(e) => {
        if (e.pointerType === "mouse") setHover(true);
      }}
      onPointerLeave={() => setHover(false)}
      onFocus={() => setFocused(true)}
      onBlur={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget)) setFocused(false);
      }}
      onKeyDown={(e) => {
        if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
          e.preventDefault();
          move(e.key === "ArrowRight" ? 1 : -1);
        }
      }}
    >
      <div className="notebook">
        <div className="bookCover" aria-hidden="true" />
        <div className="paperBlock">
          <div className="versePaper">
            <div
              key={deck.turn}
              className={deck.turn ? "cardContent arrivingText" : "cardContent"}
            >
              <CardText index={deck.index} />
            </div>
          </div>
          {leaving && (
            <div
              key={deck.turn}
              className="turningLeaf"
              aria-hidden="true"
              onAnimationEnd={(e) => {
                if (e.target === e.currentTarget) setLeaving(false);
              }}
            >
              <div className="versePaper">
                <CardText index={deck.previous} />
              </div>
            </div>
          )}
        </div>
        <span className="bookRibbon" aria-hidden="true" />
      </div>
      <div className="verseControls">
        <span>{counter(deck.index)}</span>
        <div>
          <button
            type="button"
            aria-label={
              playing ? "Pause automatic verses" : "Play automatic verses"
            }
            onClick={() => setPlayback(playing ? "paused" : "requested")}
          >
            {playing ? <Pause size={15} /> : <Play size={15} />}
          </button>
          <button
            type="button"
            aria-label="Previous verse"
            onClick={() => move(-1)}
          >
            <ChevronLeft size={18} />
          </button>
          <button type="button" aria-label="Next verse" onClick={() => move(1)}>
            <ChevronRight size={18} />
          </button>
        </div>
      </div>
      <span
        className="sr-only"
        role="status"
        aria-live={playing ? "off" : "polite"}
      >
        Psalm 23:{deck.index + 1}. {verses[deck.index]}
      </span>
    </section>
  );
}
