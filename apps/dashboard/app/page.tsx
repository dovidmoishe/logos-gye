import { ArrowUpRight, ShieldCheck, BookOpen, Users } from "lucide-react";
import { Breath } from "./landing/breath";
import { LandingMotion } from "./landing/landing-motion";
import { PhonePreview } from "./landing/phone-preview";
import { LandingNavigation } from "./landing/navigation";
import { WaitlistForm } from "./landing/form";
import { ScripturePreview } from "./landing/scripture-preview";
import "./landing/landing.css";

export const metadata = {
  title: "Logos · Phone boundaries, Scripture and accountability",
  description:
    "Explore the Logos pilot for iPhone and Android. Filter adult sites, build a Scripture habit and choose what to share with an accountability partner.",
};

function Wordmark() {
  return (
    <a href="#top" className="landingMark" aria-label="Logos home">
      <img src="/brand/logos.png" alt="" width="32" height="32" />
      Logos
    </a>
  );
}

const steps = [
  ["Set your boundaries", "Install Logos and turn on the adult site filter."],
  ["Check protection", "Run a harmless test on your current network."],
  ["Invite a partner", "Choose someone you trust and agree on what to share."],
];

const questions = [
  [
    "Do I need an accountability partner?",
    "No. Filtering, Scripture and check-ins work on their own. Invite someone whenever you’re ready, and either of you can end it.",
  ],
  [
    "How do I know the filter works?",
    "Run the safe check in the app. It tests a harmless domain on whatever network you’re on.",
  ],
  [
    "What can still get through?",
    "Filtering blocks whole sites, so mixed sites can slip through. A VPN or Private Relay can bypass it, and on your own phone you can switch Logos off.",
  ],
  [
    "Who can join the pilot?",
    "Adults using their own iPhone or Android phone.",
  ],
];

export default function Landing() {
  return (
    <LandingMotion>
      <LandingNavigation>
        <Wordmark />
      </LandingNavigation>

      <section className="hero" aria-labelledby="landing-heading">
        <span aria-hidden="true" className="meteor" />
        <div className="heroCopy">
          <p className="eyebrow">iPhone &amp; Android pilot</p>
          <h1 id="landing-heading">
            Less room for lust.
            <br />
            <em>
              More room for
              <br /> Scripture.
            </em>
          </h1>
          <p className="heroLine">
            Filter adult sites, spend time in Scripture, and check in with
            someone you trust.
          </p>
          <a className="primaryJoin" href="#waitlist-email">
            Join the waitlist <ArrowUpRight size={18} />
          </a>
        </div>
        <PhonePreview />
      </section>

      <div className="chapters landingWidth">
        <section id="protection" className="chapter">
          <div className="chapterCopy">
            <p className="chapterLabel">
              <ShieldCheck />
              Protection
            </p>
            <h2>A pause before you open an app.</h2>
            <p>
              Choose which apps start with a moment to breathe. Logos also
              filters adult sites on Wi-Fi and cellular.
            </p>
            <details>
              <summary>How filtering works on your phone</summary>
              <p>
                On iPhone, pair DNS filtering with Apple’s adult website filter.
                On Android, use the DNS filter and add sites to your own block
                list.
              </p>
            </details>
            <details>
              <summary>Screen Time on iPhone</summary>
              <p>
                Ask a partner to keep the passcode. You can also turn on a
                device-wide app deletion lock.
              </p>
            </details>
          </div>
          <div className="stage pauseStage">
            <Breath />
          </div>
        </section>
        <section className="chapter" id="scripture">
          <div className="chapterCopy">
            <p className="chapterLabel">
              <BookOpen />
              Scripture
            </p>
            <h2>One verse at a time.</h2>
            <p>
              Read a few lines of Scripture in the time you’d usually spend
              scrolling. Turn the page to try the opening verses of Psalm 23.
            </p>
          </div>
          <div className="stage bookStage">
            <ScripturePreview />
          </div>
        </section>
        <section className="chapter" id="partners">
          <div className="chapterCopy">
            <p className="chapterLabel">
              <Users />
              Partners
            </p>
            <h2>Check in with someone you trust.</h2>
            <p>
              Agree to share a weekly count of grouped blocks observed on one
              phone. Site names stay private.
            </p>
            <details>
              <summary>When can we get alerts?</summary>
              <p>
                Both of you can opt in to emails when an iPhone check finds
                protection off, or after 48 hours without an update.
              </p>
            </details>
          </div>
          <div className="stage reportStage">
            <div className="reportSheet">
              <img src="/brand/logos.png" width="36" height="36" alt="Logos" />
              <h3>Weekly report</h3>
              <p>Sample · Nov 16–22</p>
              <dl>
                <dt>Grouped blocks observed</dt>
                <dd>2</dd>
              </dl>
              <p>Activity between DNS observations is unknown.</p>
            </div>
          </div>
        </section>
      </div>

      <section
        id="how"
        className="steps landingWidth"
        aria-labelledby="steps-title"
      >
        <h2 id="steps-title">How it works</h2>
        <ol>
          {steps.map(([title, line], i) => (
            <li key={title}>
              <span>0{i + 1}</span>
              <h3>{title}</h3>
              <p>{line}</p>
            </li>
          ))}
        </ol>
      </section>

      <section className="faq landingWidth" aria-labelledby="faq-title">
        <h2 id="faq-title">Common questions</h2>
        <div>
          {questions.map(([question, answer]) => (
            <details key={question}>
              <summary>{question}</summary>
              <p>{answer}</p>
            </details>
          ))}
        </div>
      </section>

      <section
        id="waitlist"
        className="join landingWidth"
        aria-labelledby="join-title"
      >
        <h2 id="join-title">Join the Logos pilot</h2>
        <WaitlistForm />
      </section>

      <footer className="landingFoot">
        <Wordmark />
        <a href="/privacy">Privacy &amp; support</a>
        <a href="/dashboard">
          Open dashboard <ArrowUpRight size={15} />
        </a>
      </footer>
    </LandingMotion>
  );
}
