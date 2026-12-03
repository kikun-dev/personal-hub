-- ============================================================
-- 076: 操作履歴と作成・更新情報の操作者表示名を返す (#497)
-- ============================================================

CREATE FUNCTION public.read_orbit_audit_actor_names(
  p_actor_ids uuid[] DEFAULT '{}', p_include_history boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_orbit_admin() THEN
    RAISE EXCEPTION 'Sakalog admin required' USING ERRCODE = '42501';
  END IF;

  IF cardinality(p_actor_ids) > 100 THEN
    RAISE EXCEPTION 'Too many actor IDs' USING ERRCODE = '22023';
  END IF;

  RETURN (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', actors.id,
      'name', CASE
        WHEN account.id IS NULL THEN '削除済アカウント'
        ELSE coalesce(
          nullif(btrim(account.raw_user_meta_data ->> 'display_name'), ''),
          nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''),
          nullif(btrim(account.raw_user_meta_data ->> 'name'), ''),
          '表示名未設定'
        )
      END
    ) ORDER BY actors.id), '[]'::jsonb)
    FROM (
      SELECT id FROM unnest(p_actor_ids) AS requested(id) WHERE id IS NOT NULL
      UNION
      SELECT actor_id FROM public.orbit_audit_logs
      WHERE p_include_history AND actor_id IS NOT NULL
        AND occurred_at >= now() - interval '30 days'
    ) AS actors
    LEFT JOIN auth.users AS account ON account.id = actors.id AND account.deleted_at IS NULL
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.read_orbit_audit_actor_names(uuid[], boolean)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.read_orbit_audit_actor_names(uuid[], boolean) TO authenticated;
