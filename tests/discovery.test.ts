import { describe, expect, it } from "bun:test";
import { readFileSync } from "node:fs";

const base = "https://evalscolafrica.siteteck.com";
const sitemap = readFileSync(new URL("../public/sitemap.xml", import.meta.url), "utf8");
const llms = readFileSync(new URL("../public/llms.txt", import.meta.url), "utf8");
const app = readFileSync(new URL("../src/App.tsx", import.meta.url), "utf8");
const routes = [...app.matchAll(/<Route path="(\/[^" ]*)"/g)].map((match) => match[1]);
const locations = [...sitemap.matchAll(/<loc>([^<]+)<\/loc>/g)].map((match) => match[1]);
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
    for (const location of [...locations, ...links]) {
      expect(new URL(location).pathname).not.toMatch(/^\/(dashboard|command-center|auth|onboarding|invitation|set-password|payment-callback|parent-portal|support|terms|data-privacy)(\/|$)/);
    }
  });

  it("links the AI summary only to public routes included in the sitemap", () => {
    expect(links.length).toBeGreaterThan(0);
    for (const link of links) expect(locations).toContain(link);
  });
});