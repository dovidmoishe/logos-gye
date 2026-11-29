"use client";
import { useEffect, useState, type ReactNode } from "react";
import Link from "next/link";
import "./workspace.css";
import {
  ChevronRight,
  LayoutGrid,
  UsersRound,
  UserRound,
  Smartphone,
  Fingerprint,
  Sun,
  Moon,
  LogOut,
  ArrowUpRight,
  BookOpen,
} from "lucide-react";

const links = [
  { key: "overview", href: "/dashboard", title: "Overview", Icon: LayoutGrid },
  {
    key: "partners",
    href: "/dashboard/partners",
    title: "Partners",
    Icon: UsersRound,
  },
  {
    key: "devices",
    href: "/dashboard/devices",
    title: "Devices",
    Icon: Smartphone,
  },
  {
    key: "privacy",
    href: "/dashboard/privacy",
    title: "Privacy",
    Icon: Fingerprint,
  },
] as const;
export type Section = (typeof links)[number]["key"];
export function WorkspaceShell({
  section,
  username,
  logout,
  busy,
  children,
}: {
  section: Section;
  username?: string;
  logout: () => void;
  busy: boolean;
  children: ReactNode;
}) {
  const [dark, setDark] = useState(false);
  useEffect(() => {
    const media = matchMedia("(prefers-color-scheme: dark)");
    const update = () => {
      const saved = localStorage.getItem("logos.appearance");
      const active = saved ? saved === "dark" : media.matches;
      document.documentElement.dataset.appearance = active ? "dark" : "light";
      setDark(active);
    };
    update();
    media.addEventListener("change", update);
    return () => media.removeEventListener("change", update);
  }, []);
  function switchTheme() {
    const theme = dark ? "light" : "dark";
    localStorage.setItem("logos.appearance", theme);
    document.documentElement.dataset.appearance = theme;
    setDark(!dark);
  }
  const themeButton = (
    <button
      className="icon-button"
      onClick={switchTheme}
      aria-label={dark ? "Use light appearance" : "Use dark appearance"}
    >
      {dark ? <Sun size={18} /> : <Moon size={18} />}
    </button>
  );
  const demoLink = (
    <Link className="mobile-demo" href="/demo" aria-label="Explore demo">
      <BookOpen size={17} /> Demo
    </Link>
  );
  return (
    <div className="shell live-shell">
      <aside data-signed-in={Boolean(username)}>
        <div className="workspace-brand-row">
          <Link href="/dashboard" className="brand">
            <img src="/brand/logos.png" alt="" width="38" height="38" />
            Logos
          </Link>
          <div className="header-tools">
            {!username && demoLink}
            {themeButton}
            {username && (
              <>
                <button
                  className="icon-button"
                  popoverTarget="workspace-account"
                  aria-label="Account"
                >
                  <UserRound size={18} />
                </button>
                <div popover="auto" id="workspace-account">
                  <p>{username}</p>
                  {demoLink}
                  <button onClick={logout} disabled={busy}>
                    <LogOut size={17} /> Sign out
                  </button>
                </div>
              </>
            )}
          </div>
        </div>
        <nav aria-label="Workspace">
          {links.map(({ key, href, title, Icon }) => (
            <Link
              key={key}
              href={href}
              aria-current={key === section ? "page" : undefined}
            >
              <Icon size={18} />
              {title}
            </Link>
          ))}
        </nav>
        <div className="sidebar-foot">
          <Link href="/demo">
            <BookOpen size={16} />
            Explore demo
            <ArrowUpRight size={14} />
          </Link>
        </div>
      </aside>
      <main>
        <header>
          <span className="workspace-crumb">
            Workspace <ChevronRight size={14} aria-hidden="true" />
            <b>{links.find((l) => l.key === section)?.title}</b>
          </span>
          <div className="header-tools">
            {themeButton}
            {username && (
              <>
                <span className="identity" title={username}>
                  {username}
                </span>
                <button
                  className="icon-button"
                  aria-label="Sign out"
                  disabled={busy}
                  onClick={logout}
                >
                  <LogOut size={17} />
                </button>
              </>
            )}
          </div>
        </header>
        <div className="content">{children}</div>
      </main>
    </div>
  );
}
