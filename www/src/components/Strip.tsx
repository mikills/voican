function CrossedOutCloudIcon() {
  return (
    <svg
      width="18"
      height="18"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.5"
      strokeLinecap="round"
    >
      <path d="M18 10h-1.26A8 8 0 1 0 9 20h9a5 5 0 0 0 0-10z" />
      <line x1="4" y1="4" x2="20" y2="20" strokeWidth="2" />
    </svg>
  );
}

function CrossedOutPersonIcon() {
  return (
    <svg
      width="18"
      height="18"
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
  );
}

function CrossedOutEyeIcon() {
  return (
    <svg
      width="18"
      height="18"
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
  );
}

const pillars = [
  { title: "No Cloud", Icon: CrossedOutCloudIcon },
  { title: "No Accounts", Icon: CrossedOutPersonIcon },
  { title: "No Telemetry", Icon: CrossedOutEyeIcon },
];

export function Strip() {
  return (
    <section
      id="privacy"
      className="border-border flex-shrink-0 border-t border-dashed py-[22px]"
    >
      <div className="mx-auto max-w-300 px-6">
        <h4 className="text-text-muted mb-3.5 font-mono text-[11px] font-normal tracking-[0.1em] uppercase">
          Your voice stays on your Mac
        </h4>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
          {pillars.map(({ title, Icon }) => (
            <div
              key={title}
              className="border-border hover:border-accent-green/30 flex min-w-0 items-center gap-2.5 border border-dashed px-3 py-2.5 transition-colors"
            >
              <div className="border-border text-accent-green inline-flex h-8 w-8 flex-shrink-0 items-center justify-center border">
                <Icon />
              </div>
              <div className="text-text-primary min-w-0 text-[13px] font-semibold break-words">
                {title}
              </div>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}
