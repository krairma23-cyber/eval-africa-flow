ALTER TABLE public.students ADD COLUMN IF NOT EXISTS archived_at timestamptz, ADD COLUMN IF NOT EXISTS archived_by uuid;

CREATE OR REPLACE FUNCTION public.set_student_archived(_id uuid, _archived boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_school uuid;
BEGIN
  SELECT school_id INTO v_school FROM public.students WHERE id = _id;
  IF v_school IS NULL OR NOT public.is_school_admin(v_school, auth.uid()) THEN
    RAISE EXCEPTION 'Accès refusé' USING ERRCODE='42501';
  END IF;
  UPDATE public.students
     SET archived_at = CASE WHEN _archived THEN now() ELSE NULL END,
         archived_by = CASE WHEN _archived THEN auth.uid() ELSE NULL END
   WHERE id = _id;
END $$;
REVOKE ALL ON FUNCTION public.set_student_archived(uuid, boolean) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.set_student_archived(uuid, boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.enforce_student_plan_limit()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $function$
DECLARE v_limit integer; v_unlimited boolean; v_count integer;
BEGIN
  IF NEW.school_id IS NULL THEN RETURN NEW; END IF;
  SELECT MAX(f.max_students), COALESCE(BOOL_OR(f.unlimited_students), false)
    INTO v_limit, v_unlimited
  FROM public.profiles p
  JOIN public.user_roles r ON r.user_id = p.user_id AND r.role = 'admin'
  JOIN public.user_plan_features f ON f.user_id = p.user_id
  WHERE p.school_id = NEW.school_id;
  IF v_unlimited THEN RETURN NEW; END IF;
  v_limit := COALESCE(v_limit, 50);
  PERFORM pg_advisory_xact_lock(hashtext('student_limit_' || NEW.school_id::text));
  SELECT count(*) INTO v_count FROM public.students WHERE school_id = NEW.school_id AND archived_at IS NULL;
  IF v_count >= v_limit THEN
    RAISE EXCEPTION 'Limite d''élèves du forfait atteinte (%). Passez à un forfait supérieur.', v_limit
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $function$;