-- ============================================================
-- 069: 関連データの操作を親の最終更新者に反映する (#495)
-- ============================================================

CREATE FUNCTION public.set_orbit_parent_attribution()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  parent_table text;
  parent_id uuid;
BEGIN
  -- 参照先マスタを更新せず、監査ログが解決済みの業務上の親だけを更新する。
  FOR parent_table, parent_id IN
    SELECT ref ->> 'table', (ref -> 'key' ->> 'id')::uuid
    FROM jsonb_array_elements(NEW.entity_refs) AS refs(ref)
    WHERE (ref ->> 'table', ref -> 'key') <> (NEW.table_name, NEW.record_key)
      AND ref ->> 'table' IN (
        'orbit_events', 'orbit_groups', 'orbit_members',
        'orbit_lives', 'orbit_live_performances', 'orbit_spots'
      )
    ORDER BY 1, 2
  LOOP
    EXECUTE format(
      'UPDATE public.%I SET updated_by = $2 WHERE id = $1 AND updated_by IS DISTINCT FROM $2',
      parent_table
    ) USING parent_id, NEW.actor_id;
  END LOOP;

  RETURN NULL;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.set_orbit_parent_attribution()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.set_orbit_row_attribution()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  ignored_columns CONSTANT text[] := ARRAY['created_by', 'updated_by', 'updated_at'];
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.created_by := auth.uid();
    NEW.updated_by := NEW.created_by;
    RETURN NEW;
  END IF;

  NEW.created_by := OLD.created_by;

  IF (to_jsonb(NEW) - ignored_columns) IS DISTINCT FROM (to_jsonb(OLD) - ignored_columns) THEN
    NEW.updated_by := auth.uid();
  ELSIF NOT (
    -- 業務データを変えない親更新を許すのは、監査ログからの所有者権限による
    -- ネストした更新で、操作者が現在の認証主体と一致する場合だけ。
    pg_trigger_depth() >= 3
    AND current_user = (
      SELECT pg_get_userbyid(proowner)
      FROM pg_catalog.pg_proc
      WHERE oid = 'public.set_orbit_parent_attribution()'::regprocedure
    )
    AND NEW.updated_by IS NOT DISTINCT FROM auth.uid()
  ) THEN
    NEW.updated_by := OLD.updated_by;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER stamp_orbit_parent_from_audit_event
  AFTER INSERT ON public.orbit_audit_logs
  FOR EACH ROW
  -- 差分保存に移行した関連テーブルが対象。グループ色は直接行単位で更新される。
  WHEN (NEW.table_name IN (
    'orbit_event_groups', 'orbit_event_members',
    'orbit_group_penlight_colors',
    'orbit_member_groups', 'orbit_member_sns',
    'orbit_live_performances', 'orbit_live_performer_groups', 'orbit_live_performer_members',
    'orbit_live_performance_absences',
    'orbit_setlist_items', 'orbit_setlist_item_members',
    'orbit_setlist_item_formation_rows', 'orbit_setlist_item_formation_members',
    'orbit_spot_appearances', 'orbit_spot_appearance_members', 'orbit_spot_photos'
  ))
  EXECUTE FUNCTION public.set_orbit_parent_attribution();
