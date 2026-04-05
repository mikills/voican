import { AppleIcon } from "./Icons";
import { GITHUB_URL, LATEST_DOWNLOAD_URL } from "./siteConfig";

const heroDelays = [
  { animationDelay: "0.15s" },
  { animationDelay: "0.3s" },
  { animationDelay: "0.45s" },
] as const;

const terminalLines = [
  { prompt: true, text: "# Press ⌃⌥Space from anywhere" },
  { prompt: false, text: "Recording..." },
  { prompt: false, text: "████████████░░░░ capturing audio..." },
  { prompt: false, text: "Transcribing with MLX Whisper (local)..." },
  { prompt: false, text: '"The quick brown fox jumps over the lazy dog."' },
  { prompt: false, text: "✓ Pasted into active app" },
];

export function Hero() {
  return (
    <section className="relative overflow-hidden py-24 md:py-32">
      <div className="mx-auto max-w-300 px-6">
        <div className="max-w-3xl">
          <h1 className="animate-fade-up text-[clamp(2.5rem,6vw,5rem)] leading-none font-bold tracking-tight text-balance">
            Dictation that never leaves your{" "}
            <span className="text-accent-yellow">Mac</span>
          </h1>

          <p
            className="animate-fade-up text-text-secondary mt-6 max-w-xl text-lg leading-relaxed"
            style={heroDelays[0]}
          >
            Open-source voice-to-text powered by Whisper. Runs entirely on your
            Apple Silicon Mac. No cloud. No accounts. No data collection.
          </p>

          <div
            className="animate-fade-up mt-10 flex flex-wrap gap-4"
            style={heroDelays[1]}
          >
            <a
              href={LATEST_DOWNLOAD_URL}
              className="bg-accent-yellow text-bg shadow-glow-yellow focus-visible:ring-accent-yellow focus-visible:ring-offset-bg inline-flex h-12 items-center gap-2 px-6 text-sm font-semibold transition-all hover:brightness-110 focus-visible:ring-2 focus-visible:ring-offset-2 focus-visible:outline-none active:scale-[0.98]"
            >
              <AppleIcon />
              Download for macOS
            </a>
            <a
              href={GITHUB_URL}
              target="_blank"
              rel="noopener noreferrer"
              className="border-border text-text-secondary hover:text-text-primary hover:border-border-emphasis focus-visible:ring-accent-yellow focus-visible:ring-offset-bg inline-flex h-12 items-center gap-2 border px-6 text-sm transition-all focus-visible:ring-2 focus-visible:ring-offset-2 focus-visible:outline-none active:scale-[0.98]"
            >
              View on GitHub
            </a>
          </div>
        </div>

        {/* Terminal block */}
        <div className="animate-fade-up mt-16 max-w-205" style={heroDelays[2]}>
          <div className="border-border bg-bg-surface overflow-hidden border">
            {/* Terminal header */}
            <div className="border-border flex items-center gap-2 border-b px-4 py-3">
              <span className="bg-accent-red h-3 w-3" />
              <span className="bg-accent-yellow h-3 w-3" />
              <span className="bg-accent-green h-3 w-3" />
              <span className="text-text-muted ml-3 font-mono text-xs">
                voican
              </span>
            </div>

            {/* Terminal body */}
            <div className="p-5 font-mono text-sm leading-relaxed">
              {terminalLines.map((line, i) => (
                <div key={i} className="flex gap-2">
                  {line.prompt && (
                    <span className="text-accent-green select-none">$</span>
                  )}
                  <span
                    className={
                      line.text.startsWith("✓")
                        ? "text-accent-green"
                        : line.text.startsWith('"')
                          ? "text-accent-yellow"
                          : line.text.startsWith("Recording")
                            ? "text-accent-red"
                            : line.text.startsWith("█")
                              ? "text-accent-orange"
                              : line.text.startsWith("Transcribing")
                                ? "text-accent-orange"
                                : "text-text-secondary"
                    }
                  >
                    {line.text}
                  </span>
                </div>
              ))}
              <div className="mt-1 flex gap-2">
                <span className="text-accent-green select-none">$</span>
                <span className="terminal-cursor" />
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
