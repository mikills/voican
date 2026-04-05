import { DashedGrid } from "@/components/DashedGrid";
import { Nav } from "@/components/Nav";
import { Hero } from "@/components/Hero";
import { HowItWorks } from "@/components/HowItWorks";
import { Privacy } from "@/components/Privacy";
import { Footer } from "@/components/Footer";

export default function Home() {
  return (
    <>
      <DashedGrid />
      <div className="relative z-10 flex min-h-screen flex-col">
        <Nav />
        <main className="flex-1">
          <Hero />
          <HowItWorks />
          <Privacy />
        </main>
        <Footer />
      </div>
    </>
  );
}
