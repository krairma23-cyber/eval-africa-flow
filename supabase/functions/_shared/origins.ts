// The only sites this project may link or redirect to. Wildcards are not allowed:
// anyone can register another *.lovable.app address.
const TRUSTED_HOSTS = new Set([
  "evalscolafrica.siteteck.com",
  "evalscol-africa.lovable.app",
  "preview--evalscol-africa.lovable.app",
  "id-preview--d70ef14b-243b-4115-a0ea-550e938fa6d8.lovable.app",
  "d70ef14b-243b-4115-a0ea-550e938fa6d8.lovableproject.com",
]);

export const DEFAULT_ORIGIN = "https://evalscolafrica.siteteck.com";

/** Returns the normalised origin of `value` when it is one of our sites, otherwise null. */
export function trustedOrigin(value?: string | null): string | null {
  if (!value) return null;
  try {
    const u = new URL(value);
    if (u.protocol !== "https:" || u.port || u.username || u.password) return null;
    return TRUSTED_HOSTS.has(u.hostname) ? u.origin : null;
  } catch {
    return null;
  }
}

/** Our own site to send people back to; falls back to the main site. */
export function safeOrigin(...candidates: (string | null | undefined)[]): string {
  for (const c of candidates) {
    const o = trustedOrigin(c);
    if (o) return o;
  }
  return DEFAULT_ORIGIN;
}

export const escapeHtml = (s: unknown) =>
  String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));
