import Link from "next/link";
import { useId } from "react";

export function LogoIcon({ className = "w-8 h-8" }: { className?: string }) {
  const gradientIdPrefix = useId();

  return (
    <svg
      viewBox="0 0 2134 2134"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
    >
      {/* V: right arm */}
      <path
        d="M1010.744 774.602L558.759 1470.047"
        stroke="currentColor"
        strokeWidth="141.67"
        strokeLinecap="round"
      />
      {/* V: left arm */}
      <path
        d="M558.759 1470.047L453.552 1161.392"
        stroke="currentColor"
        strokeWidth="141.67"
        strokeLinecap="round"
      />
      {/* Audio bars */}
      <rect
        x="812.5"
        y="1291.667"
        width="66.667"
        height="250"
        rx="33.333"
        fill={`url(#${gradientIdPrefix}-logoBar1)`}
        opacity="0.6"
      />
      <rect
        x="929.167"
        y="1125"
        width="66.667"
        height="416.667"
        rx="33.333"
        fill={`url(#${gradientIdPrefix}-logoBar2)`}
        opacity="0.68"
      />
      <rect
        x="1045.833"
        y="958.333"
        width="66.667"
        height="583.333"
        rx="33.333"
        fill={`url(#${gradientIdPrefix}-logoBar3)`}
        opacity="0.76"
      />
      <rect
        x="1162.5"
        y="791.667"
        width="66.667"
        height="750"
        rx="33.333"
        fill={`url(#${gradientIdPrefix}-logoBar4)`}
        opacity="0.84"
      />
      <rect
        x="1279.167"
        y="1000"
        width="66.667"
        height="541.667"
        rx="33.333"
        fill={`url(#${gradientIdPrefix}-logoBar5)`}
        opacity="0.92"
      />
      <rect
        x="1395.833"
        y="1208.333"
        width="66.667"
        height="333.333"
        rx="33.333"
        fill={`url(#${gradientIdPrefix}-logoBar6)`}
        opacity="1"
      />
      <defs>
        <linearGradient
          id={`${gradientIdPrefix}-logoBar1`}
          x1="0"
          y1="0"
          x2="0"
          y2="1"
        >
          <stop stopColor="#ff6b2e" />
          <stop offset="1" stopColor="#ffbd47" />
        </linearGradient>
        <linearGradient
          id={`${gradientIdPrefix}-logoBar2`}
          x1="0"
          y1="0"
          x2="0"
          y2="1"
        >
          <stop stopColor="#ff6b2e" />
          <stop offset="1" stopColor="#ffbd47" />
        </linearGradient>
        <linearGradient
          id={`${gradientIdPrefix}-logoBar3`}
          x1="0"
          y1="0"
          x2="0"
          y2="1"
        >
          <stop stopColor="#ff6b2e" />
          <stop offset="1" stopColor="#ffbd47" />
        </linearGradient>
        <linearGradient
          id={`${gradientIdPrefix}-logoBar4`}
          x1="0"
          y1="0"
          x2="0"
          y2="1"
        >
          <stop stopColor="#ff6b2e" />
          <stop offset="1" stopColor="#ffbd47" />
        </linearGradient>
        <linearGradient
          id={`${gradientIdPrefix}-logoBar5`}
          x1="0"
          y1="0"
          x2="0"
          y2="1"
        >
          <stop stopColor="#ff6b2e" />
          <stop offset="1" stopColor="#ffbd47" />
        </linearGradient>
        <linearGradient
          id={`${gradientIdPrefix}-logoBar6`}
          x1="0"
          y1="0"
          x2="0"
          y2="1"
        >
          <stop stopColor="#ff6b2e" />
          <stop offset="1" stopColor="#ffbd47" />
        </linearGradient>
      </defs>
    </svg>
  );
}

export function Logo() {
  return (
    <Link
      href="/"
      className="group focus-visible:ring-accent-yellow flex items-center gap-2.5 focus-visible:ring-2 focus-visible:outline-none"
    >
      <LogoIcon className="text-text-primary group-hover:text-accent-orange h-7 w-7 transition-colors" />
      <span className="text-text-primary text-lg font-bold tracking-tight">
        voican
      </span>
    </Link>
  );
}
