-- ============================================================
-- 064: Orbit の既存行に作成者・最終更新者を記録する (#495)
-- ============================================================
-- 既存行の日時を更新せず、操作者は不明のまま保持する。
-- 操作者 UUID は Auth アカウントの削除後も保持するため外部キーを設けない。

CREATE FUNCTION public.set_orbit_row_attribution()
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
  -- 既存の updated_at トリガーやクライアント指定の操作者だけでは更新者を変えない。
  IF (to_jsonb(NEW) - ignored_columns) IS DISTINCT FROM (to_jsonb(OLD) - ignored_columns) THEN
    NEW.updated_by := auth.uid();
  ELSE
    NEW.updated_by := OLD.updated_by;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.set_orbit_row_attribution() FROM PUBLIC, anon, authenticated;

DO $$
DECLARE
  table_name text;
BEGIN
  -- 今回の対象を固定し、将来の監査ログや新規テーブルへの誤適用を防ぐ。
  FOREACH table_name IN ARRAY ARRAY[
    'orbit_event_groups',
    'orbit_event_members',
    'orbit_event_types',
    'orbit_events',
    'orbit_group_penlight_colors',
    'orbit_groups',
    'orbit_live_attendances',
    'orbit_live_performance_absences',
    'orbit_live_performances',
    'orbit_live_performer_groups',
    'orbit_live_performer_members',
    'orbit_lives',
    'orbit_member_groups',
    'orbit_member_sns',
    'orbit_members',
    'orbit_people',
    'orbit_release_bonus_videos',
    'orbit_release_member_positions',
    'orbit_release_members',
    'orbit_release_tracks',
    'orbit_releases',
    'orbit_setlist_item_formation_members',
    'orbit_setlist_item_formation_rows',
    'orbit_setlist_item_members',
    'orbit_setlist_items',
    'orbit_spot_appearance_members',
    'orbit_spot_appearances',
    'orbit_spot_photos',
    'orbit_spot_source_subtypes',
    'orbit_spots',
    'orbit_track_costumes',
    'orbit_track_credits',
    'orbit_track_formation_members',
    'orbit_track_formation_rows',
    'orbit_track_formations',
    'orbit_track_members',
    'orbit_track_mvs',
    'orbit_track_videos',
    'orbit_tracks',
    'orbit_venues',
    'orbit_wiki_pages'
  ]
  LOOP
    EXECUTE format(
      'ALTER TABLE public.%I ADD COLUMN created_by uuid, ADD COLUMN updated_by uuid',
      table_name
    );
    EXECUTE format(
      'CREATE TRIGGER set_orbit_row_attribution BEFORE INSERT OR UPDATE ON public.%I
       FOR EACH ROW EXECUTE FUNCTION public.set_orbit_row_attribution()',
      table_name
    );
  END LOOP;
END;
$$;
