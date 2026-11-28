-- Graded students cannot be deleted (grades stay immutable) but can be archived by their school admin only.
DO $$
DECLARE st uuid; sch uuid; adm uuid; other uuid;
BEGIN
 SELECT s.id,s.school_id INTO st,sch FROM public.students s JOIN public.assessment_results r ON r.student_id=s.id
  WHERE EXISTS(SELECT 1 FROM public.profiles p JOIN public.user_roles ur ON ur.user_id=p.user_id WHERE p.school_id=s.school_id AND ur.role='admin') LIMIT 1;
 IF st IS NULL THEN RAISE EXCEPTION 'Needs a graded student'; END IF;
 SELECT p.user_id INTO adm FROM public.profiles p JOIN public.user_roles ur ON ur.user_id=p.user_id WHERE p.school_id=sch AND ur.role='admin' LIMIT 1;
 SELECT p.user_id INTO other FROM public.profiles p JOIN public.user_roles ur ON ur.user_id=p.user_id WHERE p.school_id<>sch AND ur.role='admin' LIMIT 1;
 BEGIN
  BEGIN DELETE FROM public.students WHERE id=st; RAISE EXCEPTION 'Graded student deleted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('request.jwt.claims',json_build_object('sub',other,'role','authenticated')::text,true);
  PERFORM set_config('request.jwt.claim.sub',other::text,true);
  BEGIN PERFORM public.set_student_archived(st,true); RAISE EXCEPTION 'Other school archived student'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('request.jwt.claims',json_build_object('sub',adm,'role','authenticated')::text,true);
  PERFORM set_config('request.jwt.claim.sub',adm::text,true);
  PERFORM public.set_student_archived(st,true);
  IF NOT EXISTS(SELECT 1 FROM public.students WHERE id=st AND archived_at IS NOT NULL) THEN RAISE EXCEPTION 'Archive failed'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.assessment_results WHERE student_id=st) THEN RAISE EXCEPTION 'Grades lost'; END IF;
  PERFORM public.set_student_archived(st,false);
  IF EXISTS(SELECT 1 FROM public.students WHERE id=st AND archived_at IS NOT NULL) THEN RAISE EXCEPTION 'Restore failed'; END IF;
  RAISE EXCEPTION USING ERRCODE='Z0001',MESSAGE='rollback';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 RAISE NOTICE 'Student archive PASS';
END $$;
