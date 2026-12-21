CREATE OR REPLACE FUNCTION public.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role text := coalesce(auth.role(), '');
BEGIN
  -- Trusted server contexts (service role, migrations): no end-user JWT.
  IF v_role NOT IN ('authenticated', 'anon') THEN RETURN NEW; END IF;

  -- The account a profile belongs to never changes.
  IF NEW.user_id IS DISTINCT FROM OLD.user_id THEN
    RAISE EXCEPTION 'Not allowed to change user_id';
  END IF;

  -- The active school only changes through set_active_school (membership checked)
  -- or by a platform super admin. School admins cannot move profiles across schools.
  IF NEW.school_id IS DISTINCT FROM OLD.school_id
     AND coalesce(current_setting('app.allow_school_switch', true), '') <> 'on'
     AND NOT public.has_role(auth.uid(), 'super_admin') THEN
    RAISE EXCEPTION 'Not allowed to change school_id';
  END IF;

  IF NEW.user_type IS DISTINCT FROM OLD.user_type
     AND NOT (public.has_role(auth.uid(), 'super_admin') OR public.has_role(auth.uid(), 'admin')) THEN
    RAISE EXCEPTION 'Not allowed to change user_type';
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.prevent_school_id_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.school_id IS DISTINCT FROM OLD.school_id
     AND coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND coalesce(current_setting('app.allow_school_switch', true), '') <> 'on'
     AND NOT public.has_role(auth.uid(), 'super_admin') THEN
    RAISE EXCEPTION 'school_id cannot be modified (multi-tenant integrity)';
  END IF;
  RETURN NEW;
END;
$$;