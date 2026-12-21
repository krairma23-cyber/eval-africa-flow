
- Teacher onboarding uses per-person invitations (`teacher_invitations`, edge functions `teacher-invite` / `teacher-invite-accept`, hashed tokens); shared school join codes are disabled — why: traceable, revocable access.
- Multi-school teachers: `school_memberships` lists schools, `profiles.school_id` is the active school switched only via `set_active_school` — why: keeps all existing RLS based on `get_user_school_id()` working.

- Run `scripts/test-rls.sh` (supabase/tests/rls_school_isolation.sql) after any RLS change; add new school-scoped tables to its lists — why: catches cross-school data leaks automatically.
- Platform-wide data (support chats, FAQs) is managed only by `is_super_admin`, never by the school `admin` role — why: `admin` is per-school.
- Excellence rankings use nightly snapshots split between private per-school scores and a separate public Top 10 table — why: public readers must never query the private cross-school score data.
- Grades lock on first save; use the atomic grade RPC for initial entries and school-admin corrections with a reason and expected version, backed by immutable trigger audit and irreversible term closure — why: browser bypasses must not enable silent grade manipulation.
- Public pages use `useHashScroll` for anchor navigation — why: one shared implementation preserves identical timing and header offset.
- Keep the static sitemap and llms.txt limited to existing public content routes; exclude authentication and private surfaces — why: discovery files must never advertise tenant data or obsolete routes.
- Home FAQ text lives in `src/lib/publicFaq.ts`; the FAQ data block in `index.html` and prices in `public/llms-full.txt` must match it (checked by `tests/discovery.test.ts`) — why: answer engines must read the same facts visitors see.
- Derive search and installation icons from the EvalScol logo on opaque white square canvases; keep the favicon size declaration accurate — why: readable branding on dark search results without changing in-app logos.
- Edge functions build links and redirects only with `_shared/origins.ts` (exact host list, no wildcard or localhost) and escape every value placed in email HTML — why: prevents diverted links and forged emails.
- Paystack references are issued by `_shared/payref.ts` (signed for the initiating account) and checked before any Paystack verify call — why: users must not query payments they did not start.
- Role-check SQL functions (`has_role`, `is_school_admin`, …) answer only about the caller unless run by a super admin or the server — why: roles of other accounts are private.
- Parent access in RLS uses `parent_user_id` or `current_verified_email()`, never the raw JWT email — why: an unconfirmed address proves nothing.
- The excellence ranking reads each grade at its first recorded value (`grade_audit_log`) and counts every graded student as an expected report card; assessments are written only by school staff (`is_school_staff`) with validated values (`supabase/tests/ranking_integrity.sql`) — why: a school must not raise its public rank by editing its own records.
