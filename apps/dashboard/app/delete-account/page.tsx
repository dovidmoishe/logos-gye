import Link from "next/link";
import "./delete-account.css";
import { DeletionForm } from "./deletion-form";

export const metadata = {
  title: "Delete your Logos account",
  description: "Verify your identity and permanently delete your Logos account and associated data.",
};

export default function DeleteAccountPage() {
  return (
    <main className="deletion-page">
      <nav aria-label="Logos">
        <Link href="/"><img src="/brand/logos.png" alt="" width="32" height="32" /> Logos</Link>
        <Link href="/privacy">Privacy &amp; support</Link>
      </nav>
      <h1>Delete your Logos account</h1>
      <p>Deletion removes your account, saved Scripture activity, connected devices, partner agreements, and reports. Private check-ins stay on your phone.</p>
      <DeletionForm />
    </main>
  );
}
