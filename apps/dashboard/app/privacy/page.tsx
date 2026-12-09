import Link from "next/link";

export const metadata = {
  title: "Logos privacy and support",
  description: "How Logos uses your data and how to reach support.",
};

export const dynamic = "force-dynamic";

export default function PrivacyPage() {
  const support = process.env.LOGOS_SUPPORT_EMAIL;

  return (
    <main style={{ maxWidth: "42rem", margin: "auto", padding: "2rem 1.25rem" }}>
      <nav aria-label="Back to Logos"><Link href="/">Logos home</Link></nav>
      <h1>Privacy and support</h1>
      <h2>Pilot waitlist</h2>
      <p>
        Logos stores your email address and signup date to tell you when the pilot opens.
        Our email provider delivers that notice. Waitlist signups expire after one year,
        and we clear the notified signups after the announcement.
      </p>
      {support && <p>
        To leave the waitlist, <a href={`mailto:${support}?subject=Remove%20me%20from%20the%20Logos%20waitlist`}>
          email us from the address you signed up with
        </a>.
      </p>}
      <h2>Logos accounts</h2>
      <p>
        We use your email address to sign you in. Logos stores account and device
        connections, partner agreements, and account-linked Scripture activity to provide
        those features. Personal check-ins stay on your phone.
      </p>
      <h2>Protection and partner sharing</h2>
      <p>
        Your chosen DNS service processes domain requests to apply its filter. When you
        use Logos DNS with an accepted reporting agreement, Logos can share grouped
        blocked-request counts with your partner. Reports exclude domain names, and
        Logos removes weekly counts 30 days after the reported week ends. Optional
        check-in and protection-gap emails require both people to opt in.
      </p>
      <h2>Get help or delete your account</h2>
      {support && <p>Contact <a href={`mailto:${support}`}>{support}</a> for support or questions about your data.</p>}
      <p><Link href="/delete-account">Delete your Logos account</Link></p>
    </main>
  );
}
