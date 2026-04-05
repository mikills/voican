export function DashedGrid() {
  return (
    <div
      aria-hidden
      className="pointer-events-none fixed inset-0 z-0 overflow-hidden"
    >
      {[10, 30, 50, 70, 90].map((pct) => (
        <div
          key={pct}
          className="border-border-subtle absolute top-0 bottom-0 w-px border-l border-dashed"
          style={{ left: `${pct}%` }}
        />
      ))}
    </div>
  );
}
