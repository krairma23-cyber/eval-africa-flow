// Payment references are issued by the server and signed for the account that started
// the payment, so nobody can ask Paystack about a reference they did not start.
const enc = new TextEncoder();
const REF = /^evs-([0-9a-f]{24})-([0-9a-f]{32})$/;

function secret(): string {
  // deno-lint-ignore no-explicit-any
  const s = (globalThis as any).Deno?.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!s) throw new Error("payment reference secret missing");
  return s;
}

async function sign(userId: string, nonce: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", enc.encode(secret()), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(`payref:${userId}:${nonce}`));
  return Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, "0")).join("").slice(0, 32);
}

export async function newPaymentReference(userId: string): Promise<string> {
  const bytes = new Uint8Array(12);
  crypto.getRandomValues(bytes);
  const nonce = Array.from(bytes).map((b) => b.toString(16).padStart(2, "0")).join("");
  return `evs-${nonce}-${await sign(userId, nonce)}`;
}

export async function ownsPaymentReference(reference: string, userId: string): Promise<boolean> {
  const m = REF.exec(reference);
  if (!m) return false;
  return (await sign(userId, m[1])) === m[2];
}
