import type { Metadata } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import { JsonLd } from "@/components/JsonLd";
import "./globals.css";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
  display: "swap",
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
  display: "swap",
});

const siteUrl = "https://voican.io";
const title = "Voican - Private Dictation for macOS";
const description =
  "Open-source voice-to-text powered by Cohere Transcribe and Whisper. Runs entirely on your Apple Silicon Mac. No cloud. No accounts. No data collection.";

export const metadata: Metadata = {
  metadataBase: new URL(siteUrl),
  title,
  description,
  icons: {
    icon: [
      { url: "/favicon.svg", type: "image/svg+xml" },
      { url: "/favicon-32x32.png", sizes: "32x32", type: "image/png" },
    ],
    apple: [
      { url: "/apple-touch-icon.png", sizes: "180x180", type: "image/png" },
    ],
  },
  keywords: [
    "dictation",
    "speech to text",
    "transcription",
    "whisper",
    "Cohere Transcribe",
    "macOS",
    "privacy",
    "open source",
    "local transcription",
    "Apple Silicon",
    "voice to text",
    "offline dictation",
  ],
  authors: [{ name: "Voican", url: siteUrl }],
  creator: "Voican",
  openGraph: {
    title,
    description,
    type: "website",
    url: siteUrl,
    siteName: "Voican",
    locale: "en_US",
    images: [
      {
        url: "/og-image.png",
        width: 1200,
        height: 630,
        alt: "Voican - Private Dictation for macOS",
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title,
    description,
    images: ["/og-image.png"],
  },
  alternates: {
    canonical: siteUrl,
  },
  robots: {
    index: true,
    follow: true,
    googleBot: {
      index: true,
      follow: true,
      "max-video-preview": -1,
      "max-image-preview": "large",
      "max-snippet": -1,
    },
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html
      lang="en"
      className={`${geistSans.variable} ${geistMono.variable} h-full antialiased`}
    >
      <body className="bg-bg text-text-primary flex min-h-full flex-col font-sans">
        <JsonLd />
        {children}
      </body>
    </html>
  );
}
