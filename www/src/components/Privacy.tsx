"use client";

import { useInView } from "./hooks";

const pillars = [
  {
    title: "No Cloud",
    description:
      "Every byte of audio is processed on your Mac. Nothing is uploaded. Ever.",
    icon: (
      <svg
        width="32"
        height="32"
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        strokeWidth="1.5"
        strokeLinecap="round"
      >
        <path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z" />
        <line x1="4" y1="4" x2="20" y2="20" strokeWidth="2" />
      </svg>
    ),
  },
  {
    title: "No Accounts",
    description:
      "No sign-up, no login, no email. Download and start dictating in seconds.",
    icon: (
      <svg
        width="32"
        height="32"
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        strokeWidth="1.5"
        strokeLinecap="round"
      >
        <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2" />
        <circle cx="12" cy="7" r="4" />
        <line x1="4" y1="4" x2="20" y2="20" strokeWidth="2" />
      </svg>
    ),
  },
  {
    title: "No Telemetry",
    description:
      "Zero analytics, zero tracking, zero phone-home. Verify it yourself. The code is open source.",
    icon: (
      <svg
        width="32"
        height="32"
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        strokeWidth="1.5"
        strokeLinecap="round"
      >
        <path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z" />
        <circle cx="12" cy="12" r="3" />
        <line x1="4" y1="4" x2="20" y2="20" strokeWidth="2" />
      </svg>
    ),
  },
];

export function Privacy() {
  const [ref, inView] = useInView<HTMLDivElement>(0.1);

  return (
    <section className="border-border border-t border-dashed py-24 md:py-32">
      <div className="mx-auto max-w-300 px-6">
        <div
          ref={ref}
          className={`mb-16 text-center ${inView ? "animate-fade-up" : "opacity-0"}`}
        >
          <h2 className="text-3xl font-bold tracking-tight md:text-4xl">
            Your voice stays on your{" "}
            <span className="text-accent-green">Mac</span>
          </h2>
          <p className="text-text-secondary mx-auto mt-4 max-w-lg">
            Zero servers. Zero uploads. Zero trust is an enforcement. No server
            means no breach, no leak, no risk of your voice being used for
            training.
          </p>
        </div>

        <div className="grid grid-cols-1 gap-4 md:grid-cols-3">
          {pillars.map((pillar) => (
            <div
              key={pillar.title}
              className="border-border hover:border-accent-green/30 border border-dashed p-8 text-center transition-colors"
            >
              <div className="border-border text-accent-green mb-6 inline-flex h-16 w-16 items-center justify-center border">
                {pillar.icon}
              </div>
              <h3 className="text-xl font-semibold">{pillar.title}</h3>
              <p className="text-text-secondary mt-3 text-sm leading-relaxed">
                {pillar.description}
              </p>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}
