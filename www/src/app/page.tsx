import { DashedGrid } from "@/components/DashedGrid";
import { Nav } from "@/components/Nav";
import { Hero } from "@/components/Hero";
import { Strip } from "@/components/Strip";
import { Footer } from "@/components/Footer";

export default function Home() {
  return (
    <>
      <DashedGrid />
      <div className="relative z-10 flex min-h-screen flex-col">
        <Nav />
        <main className="flex min-h-0 flex-1 flex-col">
          <Hero />
          <Strip />
        </main>
        <Footer />
      </div>
    </>
  );
}
