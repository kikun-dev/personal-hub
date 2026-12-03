-- ============================================================
-- 065: Orbit の管理者向け30日操作ログを追加する (#495)
-- ============================================================

CREATE EXTENSION IF NOT EXISTS pg_cron;

CREATE TABLE public.orbit_audit_logs (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  occurred_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  actor_id uuid,
  operation text NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
  table_name text NOT NULL,
  record_key jsonb NOT NULL,
  previous_record_key jsonb,
  entity_refs jsonb NOT NULL,
  changed_fields text[] NOT NULL,
  before_data jsonb,
  after_data jsonb,
  transaction_id xid8 NOT NULL DEFAULT pg_current_xact_id()
);

ALTER TABLE public.orbit_audit_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.orbit_audit_logs FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.orbit_audit_logs TO authenticated;

CREATE POLICY orbit_audit_logs_select ON public.orbit_audit_logs
  FOR SELECT TO authenticated
  USING (
    (SELECT public.is_orbit_admin())
    AND occurred_at >= now() - interval '30 days'
  );

CREATE INDEX orbit_audit_logs_order_idx ON public.orbit_audit_logs (occurred_at DESC, id DESC);
CREATE INDEX orbit_audit_logs_actor_idx ON public.orbit_audit_logs (actor_id, occurred_at DESC, id DESC);
CREATE INDEX orbit_audit_logs_table_idx ON public.orbit_audit_logs (table_name, occurred_at DESC, id DESC);
CREATE INDEX orbit_audit_logs_operation_idx ON public.orbit_audit_logs (operation, occurred_at DESC, id DESC);
CREATE INDEX orbit_audit_logs_entity_refs_idx ON public.orbit_audit_logs USING gin (entity_refs jsonb_path_ops);
CREATE INDEX orbit_audit_logs_deleted_in_transaction_idx
  ON public.orbit_audit_logs (transaction_id, table_name, record_key) WHERE operation = 'DELETE';

CREATE FUNCTION public.orbit_audit_entity_refs(source_table text, source_row jsonb, source_key jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  refs jsonb := '[]'::jsonb;
  parent_table text;
  parent_column text;
  parent_id uuid;
  parent_row jsonb;
  parent_key jsonb;
  parent_refs jsonb;
BEGIN
  -- 公演自体に遷移できるよう、ライブへの参照と併せて保持する。
  IF source_table = 'orbit_live_performances' THEN
    refs := jsonb_build_array(jsonb_build_object('table', source_table, 'key', source_key));
  END IF;

  -- 参照マスタ全体を辿らず、編集対象を所有する親だけを辿る。
  FOR parent_table, parent_column IN
    SELECT mapping.parent_table, mapping.parent_column
    FROM (VALUES
      ('orbit_event_groups', 'orbit_events', 'event_id'),
      ('orbit_event_members', 'orbit_events', 'event_id'),
      ('orbit_group_penlight_colors', 'orbit_groups', 'group_id'),
      ('orbit_live_performance_absences', 'orbit_live_performances', 'performance_id'),
      ('orbit_live_performances', 'orbit_lives', 'live_id'),
      ('orbit_live_performer_groups', 'orbit_lives', 'live_id'),
      ('orbit_live_performer_members', 'orbit_lives', 'live_id'),
      ('orbit_member_groups', 'orbit_members', 'member_id'),
      ('orbit_member_sns', 'orbit_members', 'member_id'),
      ('orbit_release_bonus_videos', 'orbit_releases', 'release_id'),
      ('orbit_release_member_positions', 'orbit_releases', 'release_id'),
      ('orbit_release_members', 'orbit_releases', 'release_id'),
      ('orbit_release_tracks', 'orbit_releases', 'release_id'),
      ('orbit_release_tracks', 'orbit_tracks', 'track_id'),
      ('orbit_setlist_item_formation_members', 'orbit_setlist_item_formation_rows', 'formation_row_id'),
      ('orbit_setlist_item_formation_rows', 'orbit_setlist_items', 'setlist_item_id'),
      ('orbit_setlist_item_members', 'orbit_setlist_items', 'setlist_item_id'),
      ('orbit_setlist_items', 'orbit_live_performances', 'performance_id'),
      ('orbit_spot_appearance_members', 'orbit_spot_appearances', 'appearance_id'),
      ('orbit_spot_appearances', 'orbit_spots', 'spot_id'),
      ('orbit_spot_photos', 'orbit_spots', 'spot_id'),
      ('orbit_track_costumes', 'orbit_tracks', 'track_id'),
      ('orbit_track_credits', 'orbit_tracks', 'track_id'),
      ('orbit_track_formation_members', 'orbit_track_formation_rows', 'formation_row_id'),
      ('orbit_track_formation_rows', 'orbit_track_formations', 'formation_id'),
      ('orbit_track_formations', 'orbit_tracks', 'track_id'),
      ('orbit_track_members', 'orbit_tracks', 'track_id'),
      ('orbit_track_mvs', 'orbit_tracks', 'track_id'),
      ('orbit_track_videos', 'orbit_tracks', 'track_id')
    ) AS mapping(child_table, parent_table, parent_column)
    WHERE mapping.child_table = source_table
  LOOP
    parent_id := (source_row ->> parent_column)::uuid;
    IF parent_id IS NULL THEN
      CONTINUE;
    END IF;

    parent_key := jsonb_build_object('id', parent_id);
    EXECUTE format('SELECT to_jsonb(target) FROM public.%I AS target WHERE id = $1', parent_table)
      INTO parent_row USING parent_id;

    IF parent_row IS NOT NULL THEN
      parent_refs := public.orbit_audit_entity_refs(parent_table, parent_row, parent_key);
    ELSE
      -- FK の連鎖削除時は、同じトランザクションで先に削除された親の参照を引き継ぐ。
      SELECT log.entity_refs INTO parent_refs
      FROM public.orbit_audit_logs AS log
      WHERE log.operation = 'DELETE'
        AND log.transaction_id = pg_current_xact_id()
        AND log.table_name = parent_table
        AND log.record_key = parent_key
      ORDER BY log.id DESC LIMIT 1;
    END IF;

    refs := refs || coalesce(parent_refs, jsonb_build_array(
      jsonb_build_object('table', parent_table, 'key', parent_key)
    ));
  END LOOP;

  IF refs = '[]'::jsonb THEN
    RETURN jsonb_build_array(jsonb_build_object('table', source_table, 'key', source_key));
  END IF;
  RETURN refs;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.orbit_audit_entity_refs(text, jsonb, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.write_orbit_audit_log()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  ignored_columns CONSTANT text[] := ARRAY['created_by', 'updated_by', 'updated_at'];
  retained_columns CONSTANT text[] := string_to_array(TG_ARGV[0], ',');
  before_row jsonb;
  after_row jsonb;
  before_key jsonb;
  after_key jsonb;
  before_snapshot jsonb;
  after_snapshot jsonb;
  key_columns text[];
  fields text[];
  refs jsonb;
BEGIN
  IF TG_OP <> 'INSERT' THEN
    before_row := to_jsonb(OLD) - ignored_columns;
  END IF;
  IF TG_OP <> 'DELETE' THEN
    after_row := to_jsonb(NEW) - ignored_columns;
  END IF;
  IF before_row IS NOT DISTINCT FROM after_row THEN
    RETURN NULL;
  END IF;

  -- 主キーが複数列の場合も列名と値を保存する。
  SELECT array_agg(attribute.attname ORDER BY key.position) INTO key_columns
  FROM pg_catalog.pg_index AS pk
  CROSS JOIN LATERAL unnest(pk.indkey) WITH ORDINALITY AS key(attnum, position)
  JOIN pg_catalog.pg_attribute AS attribute
    ON attribute.attrelid = pk.indrelid AND attribute.attnum = key.attnum
  WHERE pk.indrelid = TG_RELID AND pk.indisprimary AND key.position <= pk.indnkeyatts;

  IF key_columns IS NULL THEN
    RAISE EXCEPTION 'Orbit audit requires a primary key on %', TG_TABLE_NAME;
  END IF;

  SELECT
    jsonb_object_agg(key, value) FILTER (WHERE key = ANY(key_columns)),
    coalesce(jsonb_object_agg(key, value) FILTER (WHERE key = ANY(retained_columns)), '{}'::jsonb)
    INTO before_key, before_snapshot FROM jsonb_each(before_row);
  SELECT
    jsonb_object_agg(key, value) FILTER (WHERE key = ANY(key_columns)),
    coalesce(jsonb_object_agg(key, value) FILTER (WHERE key = ANY(retained_columns)), '{}'::jsonb)
    INTO after_key, after_snapshot FROM jsonb_each(after_row);

  SELECT ARRAY(
    SELECT key FROM jsonb_each(coalesce(after_row, before_row))
    WHERE TG_OP <> 'UPDATE' OR (before_row -> key) IS DISTINCT FROM (after_row -> key)
    ORDER BY key
  ) INTO fields;

  -- 移し替えの際は、移動元と移動先の両方から操作をたどれるようにする。
  SELECT jsonb_agg(DISTINCT ref) INTO refs
  FROM jsonb_array_elements(
    CASE WHEN before_row IS NOT NULL
      THEN public.orbit_audit_entity_refs(TG_TABLE_NAME, before_row, before_key) ELSE '[]'::jsonb END
    ||
    CASE WHEN after_row IS NOT NULL
      THEN public.orbit_audit_entity_refs(TG_TABLE_NAME, after_row, after_key) ELSE '[]'::jsonb END
  ) AS item(ref);

  INSERT INTO public.orbit_audit_logs (
    actor_id, operation, table_name, record_key, previous_record_key,
    entity_refs, changed_fields, before_data, after_data
  ) VALUES (
    auth.uid(), TG_OP, TG_TABLE_NAME, coalesce(after_key, before_key),
    CASE WHEN TG_OP = 'UPDATE' AND before_key IS DISTINCT FROM after_key THEN before_key END,
    refs, fields,
    CASE WHEN before_row IS NOT NULL THEN before_snapshot END,
    CASE WHEN after_row IS NOT NULL THEN after_snapshot END
  );

  RETURN NULL;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.write_orbit_audit_log()
  FROM PUBLIC, anon, authenticated, service_role;

-- 行イメージは明示した列だけを保存する。URL・メディアパス・自由記述の
-- 変更はフィールド名で示し、その値は保存しない。参加記録は対象外。

DO $$
DECLARE
  target_table text;
  retained_columns text;
BEGIN
  FOR target_table, retained_columns IN
    SELECT * FROM (VALUES
      ('orbit_event_groups', 'event_id,group_id'),
      ('orbit_event_members', 'event_id,member_id'),
      ('orbit_event_types', 'color,name,sort_order'),
      ('orbit_events', 'date,end_date,event_type_id,is_member_history,start_time,title'),
      ('orbit_group_penlight_colors', 'group_id,hex,name,sort_order'),
      ('orbit_groups', 'color,is_active,is_catchall,max_generation,name_en,name_ja,sort_order,successor_id'),
      ('orbit_live_performance_absences', 'member_id,performance_id'),
      ('orbit_live_performances', 'doors_open_at,has_live_viewing,has_streaming,live_id,performance_date,sort_order,starts_at,venue_id'),
      ('orbit_live_performer_groups', 'group_id,live_id'),
      ('orbit_live_performer_members', 'live_id,member_id'),
      ('orbit_lives', 'live_type,name'),
      ('orbit_member_groups', 'generation,graduated_at,group_id,joined_at,member_id'),
      ('orbit_member_sns', 'display_name,member_id,sns_type,sort_order'),
      ('orbit_members', 'blood_type,date_of_birth,height_cm,name_en,name_ja,name_kana,penlight_color_1,penlight_color_2,zodiac'),
      ('orbit_people', 'date_of_birth,display_name,roles'),
      ('orbit_release_bonus_videos', 'edition,release_id,sort_order,title'),
      ('orbit_release_member_positions', 'is_front_special,is_hiatus,member_id,release_id'),
      ('orbit_release_members', 'member_id,release_id'),
      ('orbit_release_tracks', 'release_id,track_id,track_number'),
      ('orbit_releases', 'artwork_person_id,group_id,numbering,release_date,release_type,title'),
      ('orbit_setlist_item_formation_members', 'formation_row_id,member_id,slot_order'),
      ('orbit_setlist_item_formation_rows', 'member_count,row_number,setlist_item_id'),
      ('orbit_setlist_item_members', 'is_center,member_id,setlist_item_id,sort_order'),
      ('orbit_setlist_items', 'item_type,performance_id,performance_style,performance_styles,position,section,song_title,track_id'),
      ('orbit_spot_appearance_members', 'appearance_id,member_id'),
      ('orbit_spot_appearances', 'event_id,group_id,live_id,source_type,spot_id,subtype_id,track_id,video_id'),
      ('orbit_spot_photos', 'sort_order,spot_id'),
      ('orbit_spot_source_subtypes', 'name,source_type'),
      ('orbit_spots', 'name,prefecture'),
      ('orbit_track_costumes', 'sort_order,stylist_person_id,track_id'),
      ('orbit_track_credits', 'credit_role,person_id,sort_order,track_id'),
      ('orbit_track_formation_members', 'formation_row_id,member_id,slot_order'),
      ('orbit_track_formation_rows', 'formation_id,member_count,row_number'),
      ('orbit_track_formations', 'column_count,track_id'),
      ('orbit_track_members', 'is_center,member_id,track_id'),
      ('orbit_track_mvs', 'director_person_id,published_on,track_id'),
      ('orbit_track_videos', 'published_on,track_id,video_type'),
      ('orbit_tracks', 'artist_name,generation,group_id,label,title'),
      ('orbit_venues', 'capacity,name,prefecture'),
      ('orbit_wiki_pages', 'slug,sort_order,title')
    ) AS audited(table_name, retained_columns)
  LOOP
    -- RI_ConstraintTrigger より先に削除を記録し、連鎖削除から親をたどれるようにする。
    EXECUTE format(
      'CREATE TRIGGER "00_write_orbit_audit_log" AFTER INSERT OR UPDATE OR DELETE ON public.%I
       FOR EACH ROW EXECUTE FUNCTION public.write_orbit_audit_log(%L)',
      target_table, retained_columns
    );
  END LOOP;
END;
$$;

CREATE FUNCTION public.prune_orbit_audit_logs()
RETURNS void
LANGUAGE sql
SET search_path = ''
AS $$
  DELETE FROM public.orbit_audit_logs WHERE occurred_at < now() - interval '30 days';
$$;

REVOKE EXECUTE ON FUNCTION public.prune_orbit_audit_logs()
  FROM PUBLIC, anon, authenticated, service_role;

SELECT cron.schedule('orbit-audit-log-prune', '15 4 * * *', 'SELECT public.prune_orbit_audit_logs()');
