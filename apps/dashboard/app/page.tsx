import Link from "next/link";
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
      <header className="landingNav">
        <Wordmark />
        <nav aria-label="Main navigation">
          <a className="insideLink" href="#inside">
            Inside<span className="insideWord"> Logos</span>
          </a>
          <Link href="/dashboard" className="workspaceLink">
            Dashboard
          </Link>
          <a href="#waitlist-email" className="navJoin">
            Join waitlist <ArrowUpRight size={15} aria-hidden="true" />
          </a>
        </nav>
      </header>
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
      <footer className="landingFoot">
        <Wordmark />
        <a href="#waitlist-email">
          Join the waitlist <ArrowUpRight size={14} aria-hidden="true" />
        </a>
      </footer>
    </main>
  );
}
