-- A school admin must not move a profile to another school; only set_active_school
-- (membership checked), the service role and super admins may. Rolled back: no data is retained.
DO $$
DECLARE
  adm uuid; own_school uuid; other_school uuid;
BEGIN
  SELECT p.user_id, p.school_id INTO adm, own_school
  FROM public.profiles p
  JOIN public.user_roles r ON r.user_id=p.user_id AND r.role='admin'
  WHERE p.school_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM public.user_roles s WHERE s.user_id=p.user_id AND s.role='super_admin')
  LIMIT 1;
  SELECT id INTO other_school FROM public.schools s WHERE s.id<>own_school
    AND NOT EXISTS (SELECT 1 FROM public.school_memberships m WHERE m.user_id=adm AND m.school_id=s.id) LIMIT 1;
  IF adm IS NULL OR other_school IS NULL THEN RAISE EXCEPTION 'Test needs a school admin and a second school'; END IF;
  BEGIN
    PERFORM set_config('request.jwt.claims',json_build_object('sub',adm,'role','authenticated')::text,true);
    PERFORM set_config('request.jwt.claim.sub',adm::text,true);
    PERFORM set_config('request.jwt.claim.role','authenticated',true);
    BEGIN
      UPDATE public.profiles SET school_id=other_school WHERE user_id=adm;
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Admin moved own profile to another school';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL;
    END;
    BEGIN
      UPDATE public.profiles SET school_id=NULL WHERE user_id=adm;
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Admin cleared own school';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL;
    END;
    BEGIN
      UPDATE public.profiles SET user_id=gen_random_uuid() WHERE user_id=adm;
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Admin changed profile owner';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL;
    END;
    BEGIN
      PERFORM public.set_active_school(other_school);
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Switched to a school without membership';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL;
    END;
    IF (SELECT school_id FROM public.profiles WHERE user_id=adm) IS DISTINCT FROM own_school THEN
      RAISE EXCEPTION 'Profile school changed';
    END IF;
    -- Ordinary profile edits still work.
    UPDATE public.profiles SET updated_at=now() WHERE user_id=adm;
    -- A real membership still allows switching.
    INSERT INTO public.school_memberships(user_id,school_id,role) VALUES(adm,other_school,'teacher');
    PERFORM public.set_active_school(other_school);
    IF (SELECT school_id FROM public.profiles WHERE user_id=adm) <> other_school THEN
      RAISE EXCEPTION 'Member could not switch school';
    END IF;
    -- The switch permission does not linger after the call.
    BEGIN
      UPDATE public.profiles SET school_id=own_school WHERE user_id=adm;
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Switch flag stayed on';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL;
    END;
    -- Server-side code (invitations) can still attach a profile to a school.
    PERFORM set_config('request.jwt.claims',json_build_object('role','service_role')::text,true);
    PERFORM set_config('request.jwt.claim.sub','',true);
    PERFORM set_config('request.jwt.claim.role','service_role',true);
    UPDATE public.profiles SET school_id=own_school WHERE user_id=adm;
    IF (SELECT school_id FROM public.profiles WHERE user_id=adm) <> own_school THEN
      RAISE EXCEPTION 'Service role could not set school';
    END IF;
    RAISE EXCEPTION USING ERRCODE='Z0001', MESSAGE='Rollback successful regression checks';
  EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
  END;
END $$;
