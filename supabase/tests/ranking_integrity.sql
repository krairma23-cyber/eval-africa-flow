-- The public ranking must not move when a school corrects a grade upwards, hides
-- enrollments, or creates an assessment with an absurd maximum. Rolled back: no data is retained.
DO $$
DECLARE
  r record; adm uuid; before_passed numeric; after_passed numeric;
  graded integer; expected_after integer; cs uuid; tm uuid;
BEGIN
  -- A failing grade in a school that has an administrator.
  SELECT ar.id, ar.score, a.max_score, t.school_id, t.term_number INTO r
  FROM public.assessment_results ar
  JOIN public.assessments a ON a.id=ar.assessment_id
  JOIN public.terms t ON t.id=a.term_id
  WHERE ar.score IS NOT NULL AND NOT coalesce(ar.is_absent,false) AND ar.score < a.max_score/2
    AND t.term_number BETWEEN 1 AND 3
    AND EXISTS (SELECT 1 FROM public.profiles p JOIN public.user_roles ur ON ur.user_id=p.user_id AND ur.role='admin' WHERE p.school_id=t.school_id)
  LIMIT 1;
  IF r.id IS NULL THEN RAISE EXCEPTION 'Test needs a failing grade in a school with an admin'; END IF;
  SELECT p.user_id INTO adm FROM public.profiles p JOIN public.user_roles ur ON ur.user_id=p.user_id AND ur.role='admin' WHERE p.school_id=r.school_id LIMIT 1;

  BEGIN
    SELECT success_rate*result_count INTO before_passed FROM public.calculate_school_excellence(r.term_number) WHERE school_id=r.school_id;

    -- Rule 1: a correction by the direction does not change the ranking.
    PERFORM set_config('request.jwt.claims',json_build_object('sub',adm,'role','authenticated')::text,true);
    PERFORM set_config('request.jwt.claim.sub',adm::text,true);
    PERFORM set_config('request.jwt.claim.role','authenticated',true);
    PERFORM set_config('evalscol.grade_correction','authorized',true);
    PERFORM set_config('evalscol.grade_reason','Contrôle automatique',true);
    UPDATE public.assessment_results SET score=r.max_score WHERE id=r.id;
    IF (SELECT score FROM public.assessment_results WHERE id=r.id) <> r.max_score THEN
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Correction was not applied, test is not exercising the rule';
    END IF;
    PERFORM set_config('request.jwt.claims','',true);
    PERFORM set_config('request.jwt.claim.sub','',true);
    PERFORM set_config('request.jwt.claim.role','',true);
    PERFORM set_config('evalscol.grade_correction','',true);
    SELECT success_rate*result_count INTO after_passed FROM public.calculate_school_excellence(r.term_number) WHERE school_id=r.school_id;
    IF after_passed IS DISTINCT FROM before_passed THEN
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE=format('Correction changed the ranking (%s -> %s)', before_passed, after_passed);
    END IF;

    -- Rule 2: graded students stay expected even when every enrollment is deactivated or removed.
    SELECT sum(n) INTO graded FROM (
      SELECT count(DISTINCT ar.student_id) n FROM public.terms t
      JOIN public.assessments a ON a.term_id=t.id JOIN public.assessment_results ar ON ar.assessment_id=a.id
      WHERE t.school_id=r.school_id AND t.term_number=r.term_number
        AND t.academic_year_id IN (SELECT ay.id FROM public.academic_years ay WHERE ay.name=(SELECT academic_year_name FROM public.calculate_school_excellence(r.term_number) LIMIT 1))
      GROUP BY t.id) x;
    UPDATE public.enrollments e SET status='withdrawn' FROM public.students s WHERE s.id=e.student_id AND s.school_id=r.school_id;
    SELECT expected_reports INTO expected_after FROM public.calculate_school_excellence(r.term_number) WHERE school_id=r.school_id;
    IF r.term_number < 3 AND coalesce(expected_after,0) < coalesce(graded,0) THEN
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE=format('Hidden enrollments lowered expected reports (%s < %s)', expected_after, graded);
    END IF;
    IF coalesce(expected_after,0) = 0 THEN
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Expected reports fell to zero';
    END IF;

    -- Rule 3: an assessment maximum outside 1..100 is refused.
    SELECT a.classroom_subject_id, a.term_id INTO cs, tm FROM public.assessments a JOIN public.assessment_results ar ON ar.assessment_id=a.id WHERE ar.id=r.id;
    BEGIN
      INSERT INTO public.assessments(classroom_subject_id, term_id, title, max_score, assessment_date)
      VALUES (cs, tm, 'Contrôle automatique', 100000, current_date);
      RAISE EXCEPTION USING ERRCODE='Z0002', MESSAGE='Absurd maximum score accepted';
    EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
    END;

    RAISE EXCEPTION USING ERRCODE='Z0001', MESSAGE='rollback';
  EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
  END;
END $$;
