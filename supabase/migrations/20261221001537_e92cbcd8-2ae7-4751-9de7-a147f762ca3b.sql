-- 1. Role checks are bound to the caller: no probing of other accounts.
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role public.app_role)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT (
      _user_id = auth.uid()
      OR coalesce(auth.role(), '') NOT IN ('authenticated', 'anon')
      OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = auth.uid() AND role = 'super_admin')
    )
    AND EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role = _role);
$$;

CREATE OR REPLACE FUNCTION public.is_super_admin(_user_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT (
      _user_id = auth.uid()
      OR coalesce(auth.role(), '') NOT IN ('authenticated', 'anon')
      OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = auth.uid() AND role = 'super_admin')
    )
    AND EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role = 'super_admin');
$$;

CREATE OR REPLACE FUNCTION public.is_user_admin(check_user_id uuid DEFAULT auth.uid())
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT (
      check_user_id = auth.uid()
      OR coalesce(auth.role(), '') NOT IN ('authenticated', 'anon')
      OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = auth.uid() AND role = 'super_admin')
    )
    AND EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = check_user_id AND role = 'admin'::public.app_role);
$$;

CREATE OR REPLACE FUNCTION public.is_school_admin(p_school_id uuid, p_user_id uuid DEFAULT auth.uid())
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT (
      p_user_id = auth.uid()
      OR coalesce(auth.role(), '') NOT IN ('authenticated', 'anon')
      OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = auth.uid() AND role = 'super_admin')
    )
    AND EXISTS (
      SELECT 1
      FROM public.user_roles ur
      JOIN public.profiles p ON p.user_id = ur.user_id
      WHERE ur.user_id = p_user_id
        AND ur.role = 'admin'::public.app_role
        AND p.school_id = p_school_id
    );
$$;

CREATE OR REPLACE FUNCTION public.is_teacher(p_user_id uuid DEFAULT auth.uid())
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT (
      p_user_id = auth.uid()
      OR coalesce(auth.role(), '') NOT IN ('authenticated', 'anon')
      OR EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = auth.uid() AND role = 'super_admin')
    )
    AND EXISTS (SELECT 1 FROM public.teachers WHERE user_id = p_user_id);
$$;

-- 2. Parent access needs a linked account or a confirmed email, never a bare email claim.
CREATE OR REPLACE FUNCTION public.current_verified_email()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT lower(u.email::text)
  FROM auth.users u
  WHERE u.id = auth.uid() AND u.email_confirmed_at IS NOT NULL;
$$;
REVOKE ALL ON FUNCTION public.current_verified_email() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_verified_email() TO authenticated, service_role;

DROP POLICY IF EXISTS "Parents can view their own children" ON public.students;
CREATE POLICY "Parents can view their own children" ON public.students
  FOR SELECT TO authenticated
  USING (
    parent_user_id = auth.uid()
    OR (parent_email IS NOT NULL AND lower(parent_email) = public.current_verified_email())
  );

DROP POLICY IF EXISTS "Parents can view their child assessment results" ON public.assessment_results;
CREATE POLICY "Parents can view their child assessment results" ON public.assessment_results
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.students s
    WHERE s.id = assessment_results.student_id
      AND (s.parent_user_id = auth.uid()
           OR (s.parent_email IS NOT NULL AND lower(s.parent_email) = public.current_verified_email()))
  ));

DROP POLICY IF EXISTS "Parents can view their child enrollments" ON public.enrollments;
CREATE POLICY "Parents can view their child enrollments" ON public.enrollments
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.students s
    WHERE s.id = enrollments.student_id
      AND (s.parent_user_id = auth.uid()
           OR (s.parent_email IS NOT NULL AND lower(s.parent_email) = public.current_verified_email()))
  ));

DROP POLICY IF EXISTS "Parents can view their child report cards" ON public.report_cards;
CREATE POLICY "Parents can view their child report cards" ON public.report_cards
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.students s
    WHERE s.id = report_cards.student_id
      AND (s.parent_user_id = auth.uid()
           OR (s.parent_email IS NOT NULL AND lower(s.parent_email) = public.current_verified_email()))
  ));

DROP POLICY IF EXISTS "Parents view their children payments" ON public.payment_transactions;
CREATE POLICY "Parents view their children payments" ON public.payment_transactions
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.students s
    WHERE s.id = payment_transactions.student_id
      AND (s.parent_user_id = auth.uid()
           OR (s.parent_email IS NOT NULL AND lower(s.parent_email) = public.current_verified_email()))
  ));