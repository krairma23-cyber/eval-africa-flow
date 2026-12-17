-- Regression checks use a rollback subtransaction: no school data is retained.
DO $$
DECLARE
  sch uuid; adm uuid; first_student uuid; second_student uuid;
BEGIN
  SELECT p.school_id, p.user_id INTO sch, adm
  FROM public.profiles p
  JOIN public.user_roles r ON r.user_id=p.user_id AND r.role='admin'
  WHERE (SELECT count(*) FROM public.students s WHERE s.school_id=p.school_id) >= 2
  LIMIT 1;
  IF sch IS NULL THEN RAISE EXCEPTION 'Test needs an admin and two students'; END IF;
  SELECT id INTO first_student FROM public.students WHERE school_id=sch ORDER BY id LIMIT 1;
  SELECT id INTO second_student FROM public.students WHERE school_id=sch AND id<>first_student ORDER BY id LIMIT 1;
  BEGIN
    PERFORM set_config('request.jwt.claims',json_build_object('sub',adm,'role','authenticated')::text,true);
    PERFORM set_config('request.jwt.claim.sub',adm::text,true);
    INSERT INTO public.user_plan_features(user_id,plan_id,max_students,unlimited_students)
      VALUES(adm,'starter',1,false) ON CONFLICT (user_id) DO NOTHING;
    UPDATE public.user_plan_features f SET max_students=1, unlimited_students=false
      WHERE EXISTS(SELECT 1 FROM public.profiles p JOIN public.user_roles r ON r.user_id=p.user_id AND r.role='admin'
                   WHERE p.school_id=sch AND p.user_id=f.user_id);
    UPDATE public.students SET archived_at=now() WHERE school_id=sch;
    -- One free place allows a restoration, and restoring the same active pupil is harmless.
    PERFORM public.set_student_archived(first_student,false);
    PERFORM public.set_student_archived(first_student,false);
    IF (SELECT count(*) FROM public.students WHERE school_id=sch AND archived_at IS NULL) <> 1 THEN
      RAISE EXCEPTION 'Available-place restoration failed';
    END IF;
    BEGIN
      PERFORM public.set_student_archived(second_student,false);
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='RPC restored beyond capacity';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
      IF SQLERRM NOT LIKE 'Limite d''élèves du forfait atteinte%' THEN RAISE; END IF;
    END;
    BEGIN
      UPDATE public.students SET archived_at=NULL WHERE id=second_student;
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Direct update bypassed capacity';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
      IF SQLERRM NOT LIKE 'Limite d''élèves du forfait atteinte%' THEN RAISE; END IF;
    END;
    BEGIN
      INSERT INTO public.students(school_id,student_number,first_name,last_name)
        VALUES(sch,'ARCHIVE-REGRESSION-'||gen_random_uuid(),'Regression','Test');
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Insert bypassed capacity';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
      IF SQLERRM NOT LIKE 'Limite d''élèves du forfait atteinte%' THEN RAISE; END IF;
    END;
    PERFORM public.set_student_archived(first_student,true);
    PERFORM public.set_student_archived(second_student,false);
    IF NOT EXISTS(SELECT 1 FROM public.students WHERE id=second_student AND archived_at IS NULL) THEN
      RAISE EXCEPTION 'Archiving did not release capacity';
    END IF;
    UPDATE public.user_plan_features SET unlimited_students=true WHERE user_id=adm;
    PERFORM public.set_student_archived(first_student,false);
    IF (SELECT count(*) FROM public.students WHERE school_id=sch AND archived_at IS NULL) <> 2 THEN
      RAISE EXCEPTION 'Unlimited restoration failed';
    END IF;
    RAISE EXCEPTION USING ERRCODE='Z0001', MESSAGE='Rollback successful regression checks';
  EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
  END;
  RAISE NOTICE 'Student restore capacity: PASS (RPC, direct update, insert, available place, idempotence, unlimited)';
END $$;