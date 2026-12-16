import { GITHUB_URL, LATEST_DOWNLOAD_URL, SITE_URL } from "./siteConfig";

export function JsonLd() {
  const structuredData = {
    "@context": "https://schema.org",
    "@type": "SoftwareApplication",
    name: "Voican",
    description:
      "Open-source, privacy-first dictation app for macOS. Transcribes speech locally with Cohere Transcribe and Whisper on Apple Silicon. No cloud, no accounts, no data collection.",
    applicationCategory: "UtilitiesApplication",
    operatingSystem: "macOS 14.0+",
    processorRequirements: "Apple Silicon (ARM64)",
    offers: {
      "@type": "Offer",
      price: "0",
      priceCurrency: "USD",
    },
    license: "https://opensource.org/licenses/MIT",
    isAccessibleForFree: true,
    url: SITE_URL,
    downloadUrl: LATEST_DOWNLOAD_URL,
    softwareVersion: "1.0",
    author: {
      "@type": "Organization",
      name: "Voican",
      url: GITHUB_URL,
    },
    keywords: [
      "dictation",
      "speech to text",
      "transcription",
      "whisper",
      "cohere transcribe",
      "macOS",
      "privacy",
      "open source",
      "local",
      "offline",
    ],
  };

  return (
    <script
      type="application/ld+json"
      dangerouslySetInnerHTML={{ __html: JSON.stringify(structuredData) }}
    />
  );
}
