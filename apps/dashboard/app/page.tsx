import { ArrowUpRight, BellRing, BookOpen, Leaf, Lock, ShieldCheck, Users } from "lucide-react";
import { LandingMotion } from "./landing/landing-motion";
import { PhonePreview } from "./landing/phone-preview";
import { LandingNavigation } from "./landing/navigation";
import { WaitlistForm } from "./landing/form";
import { ScripturePreview } from "./landing/scripture-preview";
import "./landing/landing.css";

export const metadata = {
  title: "Logos · Phone boundaries, Scripture and accountability",
  description: "Explore the Logos pilot for iPhone and Android. Filter adult sites, build a Scripture habit and choose what to share with an accountability partner.",
};

function Wordmark() {
  return <a href="#top" className="landingMark" aria-label="Logos home">
    <img src="/brand/logos.png" alt="" width="32" height="32" />Logos
  </a>;
}

const steps = [
  ["Install", "Turn on the filter."],
  ["Check", "Run a harmless test."],
  ["Invite", "Add someone you trust."],
];

const questions = [
  ["Do I need an accountability partner?", "No. Filtering, Scripture and check-ins work on their own. Invite someone whenever you’re ready, and either of you can end it."],
  ["How do I know the filter works?", "Run the safe check in the app. It tests a harmless domain on whatever network you’re on."],
  ["What can still get through?", "Filtering blocks whole sites, so mixed sites can slip through. A VPN or Private Relay can bypass it, and on your own phone you can switch Logos off."],
  ["Who can join the pilot?", "Adults using their own iPhone or Android phone."],
];

export default function Landing() {
  return <LandingMotion>
    <LandingNavigation><Wordmark /></LandingNavigation>

    <section className="hero" aria-labelledby="landing-heading">
      <p className="eyebrow">iPhone &amp; Android pilot</p>
      <h1 id="landing-heading">Less room for lust.<br /><em>More room for Scripture.</em></h1>
      <p className="heroLine">Filter adult sites, spend time in Scripture, and check in with someone you trust.</p>
      <a className="primaryJoin" href="#waitlist">Join the waitlist <ArrowUpRight size={18} /></a>

      <PhonePreview />
    </section>

    <section id="protection" className="bento landingWidth" aria-labelledby="bento-title">
      <h2 id="bento-title">Boundaries for <em>your phone.</em></h2>
      <div className="tiles">
        <article className="tile filter">
          <header><ShieldCheck /><h3>Filter adult sites</h3><p>On Wi-Fi and cellular.</p></header>
          <dl className="filterChoices">
            <div><dt>iPhone</dt><dd>Pair DNS filtering with Apple’s adult website filter.</dd></div>
            <div><dt>Android</dt><dd>Use the DNS filter and add sites to your own block list.</dd></div>
          </dl>
        </article>

        <article className="tile pause">
          <header><Leaf /><h3>Pause selected apps</h3><p>Choose which apps open with a pause.</p></header>
          <div className="shieldCard" aria-hidden="true">
            <img src="/brand/logos.png" alt="" width="40" height="40" />
            <strong>Take a breath.</strong>
            <small>You set this boundary for yourself.</small>
            <span>Close</span>
          </div>
        </article>

        <article className="tile verse">
          <header><BookOpen /><h3>Read a little Scripture</h3><p>Try a few verses from Psalm 23.</p></header>
          <ScripturePreview />
        </article>

        <article className="tile report" id="partners">
          <header><Users /><h3>A weekly partner report</h3><p>Agree to share grouped counts observed on one phone during the week. Site names stay private.</p></header>
          <div className="landingReportPreview">
            <h4>Report preview</h4>
            <p>Sample · Nov 16–22</p>
            <dl>
              <div><dt>Grouped blocks observed</dt><dd>2</dd></div>
            </dl>
            <p>Activity between DNS observations is unknown.</p>
          </div>
        </article>

        <article className="tile lock">
          <header><Lock /><h3>Screen Time settings</h3><p>On iPhone, ask a partner to keep the passcode. You can also turn on a device-wide app deletion lock.</p></header>
          <div className="dots" aria-hidden="true"><span /><span /><span /><span /></div>
        </article>

        <article className="tile alerts">
          <header><BellRing /><h3>Gap alerts</h3><p>Both of you can opt in to emails when an iPhone check finds protection off, or after 48 hours without an update.</p></header>
          <div className="notice" aria-hidden="true">
            <img src="/brand/logos.png" alt="" width="34" height="34" />
            <div><b>Logos <small>now</small></b><span>Protection is off on iPhone. Maybe check in?</span></div>
          </div>
        </article>
      </div>
    </section>

    <section id="how" className="steps landingWidth" aria-labelledby="steps-title">
      <h2 id="steps-title">Getting <em>started.</em></h2>
      <ol>{steps.map(([title, line], i) => <li key={title}><span>0{i + 1}</span><h3>{title}</h3><p>{line}</p></li>)}</ol>
    </section>

    <section className="faq landingWidth" aria-labelledby="faq-title">
      <h2 id="faq-title">Common <em>questions.</em></h2>
      <div>{questions.map(([question, answer]) => <details key={question}><summary>{question}</summary><p>{answer}</p></details>)}</div>
    </section>

    <section id="waitlist" className="join landingWidth" aria-labelledby="join-title">
      <h2 id="join-title">Join the <em>Logos pilot.</em></h2>
      <WaitlistForm />
    </section>

    <footer className="landingFoot"><Wordmark /><a href="/privacy">Privacy &amp; support</a><a href="/dashboard">Open dashboard <ArrowUpRight size={15} /></a></footer>
  </LandingMotion>;
}
