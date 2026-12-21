import { describe, it, expect, beforeAll } from "bun:test";
import { trustedOrigin, safeOrigin, escapeHtml, DEFAULT_ORIGIN } from "../supabase/functions/_shared/origins";
import { newPaymentReference, ownsPaymentReference } from "../supabase/functions/_shared/payref";

describe("links and redirects only go to our own sites", () => {
  it("accepts the production and published sites", () => {
    expect(trustedOrigin("https://evalscolafrica.siteteck.com/payment-callback")).toBe("https://evalscolafrica.siteteck.com");
    expect(trustedOrigin("https://evalscol-africa.lovable.app")).toBe("https://evalscol-africa.lovable.app");
  });
  it("rejects look-alike, third-party and localhost addresses", () => {
    for (const bad of [
      "http://localhost.attacker.example",
      "http://localhost:8080",
      "https://attacker.lovable.app",
      "https://attacker.lovableproject.com",
      "https://evalscolafrica.siteteck.com.attacker.example",
      "https://evalscolafrica.siteteck.com@attacker.example",
      "javascript:alert(1)",
      'https://x"><script>',
    ]) {
      expect(trustedOrigin(bad)).toBeNull();
      expect(safeOrigin(bad)).toBe(DEFAULT_ORIGIN);
    }
  });
  it("escapes text placed in emails", () => {
    expect(escapeHtml('<a href="x">\'&')).toBe("&lt;a href=&quot;x&quot;&gt;&#39;&amp;");
  });
});

describe("payment references belong to the account that started the payment", () => {
  beforeAll(() => {
    (globalThis as any).Deno = { env: { get: () => "test-secret" } };
  });
  it("is recognised for its owner only", async () => {
    const ref = await newPaymentReference("user-a");
    expect(ref).toMatch(/^[a-zA-Z0-9-]{10,100}$/);
    expect(await ownsPaymentReference(ref, "user-a")).toBe(true);
    expect(await ownsPaymentReference(ref, "user-b")).toBe(false);
  });
  it("rejects references the server did not issue", async () => {
    expect(await ownsPaymentReference("T123456789012345", "user-a")).toBe(false);
    const ref = await newPaymentReference("user-a");
    expect(await ownsPaymentReference(ref.slice(0, -1) + (ref.endsWith("0") ? "1" : "0"), "user-a")).toBe(false);
  });
});
