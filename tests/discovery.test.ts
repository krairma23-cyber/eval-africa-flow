import { describe, expect, it } from "bun:test";
import { readFileSync } from "node:fs";
import { PUBLIC_PLANS, fcfa } from "../src/lib/publicPricing";
import { PUBLIC_FAQ } from "../src/lib/publicFaq";

const base = "https://evalscolafrica.siteteck.com";
const sitemap = readFileSync(new URL("../public/sitemap.xml", import.meta.url), "utf8");
const llms = readFileSync(new URL("../public/llms.txt", import.meta.url), "utf8");
const app = readFileSync(new URL("../src/App.tsx", import.meta.url), "utf8");
const routes = [...app.matchAll(/<Route path="(\/[^" ]*)"/g)].map((match) => match[1]);
const locations = [...sitemap.matchAll(/<loc>([^<]+)<\/loc>/g)].map((match) => match[1]);
const llmsFull = readFileSync(new URL("../public/llms-full.txt", import.meta.url), "utf8");
const robots = readFileSync(new URL("../public/robots.txt", import.meta.url), "utf8");
const indexHtml = readFileSync(new URL("../index.html", import.meta.url), "utf8");
const fullLinks = [...llmsFull.matchAll(/\]\((https:[^)]+)\)/g)].map((match) => match[1]);
const links = [...llms.matchAll(/\]\((https:[^)]+)\)/g)].map((match) => match[1]);

describe("public discovery files", () => {
  it("lists only existing routes on the production domain without duplicates", () => {
    expect(new Set(locations).size).toBe(locations.length);
    for (const location of locations) {
      expect(location.startsWith(base)).toBe(true);
      expect(routes).toContain(new URL(location).pathname);
    }
  });

  it("includes the missing public legal pages", () => {
    for (const path of ["/cgu", "/mentions-legales", "/cookies"]) {
      expect(locations).toContain(base + path);
    }
  });

  it("excludes private, authentication and obsolete pages from both files", () => {
    for (const location of [...locations, ...links, ...fullLinks]) {
      expect(new URL(location).pathname).not.toMatch(/^\/(dashboard|command-center|auth|onboarding|invitation|set-password|payment-callback|parent-portal|support|terms|data-privacy)(\/|$)/);
    }
  });

  it("links the AI summary only to public routes included in the sitemap", () => {
    expect(links.length).toBeGreaterThan(0);
    for (const link of links) expect(locations).toContain(link);
  });

  it("gives AI assistants the official prices and only public sitemap pages", () => {
    for (const plan of PUBLIC_PLANS.filter((p) => p.monthly > 0)) {
      expect(llmsFull).toContain(`${fcfa(plan.monthly)} FCFA`);
      expect(llmsFull).toContain(`${fcfa(plan.yearly)} FCFA`);
    }
    expect(fullLinks.length).toBeGreaterThan(0);
    for (const link of fullLinks) expect(locations).toContain(link);
  });

  it("keeps private areas closed in every robots group", () => {
    const groups = robots.split(/\n\s*\n/).filter((g) => /User-agent:/i.test(g));
    expect(groups.length).toBe(2);
    for (const group of groups) {
      for (const path of ["/dashboard", "/command-center", "/parent-portal", "/invitation/", "/payment-callback"]) {
        expect(group).toContain(`Disallow: ${path}`);
      }
    }
    expect(robots).toContain("User-agent: GPTBot");
  });

  it("publishes the same questions and answers in the page data as on the home page", () => {
    const block = indexHtml.match(/Structured Data - FAQ -->\s*<script type="application\/ld\+json">([\s\S]*?)<\/script>/)![1];
    const pairs = JSON.parse(block).mainEntity.map((e: any) => ({ q: e.name, a: e.acceptedAnswer.text }));
    expect(pairs).toEqual(PUBLIC_FAQ.fr.items.map((i) => ({ q: i.q, a: i.a })));
  });
});
