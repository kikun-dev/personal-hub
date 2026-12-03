-- ============================================================
-- 074: editor の共有データ閲覧と書き込み境界を追加する (#496)
-- ============================================================

-- JWT の読み取りだけを関数所有者で実行し、専用 writer に管理 auth スキーマを公開しない。
ALTER FUNCTION public.is_orbit_admin() SECURITY DEFINER;
ALTER FUNCTION public.has_orbit_read_role() SECURITY DEFINER;

CREATE FUNCTION public.is_orbit_editor()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT auth.uid() IS NOT NULL
     AND COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'editor'
$$;

REVOKE EXECUTE ON FUNCTION public.is_orbit_editor() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_orbit_editor() TO authenticated, service_role;

-- 接続・継承・RLS バイパスを許さず、対象を限定した書き込み RPC でのみ使う。
-- db reset は DB 内のオブジェクトを初期化してもクラスタロールを保持する。
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'orbit_content_writer') THEN
    CREATE ROLE orbit_content_writer NOLOGIN NOINHERIT NOBYPASSRLS;
  ELSIF EXISTS (
    SELECT FROM pg_roles
    WHERE rolname = 'orbit_content_writer'
      AND (rolcanlogin OR rolinherit OR rolbypassrls OR rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication)
  ) THEN
    RAISE EXCEPTION 'orbit_content_writer must be a restricted database role';
  END IF;

  IF EXISTS (
    SELECT FROM pg_auth_members AS membership
    WHERE membership.member = 'orbit_content_writer'::regrole
      OR (membership.roleid = 'orbit_content_writer'::regrole AND membership.member <> current_user::regrole)
  ) THEN
    RAISE EXCEPTION 'orbit_content_writer role membership must be limited to the migration role';
  END IF;

  EXECUTE format('GRANT orbit_content_writer TO %I', current_user);
END;
$$;

CREATE SCHEMA orbit_editor_private;
REVOKE ALL ON SCHEMA orbit_editor_private FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE ON SCHEMA orbit_editor_private, public TO orbit_content_writer;
GRANT EXECUTE ON FUNCTION public.is_orbit_admin(), public.has_orbit_read_role(), public.is_orbit_editor()
  TO orbit_content_writer;

CREATE FUNCTION public.get_orbit_request_actor()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT auth.uid()
$$;

REVOKE EXECUTE ON FUNCTION public.get_orbit_request_actor() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_orbit_request_actor() TO authenticated, service_role, orbit_content_writer;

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
    NEW.created_by := public.get_orbit_request_actor();
    NEW.updated_by := NEW.created_by;
    RETURN NEW;
  END IF;

  NEW.created_by := OLD.created_by;

  IF (to_jsonb(NEW) - ignored_columns) IS DISTINCT FROM (to_jsonb(OLD) - ignored_columns) THEN
    NEW.updated_by := public.get_orbit_request_actor();
  ELSIF NOT (
    -- 業務データを変えない親更新を許すのは、監査ログからの所有者権限による
    -- ネストした更新で、操作者が現在の認証主体と一致する場合だけ。
    pg_trigger_depth() >= 3
    AND current_user = (
      SELECT pg_get_userbyid(proowner)
      FROM pg_catalog.pg_proc
      WHERE oid = 'public.set_orbit_parent_attribution()'::regprocedure
    )
    AND NEW.updated_by IS NOT DISTINCT FROM public.get_orbit_request_actor()
  ) THEN
    NEW.updated_by := OLD.updated_by;
  END IF;
  RETURN NEW;
END;
$$;

CREATE FUNCTION orbit_editor_private.assert_content_writer()
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  -- スキーマダンプから関数の所有者を復元できていない場合も権限を昇格させない。
  IF current_user <> 'orbit_content_writer' THEN
    RAISE insufficient_privilege USING MESSAGE = 'orbit_content_writer_required';
  END IF;
  IF NOT (public.is_orbit_admin() OR public.is_orbit_editor()) THEN
    RAISE insufficient_privilege USING MESSAGE = 'orbit_content_edit_forbidden';
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION orbit_editor_private.assert_content_writer()
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.assert_content_writer() TO orbit_content_writer;

DO $$
DECLARE
  table_name text;
  writable_tables constant text[] := ARRAY[
    'orbit_events', 'orbit_members', 'orbit_lives', 'orbit_live_performances', 'orbit_spots',
    'orbit_releases', 'orbit_tracks', 'orbit_people'
  ];
  child_tables constant text[] := ARRAY[
    'orbit_event_groups', 'orbit_event_members',
    'orbit_member_groups', 'orbit_member_sns',
    'orbit_live_performer_groups', 'orbit_live_performer_members', 'orbit_live_performance_absences',
    'orbit_setlist_items', 'orbit_setlist_item_members',
    'orbit_setlist_item_formation_rows', 'orbit_setlist_item_formation_members',
    'orbit_spot_appearances', 'orbit_spot_appearance_members', 'orbit_spot_photos',
    'orbit_release_bonus_videos', 'orbit_release_members', 'orbit_release_member_positions', 'orbit_release_tracks',
    'orbit_track_costumes', 'orbit_track_credits', 'orbit_track_mvs', 'orbit_track_videos',
    'orbit_track_formations', 'orbit_track_formation_rows', 'orbit_track_formation_members', 'orbit_track_members'
  ];
  readonly_tables constant text[] := ARRAY[
    'orbit_event_types', 'orbit_group_penlight_colors', 'orbit_groups',
    'orbit_spot_source_subtypes', 'orbit_venues', 'orbit_wiki_pages'
  ];
BEGIN
  -- 読み取りの対象は共有コンテンツだけ。既存 admin/viewer のポリシーに加える。
  FOREACH table_name IN ARRAY writable_tables || child_tables || readonly_tables LOOP
    EXECUTE format(
      'CREATE POLICY orbit_editor_select ON public.%I FOR SELECT TO authenticated, orbit_content_writer
       USING ((SELECT public.is_orbit_editor()))', table_name
    );
  END LOOP;

  -- JWT の editor に直接書き込み権限を与えず、専用ロールの RPC に限定する。
  FOREACH table_name IN ARRAY writable_tables || child_tables LOOP
    EXECUTE format('GRANT SELECT, INSERT, UPDATE ON public.%I TO orbit_content_writer', table_name);
    EXECUTE format(
      'CREATE POLICY orbit_rpc_insert ON public.%I FOR INSERT TO orbit_content_writer
       WITH CHECK ((SELECT public.is_orbit_admin() OR public.is_orbit_editor()))', table_name
    );
    EXECUTE format(
      'CREATE POLICY orbit_rpc_update ON public.%I FOR UPDATE TO orbit_content_writer
       USING ((SELECT public.is_orbit_admin() OR public.is_orbit_editor()))
       WITH CHECK ((SELECT public.is_orbit_admin() OR public.is_orbit_editor()))', table_name
    );
  END LOOP;

  FOREACH table_name IN ARRAY child_tables LOOP
    EXECUTE format('GRANT DELETE ON public.%I TO orbit_content_writer', table_name);
    EXECUTE format(
      'CREATE POLICY orbit_rpc_delete ON public.%I FOR DELETE TO orbit_content_writer
       USING ((SELECT public.is_orbit_admin() OR public.is_orbit_editor()))', table_name
    );
  END LOOP;

  -- 公演削除を含む既存 admin の保存のみ必要。editor は行トリガーで拒否する。
  GRANT DELETE ON public.orbit_live_performances TO orbit_content_writer;
  CREATE POLICY orbit_rpc_delete ON public.orbit_live_performances FOR DELETE TO orbit_content_writer
    USING ((SELECT public.is_orbit_admin() OR public.is_orbit_editor()));

  GRANT SELECT ON public.orbit_groups TO orbit_content_writer;

  -- 関連行の差し替えが存在しないテーブルのみ既存の単純な直接保存を使う。
  FOREACH table_name IN ARRAY ARRAY['orbit_people', 'orbit_venues', 'orbit_wiki_pages'] LOOP
    EXECUTE format(
      'CREATE POLICY orbit_editor_insert ON public.%I FOR INSERT TO authenticated
       WITH CHECK ((SELECT public.is_orbit_editor()))', table_name
    );
    EXECUTE format(
      'CREATE POLICY orbit_editor_update ON public.%I FOR UPDATE TO authenticated
       USING ((SELECT public.is_orbit_editor())) WITH CHECK ((SELECT public.is_orbit_editor()))', table_name
    );
  END LOOP;
END;
$$;

CREATE POLICY orbit_editor_insert_catchall ON public.orbit_tracks
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_orbit_editor()) AND label IS NULL AND generation IS NULL
    AND EXISTS (SELECT FROM public.orbit_groups WHERE id = orbit_tracks.group_id AND is_catchall)
  );

CREATE POLICY orbit_editor_update_catchall ON public.orbit_tracks
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_orbit_editor())
    AND EXISTS (SELECT FROM public.orbit_groups WHERE id = orbit_tracks.group_id AND is_catchall)
  )
  WITH CHECK (
    (SELECT public.is_orbit_editor())
    AND EXISTS (SELECT FROM public.orbit_groups WHERE id = orbit_tracks.group_id AND is_catchall)
  );

-- authenticated は admin と editor の共通 DB ロールのため、直接編集できる項目を行側で制限する。
CREATE FUNCTION public.guard_orbit_editor_direct_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  writable_fields text[] := TG_ARGV || ARRAY['updated_at', 'created_by', 'updated_by'];
BEGIN
  IF current_user = 'authenticated' AND public.is_orbit_editor()
    AND (to_jsonb(NEW) - writable_fields) IS DISTINCT FROM (to_jsonb(OLD) - writable_fields) THEN
    RAISE insufficient_privilege USING MESSAGE = 'orbit_editor_cannot_modify_managed_columns';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.guard_orbit_editor_direct_update()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER orbit_editor_direct_update_guard BEFORE UPDATE ON public.orbit_people
  FOR EACH ROW EXECUTE FUNCTION public.guard_orbit_editor_direct_update('display_name', 'roles', 'biography', 'date_of_birth');
CREATE TRIGGER orbit_editor_direct_update_guard BEFORE UPDATE ON public.orbit_venues
  FOR EACH ROW EXECUTE FUNCTION public.guard_orbit_editor_direct_update('name', 'prefecture', 'address', 'capacity', 'access', 'map_url', 'official_url', 'notes');
CREATE TRIGGER orbit_editor_direct_update_guard BEFORE UPDATE ON public.orbit_wiki_pages
  FOR EACH ROW EXECUTE FUNCTION public.guard_orbit_editor_direct_update('slug', 'title', 'body_markdown', 'sort_order');
CREATE TRIGGER orbit_editor_direct_update_guard BEFORE UPDATE ON public.orbit_tracks
  FOR EACH ROW EXECUTE FUNCTION public.guard_orbit_editor_direct_update('title', 'group_id', 'artist_name', 'note');

-- 私的な参加記録を連鎖削除できないよう、既存公演そのものの削除を拒否する。
CREATE FUNCTION public.guard_orbit_editor_performance_delete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF public.is_orbit_editor() THEN
    RAISE insufficient_privilege USING MESSAGE = 'orbit_editor_cannot_delete_performance';
  END IF;
  RETURN OLD;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.guard_orbit_editor_performance_delete()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER orbit_editor_performance_delete_guard BEFORE DELETE ON public.orbit_live_performances
  FOR EACH ROW EXECUTE FUNCTION public.guard_orbit_editor_performance_delete();

-- 別スポットの出典を暗黙に解除しない。動画の内容を同じ ID で編集することはできる。
CREATE FUNCTION public.guard_orbit_editor_video_delete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF public.is_orbit_editor() AND EXISTS (
    SELECT FROM public.orbit_spot_appearances WHERE video_id = OLD.id
  ) THEN
    RAISE insufficient_privilege USING MESSAGE = 'orbit_editor_cannot_delete_referenced_video';
  END IF;
  RETURN OLD;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.guard_orbit_editor_video_delete()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER orbit_editor_video_delete_guard BEFORE DELETE ON public.orbit_track_videos
  FOR EACH ROW EXECUTE FUNCTION public.guard_orbit_editor_video_delete();

CREATE POLICY orbit_editor_insert_images ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_orbit_editor()) AND (
      (bucket_id = 'member-images' AND name LIKE 'members/%')
      OR (bucket_id = 'release-images' AND name LIKE 'releases/%')
      OR (bucket_id = 'track-costume-images' AND name LIKE 'costumes/%')
      OR (bucket_id = 'spot-photos' AND name LIKE 'spots/%')
    )
  );
