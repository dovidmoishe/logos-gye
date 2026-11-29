import { LandingNavigation } from "./landing/navigation";
import { ArrowUpRight } from "lucide-react";
import { WaitlistForm } from "./landing/form";
import { ScripturePreview } from "./landing/scripture-preview";
import { ProductTour } from "./landing/product-tour";
import "./landing/landing.css";

export const metadata = {
  title: "Logos · A quiet place for Scripture",
  description:
    "Read Scripture, set boundaries for your phone, and check in with someone you trust. Join the Logos waitlist for iPhone and Android.",
};

function Wordmark() {
  return (
    <a href="#top" className="landingMark" aria-label="Logos home">
      <img src="/brand/logos.png" alt="" width="32" height="32" />
      Logos
    </a>
  );
}

export default function Landing() {
  return (
    <main className="landing" id="top">
      <LandingNavigation>
        <Wordmark />
      </LandingNavigation>
      <section className="landingHero" aria-labelledby="landing-heading">
        <div className="landingIntro">
          <h1 id="landing-heading">
            A quiet place
            <br />
            for <em>Scripture.</em>
          </h1>
          <p>
            Read the Bible a little each day, set boundaries for your phone, and
            check in with someone you trust.
          </p>
          <div id="waitlist" tabIndex={-1}>
            <WaitlistForm />
          </div>
        </div>
        <div className="landingStage">
          <ScripturePreview />
        </div>
      </section>
      <ProductTour />
      <section
        id="protection"
        className="landingProtection"
        aria-labelledby="protection-title"
      >
        <div className="protectionCopy">
          <h2 id="protection-title">Block porn on your phone.</h2>
          <p>
            Turn on Logos DNS to block known adult sites. You can use protection
            on your own or invite someone you trust to check in.
          </p>
          <details>
            <summary>What can my partner see?</summary>
            <p>
              If you both agree to share, your partner gets a weekly summary of
              blocked requests. Repeat requests are grouped, and site names stay
              out of the report. You can also both opt in to check-in emails
              after a block.
            </p>
          </details>
        </div>
        <figure className="protectionPreview">
          <img
            loading="lazy"
            src="/landing/protection-setup.webp"
            width="630"
            height="1406"
            alt="Protection setup in Logos on Android, showing the filter before activation and the option to run a safe DNS check."
          />
        </figure>
      </section>
      <footer className="landingFoot">
        <Wordmark />
        <a href="#waitlist-email">
          Join the waitlist <ArrowUpRight size={14} aria-hidden="true" />
        </a>
      </footer>
    </main>
  );
}
