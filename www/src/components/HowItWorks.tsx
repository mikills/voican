"use client";

import { useInView } from "./hooks";

const steps = [
  {
    number: "01",
    title: "Press Shortcut",
    description:
      "Hit ⌃⌥Space from anywhere on your Mac. Voican activates instantly from the menu bar.",
    accent: "#f5f5f7",
  },
  {
    number: "02",
    title: "Speak",
    description:
      "Talk naturally. The recording HUD shows a live audio spectrum so you know it's listening.",
    accent: "#ef4444",
  },
  {
    number: "03",
    title: "Transcribe",
    description:
      "MLX Whisper processes your audio entirely on-device. No internet connection needed.",
    accent: "#f97316",
  },
  {
    number: "04",
    title: "Done",
    description:
      "Text is automatically pasted into your active app. Or copied to clipboard. Your choice.",
    accent: "#22c55e",
  },
].map((s, i) => ({
  ...s,
  colorStyle: { color: s.accent } as const,
  borderStyle: { borderColor: s.accent } as const,
  delayStyle: { animationDelay: `${i * 0.08 + 0.1}s` } as const,
}));

export function HowItWorks() {
  const [ref, inView] = useInView<HTMLDivElement>(0.1);

  return (
    <section
      id="how-it-works"
      className="border-border border-t border-dashed py-24 md:py-32"
    >
      <div className="mx-auto max-w-300 px-6">
        <div className="mb-16 text-center">
          <h2 className="text-3xl font-bold tracking-tight md:text-4xl">
            Four steps. Zero friction.
          </h2>
          <p className="text-text-secondary mx-auto mt-4 max-w-lg">
            From keypress to transcribed text in seconds, all without leaving
            your current app.
          </p>
        </div>

        <div ref={ref} className="relative">
          {/* Horizontal connecting line (desktop only) */}
          <div className="border-border absolute top-14 right-[10%] left-[10%] hidden h-px border-t-2 border-dashed lg:block" />

          <div className="grid grid-cols-1 gap-8 sm:grid-cols-2 lg:grid-cols-4 lg:gap-4">
            {steps.map((s) => (
              <div
                key={s.number}
                className={`relative text-center ${inView ? "animate-fade-up" : "opacity-0"}`}
                style={inView ? s.delayStyle : undefined}
              >
                <div
                  className="bg-bg relative z-10 inline-block px-2 font-mono text-7xl leading-none font-bold"
                  style={s.colorStyle}
                >
                  {s.number}
                </div>

                <div className="my-4 flex justify-center">
                  <div className="h-3 w-3 border-2" style={s.borderStyle} />
                </div>

                <h3 className="mb-2 text-lg font-bold" style={s.colorStyle}>
                  {s.title}
                </h3>
                <p className="text-text-secondary mx-auto max-w-60 text-sm leading-relaxed">
                  {s.description}
                </p>
              </div>
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}
