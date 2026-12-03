-- ============================================================
-- 073: リリース・楽曲の関連変更を親の最終更新者へ反映する (#495)
-- ============================================================

CREATE OR REPLACE FUNCTION public.set_orbit_parent_attribution()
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
        'orbit_lives', 'orbit_live_performances', 'orbit_spots',
        'orbit_releases', 'orbit_tracks'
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

DROP TRIGGER stamp_orbit_parent_from_audit_event ON public.orbit_audit_logs;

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
    'orbit_spot_appearances', 'orbit_spot_appearance_members', 'orbit_spot_photos',
    'orbit_release_bonus_videos', 'orbit_release_members', 'orbit_release_member_positions', 'orbit_release_tracks',
    'orbit_track_costumes', 'orbit_track_credits', 'orbit_track_mvs', 'orbit_track_videos',
    'orbit_track_formations', 'orbit_track_formation_rows', 'orbit_track_formation_members', 'orbit_track_members'
  ))
  EXECUTE FUNCTION public.set_orbit_parent_attribution();

-- リリース・楽曲の削除も、連鎖する収録曲リンクでは保存 RPC と同じ順序でロックする。
CREATE FUNCTION public.lock_orbit_music_parent_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('public.orbit_release_tracks', 0));
  RETURN NULL;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.lock_orbit_music_parent_delete()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER lock_orbit_release_delete
  BEFORE DELETE ON public.orbit_releases
  FOR EACH STATEMENT EXECUTE FUNCTION public.lock_orbit_music_parent_delete();

CREATE TRIGGER lock_orbit_track_delete
  BEFORE DELETE ON public.orbit_tracks
  FOR EACH STATEMENT EXECUTE FUNCTION public.lock_orbit_music_parent_delete();
