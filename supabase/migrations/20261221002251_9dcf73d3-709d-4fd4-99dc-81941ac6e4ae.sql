-- 1. Assessments: only the school's direction and teachers may write; values must be sane.
CREATE OR REPLACE FUNCTION public.is_school_staff(_school_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT auth.uid() IS NOT NULL AND (
    EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = auth.uid() AND role = 'super_admin')
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.user_id = auth.uid() AND p.school_id = _school_id
        AND (
          EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = auth.uid() AND ur.role IN ('admin', 'teacher'))
          OR EXISTS (SELECT 1 FROM public.teachers t WHERE t.user_id = auth.uid() AND t.school_id = _school_id)
        )
    )
  );
$$;
REVOKE ALL ON FUNCTION public.is_school_staff(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_school_staff(uuid) TO authenticated, service_role;

DROP POLICY IF EXISTS "Users can access their school's assessments" ON public.assessments;

CREATE POLICY "School members can view assessments" ON public.assessments
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.classroom_subjects cs
    JOIN public.classrooms cl ON cl.id = cs.classroom_id
    JOIN public.campuses c ON c.id = cl.campus_id
    WHERE cs.id = assessments.classroom_subject_id AND public.user_belongs_to_school(c.school_id)
  ));

CREATE POLICY "School staff can create assessments" ON public.assessments
  FOR INSERT TO authenticated
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.classroom_subjects cs
    JOIN public.classrooms cl ON cl.id = cs.classroom_id
    JOIN public.campuses c ON c.id = cl.campus_id
    WHERE cs.id = assessments.classroom_subject_id
      AND public.user_belongs_to_school(c.school_id) AND public.is_school_staff(c.school_id)
  ));

CREATE POLICY "School staff can update assessments" ON public.assessments
  FOR UPDATE TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.classroom_subjects cs
    JOIN public.classrooms cl ON cl.id = cs.classroom_id
    JOIN public.campuses c ON c.id = cl.campus_id
    WHERE cs.id = assessments.classroom_subject_id
      AND public.user_belongs_to_school(c.school_id) AND public.is_school_staff(c.school_id)
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.classroom_subjects cs
    JOIN public.classrooms cl ON cl.id = cs.classroom_id
    JOIN public.campuses c ON c.id = cl.campus_id
    WHERE cs.id = assessments.classroom_subject_id
      AND public.user_belongs_to_school(c.school_id) AND public.is_school_staff(c.school_id)
  ));

CREATE POLICY "School staff can delete assessments" ON public.assessments
  FOR DELETE TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.classroom_subjects cs
    JOIN public.classrooms cl ON cl.id = cs.classroom_id
    JOIN public.campuses c ON c.id = cl.campus_id
    WHERE cs.id = assessments.classroom_subject_id
      AND public.user_belongs_to_school(c.school_id) AND public.is_school_staff(c.school_id)
  ));

CREATE OR REPLACE FUNCTION public.validate_assessment_values()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_class_school uuid; v_term_school uuid;
BEGIN
  IF NEW.max_score IS NULL OR NEW.max_score::text IN ('NaN', 'Infinity', '-Infinity')
     OR NEW.max_score < 1 OR NEW.max_score > 100 THEN
    RAISE EXCEPTION 'La note maximale doit être comprise entre 1 et 100.' USING ERRCODE = '22023';
  END IF;
  IF NEW.term_id IS NOT NULL THEN
    SELECT c.school_id INTO v_class_school
    FROM public.classroom_subjects cs
    JOIN public.classrooms cl ON cl.id = cs.classroom_id
    JOIN public.campuses c ON c.id = cl.campus_id
    WHERE cs.id = NEW.classroom_subject_id;
    SELECT t.school_id INTO v_term_school FROM public.terms t WHERE t.id = NEW.term_id;
    IF v_class_school IS DISTINCT FROM v_term_school THEN
      RAISE EXCEPTION 'La période et la classe doivent appartenir à la même école.' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.validate_assessment_values() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS validate_assessment_values ON public.assessments;
CREATE TRIGGER validate_assessment_values
  BEFORE INSERT OR UPDATE OF max_score, term_id, classroom_subject_id ON public.assessments
  FOR EACH ROW EXECUTE FUNCTION public.validate_assessment_values();

-- 2. Ranking: original grades only, and graded students always count as expected report cards.
CREATE OR REPLACE FUNCTION public.calculate_school_excellence(p_term_number integer)
 RETURNS TABLE(school_id uuid, school_name text, country text, city text, academic_year_name text, term_number integer, is_annual boolean, pedagogical_score numeric, bulletin_score numeric, parent_score numeric, total_score numeric, success_rate numeric, bulletin_rate numeric, parent_rate numeric, result_count integer, on_time_reports integer, expected_reports integer, active_parents integer, parent_accounts integer, global_rank integer, country_rank integer, total_schools integer, country_schools integer, calculated_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF p_term_number NOT BETWEEN 1 AND 3 THEN
    RAISE EXCEPTION 'Le trimestre doit être compris entre 1 et 3';
  END IF;

  RETURN QUERY
  WITH selected_year AS (
    SELECT ay.name
    FROM public.academic_years ay
    WHERE EXISTS (
      SELECT 1 FROM public.terms t
      WHERE t.academic_year_id = ay.id AND t.term_number = p_term_number
    )
    GROUP BY ay.name
    ORDER BY max(ay.end_date) DESC
    LIMIT 1
  ),
  school_years AS (
    SELECT ay.id AS academic_year_id, ay.school_id, ay.name, ay.start_date, ay.end_date
    FROM public.academic_years ay
    JOIN selected_year sy ON sy.name = ay.name
  ),
  scope_terms AS (
    SELECT t.id, t.school_id, t.academic_year_id, t.start_date, t.end_date, t.term_number
    FROM public.terms t
    JOIN selected_year sy ON sy.name = (
      SELECT ay.name FROM public.academic_years ay WHERE ay.id = t.academic_year_id
    )
    WHERE (p_term_number = 3 OR t.term_number = p_term_number)
  ),
  school_periods AS (
    SELECT st.school_id, min(st.start_date) AS start_date, max(st.end_date) AS end_date
    FROM scope_terms st
    GROUP BY st.school_id
  ),
  -- Each grade at its originally recorded value: later corrections by the direction
  -- stay in the school's records and audit log but never move the public ranking.
  original_results AS (
    SELECT
      st.school_id,
      st.id AS term_id,
      ar.id,
      ar.student_id,
      a.max_score,
      CASE WHEN o.result_id IS NULL THEN ar.score
           WHEN o.event_type = 'correction' THEN o.old_score ELSE o.new_score END AS score,
      CASE WHEN o.result_id IS NULL THEN coalesce(ar.is_absent, false)
           WHEN o.event_type = 'correction' THEN coalesce(o.old_absent, false)
           ELSE coalesce(o.new_absent, false) END AS is_absent
    FROM scope_terms st
    JOIN public.assessments a ON a.term_id = st.id
    JOIN public.assessment_results ar ON ar.assessment_id = a.id
    LEFT JOIN LATERAL (
      SELECT g.result_id, g.event_type, g.old_score, g.new_score, g.old_absent, g.new_absent
      FROM public.grade_audit_log g
      WHERE g.result_id = ar.id
      ORDER BY g.created_at ASC, g.id ASC
      LIMIT 1
    ) o ON true
  ),
  evaluation_metrics AS (
    SELECT
      orr.school_id,
      count(*) FILTER (WHERE orr.score IS NOT NULL AND NOT orr.is_absent)::integer AS result_count,
      count(*) FILTER (
        WHERE orr.score IS NOT NULL AND NOT orr.is_absent
          AND orr.max_score > 0 AND orr.score >= (orr.max_score / 2)
      )::integer AS passed_count
    FROM original_results orr
    GROUP BY orr.school_id
  ),
  -- A student graded during a term is owed a report card for it, whatever happens
  -- to the enrollment afterwards.
  graded_metrics AS (
    SELECT g.school_id, sum(g.students)::integer AS graded_students
    FROM (
      SELECT orr.school_id, orr.term_id, count(DISTINCT orr.student_id) AS students
      FROM original_results orr
      GROUP BY orr.school_id, orr.term_id
    ) g
    GROUP BY g.school_id
  ),
  reporting_metrics AS (
    SELECT
      st.school_id,
      count(rc.id)::integer AS generated_reports,
      count(rc.id) FILTER (
        WHERE rc.generated_at IS NOT NULL AND rc.generated_at::date <= st.end_date + 7
      )::integer AS on_time_reports
    FROM scope_terms st
    LEFT JOIN public.report_cards rc ON rc.term_id = st.id
    GROUP BY st.school_id
  ),
  term_metrics AS (
    SELECT st.school_id, count(*)::integer AS term_count
    FROM scope_terms st
    GROUP BY st.school_id
  ),
  enrollment_metrics AS (
    SELECT ay.school_id, count(e.id)::integer AS enrollment_count
    FROM school_years ay
    LEFT JOIN public.enrollments e
      ON e.academic_year_id = ay.academic_year_id AND coalesce(e.status, 'active') = 'active'
    GROUP BY ay.school_id
  ),
  parent_ids AS (
    SELECT s.school_id, s.parent_user_id AS user_id
    FROM public.students s
    WHERE s.parent_user_id IS NOT NULL
    UNION
    SELECT p.school_id, p.user_id
    FROM public.profiles p
    WHERE p.user_type = 'parent' AND p.school_id IS NOT NULL
  ),
  parent_metrics AS (
    SELECT
      pi.school_id,
      count(*)::integer AS parent_accounts,
      count(*) FILTER (
        WHERE sp.start_date IS NOT NULL AND EXISTS (
          SELECT 1 FROM public.user_activity_logs ual
          WHERE ual.user_id = pi.user_id
            AND ual.action_type IN ('USER_LOGIN', 'PARENT_PORTAL_VIEW')
            AND ual.created_at >= sp.start_date::timestamp with time zone
            AND ual.created_at < (sp.end_date + 1)::timestamp with time zone
        )
      )::integer AS active_parents
    FROM parent_ids pi
    LEFT JOIN school_periods sp ON sp.school_id = pi.school_id
    GROUP BY pi.school_id
  ),
  base AS (
    SELECT
      s.id AS school_id,
      s.name AS school_name,
      coalesce(nullif(btrim(s.country), ''), 'Non renseigné') AS country,
      s.city,
      (SELECT sy.name FROM selected_year sy) AS academic_year_name,
      p_term_number AS term_number,
      (p_term_number = 3) AS is_annual,
      coalesce(em.result_count, 0)::integer AS result_count,
      coalesce(em.passed_count, 0)::integer AS passed_count,
      coalesce(rm.generated_reports, 0)::integer AS generated_reports,
      coalesce(rm.on_time_reports, 0)::integer AS on_time_reports,
      greatest(
        coalesce(enm.enrollment_count, 0) * coalesce(tm.term_count, 0),
        coalesce(gm.graded_students, 0),
        coalesce(rm.generated_reports, 0)
      )::integer AS expected_reports,
      coalesce(pm.active_parents, 0)::integer AS active_parents,
      coalesce(pm.parent_accounts, 0)::integer AS parent_accounts
    FROM public.schools s
    LEFT JOIN evaluation_metrics em ON em.school_id = s.id
    LEFT JOIN graded_metrics gm ON gm.school_id = s.id
    LEFT JOIN reporting_metrics rm ON rm.school_id = s.id
    LEFT JOIN term_metrics tm ON tm.school_id = s.id
    LEFT JOIN enrollment_metrics enm ON enm.school_id = s.id
    LEFT JOIN parent_metrics pm ON pm.school_id = s.id
  ),
  rates AS (
    SELECT
      b.*,
      CASE WHEN b.result_count > 0
        THEN round((100.0 * b.passed_count / b.result_count)::numeric, 2)
        ELSE 0::numeric END AS success_rate,
      CASE WHEN b.expected_reports > 0
        THEN round((100.0 * b.on_time_reports / b.expected_reports)::numeric, 2)
        ELSE 0::numeric END AS bulletin_rate,
      CASE WHEN b.parent_accounts > 0
        THEN round((100.0 * b.active_parents / b.parent_accounts)::numeric, 2)
        ELSE 0::numeric END AS parent_rate
    FROM base b
  ),
  scores AS (
    SELECT
      r.*,
      round((0.50 * r.success_rate)::numeric, 2) AS pedagogical_score,
      round((0.25 * r.bulletin_rate)::numeric, 2) AS bulletin_score,
      round((0.25 * r.parent_rate)::numeric, 2) AS parent_score
    FROM rates r
  ),
  totals AS (
    SELECT
      sc.*,
      (sc.pedagogical_score + sc.bulletin_score + sc.parent_score)::numeric AS total_score
    FROM scores sc
  ),
  ranked AS (
    SELECT
      t.*,
      row_number() OVER (
        ORDER BY t.total_score DESC, t.pedagogical_score DESC, t.bulletin_score DESC,
          t.parent_score DESC, lower(t.school_name), t.school_id
      )::integer AS global_rank,
      row_number() OVER (
        PARTITION BY lower(t.country)
        ORDER BY t.total_score DESC, t.pedagogical_score DESC, t.bulletin_score DESC,
          t.parent_score DESC, lower(t.school_name), t.school_id
      )::integer AS country_rank,
      count(*) OVER ()::integer AS total_schools,
      count(*) OVER (PARTITION BY lower(t.country))::integer AS country_schools
    FROM totals t
  )
  SELECT
    r.school_id, r.school_name, r.country, r.city, r.academic_year_name,
    r.term_number, r.is_annual, r.pedagogical_score, r.bulletin_score,
    r.parent_score, r.total_score, r.success_rate, r.bulletin_rate, r.parent_rate,
    r.result_count, r.on_time_reports, r.expected_reports, r.active_parents,
    r.parent_accounts, r.global_rank, r.country_rank, r.total_schools,
    r.country_schools, now() AS calculated_at
  FROM ranked r;
END;
$function$;