import { AppleIcon } from "./Icons";
import { GITHUB_URL, LATEST_DOWNLOAD_URL } from "./siteConfig";

const terminalLines: { text: string; cls: string; prompt?: boolean }[] = [
  {
    prompt: true,
    text: "# Press ⌃⌥Space from anywhere",
    cls: "text-text-secondary",
  },
  { text: "Recording... ████████░░░░", cls: "text-accent-red" },
  {
    text: "Transcribing with Cohere Transcribe (local)...",
    cls: "text-accent-orange",
  },
  {
    text: '"The quick brown fox jumps over the lazy dog."',
    cls: "text-accent-yellow",
  },
  { text: "✓ Pasted into active app", cls: "text-accent-green" },
];

export function Hero() {
  return (
    <section className="flex min-h-0 flex-1 items-center py-10 lg:py-8">
      <div className="mx-auto grid w-full max-w-300 grid-cols-1 items-center gap-8 px-6 lg:grid-cols-2 lg:gap-14">
        {/* Copy */}
        <div>
          <h1 className="animate-fade-up m-0 text-[clamp(2.25rem,4.4vw,3.75rem)] leading-[1.02] font-bold tracking-tight text-balance">
            <s className="strike-draw no-underline">Cloud</s> dictation, for
            your <span className="text-accent-yellow">Mac</span>.
          </h1>

          <p
            className="animate-fade-up text-text-secondary mt-[18px] max-w-[480px] text-base leading-[1.55]"
            style={{ animationDelay: "0.15s" }}
          >
            Everyone else sends your audio away. Voican doesn&apos;t. Local
            model, local transcript, local paste.
          </p>

          <div
            className="animate-fade-up mt-6 flex flex-wrap gap-3"
            style={{ animationDelay: "0.3s" }}
          >
            <a
              href={LATEST_DOWNLOAD_URL}
              className="bg-accent-yellow text-bg shadow-glow-yellow focus-visible:ring-accent-yellow focus-visible:ring-offset-bg inline-flex h-[42px] items-center gap-2 px-5 text-[13px] font-semibold transition-[filter,transform] hover:brightness-110 focus-visible:ring-2 focus-visible:ring-offset-2 focus-visible:outline-none active:scale-[0.98]"
            >
              <AppleIcon />
              Download for macOS
            </a>
            <a
              href={GITHUB_URL}
              target="_blank"
              rel="noopener noreferrer"
              className="border-border text-text-secondary hover:text-text-primary hover:border-border-emphasis focus-visible:ring-accent-yellow focus-visible:ring-offset-bg inline-flex h-[42px] items-center gap-2 border px-5 text-[13px] transition-colors focus-visible:ring-2 focus-visible:ring-offset-2 focus-visible:outline-none active:scale-[0.98]"
            >
              View on GitHub
            </a>
          </div>
        </div>

        {/* Terminal */}
        <div
          className="animate-fade-up border-border bg-bg-surface w-full border"
          style={{ animationDelay: "0.45s" }}
        >
          <div className="border-border flex items-center gap-2 border-b px-[14px] py-[9px]">
            <span className="bg-accent-red h-[11px] w-[11px]" />
            <span className="bg-accent-yellow h-[11px] w-[11px]" />
            <span className="bg-accent-green h-[11px] w-[11px]" />
            <span className="text-text-muted ml-2.5 font-mono text-[11px]">
              voican
            </span>
          </div>
          <div className="overflow-x-auto px-4 py-3.5 font-mono text-[12.5px] leading-[1.7]">
            {terminalLines.map((line, i) => (
              <div key={i} className="flex gap-2">
                {line.prompt && (
                  <span className="text-accent-green select-none">$</span>
                )}
                <span className={line.cls}>{line.text}</span>
              </div>
            ))}
            <div className="flex gap-2">
              <span className="text-accent-green select-none">$</span>
              <span className="terminal-cursor" />
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
