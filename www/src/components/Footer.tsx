import { GITHUB_URL, RELEASES_URL } from "./siteConfig";
import { LogoIcon } from "./Logo";

export function Footer() {
  return (
    <footer className="border-border border-t border-dashed py-12">
      <div className="mx-auto max-w-300 px-6">
        <div className="grid grid-cols-1 gap-8 md:grid-cols-3">
          {/* Brand */}
          <div>
            <div className="mb-4 flex items-center gap-2.5">
              <LogoIcon className="text-text-muted h-6 w-6" />
              <span className="text-text-muted text-sm font-bold">voican</span>
            </div>
            <p className="text-text-muted text-sm leading-relaxed">
              Private dictation for macOS.
              <br />
              Your voice, your Mac, your data.
            </p>
          </div>

          {/* Links */}
          <div>
            <h4 className="text-text-muted mb-4 font-mono text-xs tracking-wider uppercase">
              Resources
            </h4>
            <div className="flex flex-col gap-2.5">
              <a
                href={GITHUB_URL}
                target="_blank"
                rel="noopener noreferrer"
                className="text-text-muted hover:text-text-primary focus-visible:ring-accent-yellow text-sm transition-colors focus-visible:ring-2 focus-visible:outline-none"
              >
                GitHub
              </a>
              <a
                href={RELEASES_URL}
                target="_blank"
                rel="noopener noreferrer"
                className="text-text-muted hover:text-text-primary focus-visible:ring-accent-yellow text-sm transition-colors focus-visible:ring-2 focus-visible:outline-none"
              >
                Releases
              </a>
              <a
                href="https://github.com/mikills/voican/blob/main/LICENSE"
                target="_blank"
                rel="noopener noreferrer"
                className="text-text-muted hover:text-text-primary focus-visible:ring-accent-yellow text-sm transition-colors focus-visible:ring-2 focus-visible:outline-none"
              >
                MIT License
              </a>
            </div>
          </div>

          {/* Made for macOS */}
          <div>
            <h4 className="text-text-muted mb-4 font-mono text-xs tracking-wider uppercase">
              Platform
            </h4>
            <div className="text-text-muted flex items-center gap-2 text-sm">
              <svg
                width="14"
                height="14"
                viewBox="0 0 16 16"
                fill="currentColor"
                className="opacity-60"
              >
                <path d="M11.182.008C11.148-.03 9.923.023 8.857 1.18c-1.066 1.156-.902 2.482-.878 2.516.024.034 1.52.087 2.475-1.258.955-1.345.762-2.391.728-2.43zm3.314 11.733c-.048-.096-2.325-1.234-2.113-3.422.212-2.189 1.675-2.789 1.698-2.854.023-.065-.597-.79-1.254-1.157a3.692 3.692 0 00-1.563-.434c-.108-.003-.483-.095-1.254.116-.508.139-1.653.589-1.968.607-.316.018-1.256-.522-2.267-.665-.647-.125-1.333.131-1.824.328-.49.196-1.422.754-2.074 2.237-.652 1.482-.311 3.83-.067 4.56.244.729.625 1.924 1.273 2.796.576.984 1.34 1.667 1.659 1.899.319.232 1.219.386 1.843.067.502-.308 1.408-.485 1.766-.472.357.013 1.061.154 1.782.539.571.197 1.111.115 1.652-.105.541-.221 1.324-1.059 2.238-2.758.347-.79.505-1.217.473-1.282z" />
              </svg>
              Made for macOS
            </div>
            <p className="text-text-muted mt-2 text-xs">
              Requires Apple Silicon &middot; macOS 14.0+
            </p>
          </div>
        </div>

        <div className="border-border mt-12 flex flex-col items-center justify-between gap-4 border-t border-dashed pt-6 sm:flex-row">
          <p className="text-text-muted text-xs">
            &copy; {new Date().getFullYear()} Voican. Open source under MIT.
          </p>
          <p className="text-text-muted text-xs">
            No data collected. No cookies. No tracking.
          </p>
        </div>
      </div>
    </footer>
  );
}
