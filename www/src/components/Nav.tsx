"use client";

import { useState } from "react";
import { Logo } from "./Logo";
import { GitHubIcon } from "./Icons";
import { GITHUB_URL, LATEST_DOWNLOAD_URL } from "./siteConfig";

const links = [
  { label: "How It Works", href: "#how-it-works" },
  { label: "Download", href: LATEST_DOWNLOAD_URL },
];

export function Nav() {
  const [mobileOpen, setMobileOpen] = useState(false);

  return (
    <nav className="border-border bg-bg/80 sticky top-0 z-50 border-b border-dashed backdrop-blur-xl">
      <div className="mx-auto flex h-16 max-w-300 items-center justify-between px-6">
        <Logo />

        {/* Desktop links */}
        <div className="hidden items-center gap-8 md:flex">
          {links.map((l) => (
            <a
              key={l.href}
              href={l.href}
              className="text-text-secondary hover:text-text-primary focus-visible:ring-accent-yellow text-sm transition-colors focus-visible:ring-2 focus-visible:outline-none"
            >
              {l.label}
            </a>
          ))}
          <a
            href={GITHUB_URL}
            target="_blank"
            rel="noopener noreferrer"
            className="border-border text-text-secondary hover:text-text-primary hover:border-border-emphasis focus-visible:ring-accent-yellow flex items-center gap-2 border px-4 py-2 text-sm transition-colors focus-visible:ring-2 focus-visible:outline-none"
          >
            <GitHubIcon />
            GitHub
          </a>
        </div>

        {/* Mobile hamburger */}
        <button
          className="text-text-secondary hover:text-text-primary focus-visible:ring-accent-yellow p-2 focus-visible:ring-2 focus-visible:outline-none md:hidden"
          onClick={() => setMobileOpen(!mobileOpen)}
          aria-label="Toggle menu"
        >
          <svg
            width="24"
            height="24"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
          >
            {mobileOpen ? (
              <path d="M6 6l12 12M6 18L18 6" />
            ) : (
              <path d="M4 6h16M4 12h16M4 18h16" />
            )}
          </svg>
        </button>
      </div>

      {/* Mobile menu */}
      {mobileOpen && (
        <div className="border-border bg-bg flex flex-col gap-4 border-t border-dashed px-6 py-4 md:hidden">
          {links.map((l) => (
            <a
              key={l.href}
              href={l.href}
              className="text-text-secondary hover:text-text-primary focus-visible:ring-accent-yellow text-sm transition-colors focus-visible:ring-2 focus-visible:outline-none"
              onClick={() => setMobileOpen(false)}
            >
              {l.label}
            </a>
          ))}
          <a
            href={GITHUB_URL}
            target="_blank"
            rel="noopener noreferrer"
            className="text-text-secondary hover:text-text-primary flex items-center gap-2 text-sm"
          >
            <GitHubIcon />
            GitHub
          </a>
        </div>
      )}
    </nav>
  );
}
