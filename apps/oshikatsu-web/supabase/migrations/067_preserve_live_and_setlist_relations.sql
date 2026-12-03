-- ============================================================
-- 067: ライブ・セットリストの関連行を差分保存する (#495)
-- ============================================================

CREATE OR REPLACE FUNCTION public.upsert_orbit_live(
  p_id UUID,
  p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_live_id uuid;
  v_name text := p_payload->>'name';
  v_live_type text := p_payload->>'live_type';
  v_description text := NULLIF(p_payload->>'description', '');
  v_group_ids uuid[];
  v_member_ids uuid[];
  v_performance jsonb;
  v_performance_id uuid;
  v_keep_performance_ids uuid[];
  v_fields public.orbit_live_performances%ROWTYPE;
  v_absences jsonb;
  v_absence_ids uuid[];
  v_sort int := 0;
BEGIN
  IF p_id IS NULL THEN
    INSERT INTO public.orbit_lives (name, live_type, description)
    VALUES (v_name, v_live_type, v_description)
    RETURNING id INTO v_live_id;
  ELSE
    -- セットリスト保存と同じライブ→公演の順序でロックする。
    SELECT id INTO v_live_id FROM public.orbit_lives WHERE id = p_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'orbit_live not found: %', p_id;
    END IF;

    UPDATE public.orbit_lives
    SET name = v_name, live_type = v_live_type, description = v_description
    WHERE id = v_live_id
      AND (name, live_type, description) IS DISTINCT FROM (v_name, v_live_type, v_description);

    SELECT ARRAY(
      SELECT NULLIF(performance->>'id', '')::uuid
      FROM jsonb_array_elements(COALESCE(p_payload->'performances', '[]'::jsonb)) AS performance
      WHERE NULLIF(performance->>'id', '') IS NOT NULL
    ) INTO v_keep_performance_ids;

    DELETE FROM public.orbit_live_performances
    WHERE live_id = v_live_id AND NOT (id = ANY(v_keep_performance_ids));
  END IF;

  v_group_ids := ARRAY(
    SELECT value::uuid FROM jsonb_array_elements_text(COALESCE(p_payload->'performer_group_ids', '[]'::jsonb))
  );
  v_member_ids := ARRAY(
    SELECT value::uuid FROM jsonb_array_elements_text(COALESCE(p_payload->'performer_member_ids', '[]'::jsonb))
  );

  DELETE FROM public.orbit_live_performer_groups AS existing
  WHERE existing.live_id = v_live_id
    AND NOT EXISTS (SELECT FROM unnest(v_group_ids) AS wanted(id) WHERE wanted.id = existing.group_id);

  INSERT INTO public.orbit_live_performer_groups (live_id, group_id)
  SELECT v_live_id, wanted.id FROM unnest(v_group_ids) AS wanted(id)
  WHERE NOT EXISTS (
    SELECT FROM public.orbit_live_performer_groups AS existing
    WHERE existing.live_id = v_live_id AND existing.group_id = wanted.id
  );

  DELETE FROM public.orbit_live_performer_members AS existing
  WHERE existing.live_id = v_live_id
    AND NOT EXISTS (SELECT FROM unnest(v_member_ids) AS wanted(id) WHERE wanted.id = existing.member_id);

  INSERT INTO public.orbit_live_performer_members (live_id, member_id)
  SELECT v_live_id, wanted.id FROM unnest(v_member_ids) AS wanted(id)
  WHERE NOT EXISTS (
    SELECT FROM public.orbit_live_performer_members AS existing
    WHERE existing.live_id = v_live_id AND existing.member_id = wanted.id
  );

  -- 残存済みの出演関係を INSERT から省いても、従来どおり入力の重複を拒否する。
  IF EXISTS (SELECT FROM unnest(v_group_ids) AS wanted(id) GROUP BY wanted.id HAVING count(*) > 1)
    OR EXISTS (SELECT FROM unnest(v_member_ids) AS wanted(id) GROUP BY wanted.id HAVING count(*) > 1) THEN
    RAISE unique_violation USING MESSAGE = 'duplicate live performer';
  END IF;

  FOR v_performance IN
    SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'performances', '[]'::jsonb))
  LOOP
    v_performance_id := NULLIF(v_performance->>'id', '')::uuid;
    v_fields.venue_id := NULLIF(v_performance->>'venue_id', '')::uuid;
    v_fields.performance_date := NULLIF(v_performance->>'performance_date', '')::date;
    v_fields.doors_open_at := NULLIF(v_performance->>'doors_open_at', '');
    v_fields.starts_at := NULLIF(v_performance->>'starts_at', '');
    v_fields.has_streaming := COALESCE((v_performance->>'has_streaming')::boolean, false);
    v_fields.has_live_viewing := COALESCE((v_performance->>'has_live_viewing')::boolean, false);

    IF v_performance_id IS NULL THEN
      INSERT INTO public.orbit_live_performances (
        live_id, venue_id, performance_date, doors_open_at, starts_at, has_streaming, has_live_viewing, sort_order
      ) VALUES (
        v_live_id, v_fields.venue_id, v_fields.performance_date, v_fields.doors_open_at,
        v_fields.starts_at, v_fields.has_streaming, v_fields.has_live_viewing, v_sort
      )
      RETURNING id INTO v_performance_id;
    ELSE
      -- 公演 ID は、このライブに属するものだけ使用できる。
      PERFORM FROM public.orbit_live_performances
      WHERE id = v_performance_id AND live_id = v_live_id FOR NO KEY UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'orbit_live_performance not found: %', v_performance_id;
      END IF;

      UPDATE public.orbit_live_performances
      SET venue_id = v_fields.venue_id,
          performance_date = v_fields.performance_date,
          doors_open_at = v_fields.doors_open_at,
          starts_at = v_fields.starts_at,
          has_streaming = v_fields.has_streaming,
          has_live_viewing = v_fields.has_live_viewing,
          sort_order = v_sort
      WHERE id = v_performance_id
        AND (venue_id, performance_date, doors_open_at, starts_at, has_streaming, has_live_viewing, sort_order)
          IS DISTINCT FROM (v_fields.venue_id, v_fields.performance_date, v_fields.doors_open_at,
            v_fields.starts_at, v_fields.has_streaming, v_fields.has_live_viewing, v_sort);
    END IF;

    v_absences := COALESCE(v_performance->'absences', '[]'::jsonb);
    v_absence_ids := ARRAY(
      SELECT (absence->>'member_id')::uuid
      FROM jsonb_array_elements(v_absences) AS absence
      WHERE NULLIF(absence->>'member_id', '') IS NOT NULL
    );
    IF EXISTS (SELECT FROM unnest(v_absence_ids) AS wanted(id) GROUP BY wanted.id HAVING count(*) > 1) THEN
      RAISE unique_violation USING MESSAGE = 'duplicate performance absence';
    END IF;

    DELETE FROM public.orbit_live_performance_absences
    WHERE performance_id = v_performance_id AND NOT (member_id = ANY(v_absence_ids));

    INSERT INTO public.orbit_live_performance_absences AS existing (performance_id, member_id, note)
    SELECT v_performance_id, (absence->>'member_id')::uuid, NULLIF(absence->>'note', '')
    FROM jsonb_array_elements(v_absences) AS absence
    WHERE NULLIF(absence->>'member_id', '') IS NOT NULL
    ON CONFLICT (performance_id, member_id) DO UPDATE SET note = excluded.note
      WHERE existing.note IS DISTINCT FROM excluded.note;

    v_sort := v_sort + 1;
  END LOOP;

  RETURN v_live_id;
END;
$$;

-- 同じ行のスロットを一括で入れ替えられるよう、一意性を文末で確認する。
ALTER TABLE public.orbit_setlist_item_formation_members
  ADD CONSTRAINT idx_orbit_setlist_item_formation_members_unique_slot
  UNIQUE USING INDEX idx_orbit_setlist_item_formation_members_unique_slot DEFERRABLE INITIALLY IMMEDIATE;

CREATE OR REPLACE FUNCTION public.replace_performance_setlist(
  p_performance_id uuid,
  p_payload jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_live_id uuid;
  v_items jsonb := COALESCE(p_payload->'items', '[]'::jsonb);
  v_explicit_ids uuid[];
  v_saved_ids uuid[] := ARRAY[]::uuid[];
  v_item jsonb;
  v_item_id uuid;
  v_position int := 0;
  v_fields public.orbit_setlist_items%ROWTYPE;
  v_members jsonb;
  v_formation_rows jsonb;
  v_formation_row record;
  v_formation_row_id uuid;
BEGIN
  SELECT live_id INTO v_live_id FROM public.orbit_live_performances WHERE id = p_performance_id;

  PERFORM FROM public.orbit_lives WHERE id = v_live_id FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'orbit_live_performance not found: %', p_performance_id;
  END IF;

  PERFORM FROM public.orbit_live_performances
  WHERE id = p_performance_id AND live_id = v_live_id FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'orbit_live_performance not found: %', p_performance_id;
  END IF;

  v_explicit_ids := ARRAY(
    SELECT NULLIF(item->>'id', '')::uuid FROM jsonb_array_elements(v_items) AS item
    WHERE NULLIF(item->>'id', '') IS NOT NULL
  );
  IF EXISTS (SELECT FROM unnest(v_explicit_ids) AS wanted(id) GROUP BY wanted.id HAVING count(*) > 1) THEN
    RAISE unique_violation USING MESSAGE = 'duplicate setlist item';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items)
  LOOP
    v_item_id := NULLIF(v_item->>'id', '')::uuid;
    v_fields.item_type := v_item->>'item_type';
    v_fields.track_id := NULLIF(v_item->>'track_id', '')::uuid;
    v_fields.song_title := NULLIF(v_item->>'song_title', '');
    v_fields.note := NULLIF(v_item->>'note', '');
    v_fields.section := COALESCE(NULLIF(v_item->>'section', ''), 'main');
    v_fields.costume_note := NULLIF(v_item->>'costume_note', '');
    -- 旧 payload の単一値と、新 payload の配列の両方を受け付ける。
    v_fields.performance_style := COALESCE(
      NULLIF(v_item->'performance_styles'->>0, ''), NULLIF(v_item->>'performance_style', '')
    );
    v_fields.performance_styles := CASE
      WHEN v_item ? 'performance_styles' THEN ARRAY(
        SELECT jsonb_array_elements_text(COALESCE(v_item->'performance_styles', '[]'::jsonb))
      )
      WHEN NULLIF(v_item->>'performance_style', '') IS NOT NULL
        THEN ARRAY[NULLIF(v_item->>'performance_style', '')]
      ELSE ARRAY[]::text[]
    END;

    SELECT COALESCE(jsonb_agg(
      jsonb_build_object(
        'member_id', (member->>'member_id')::uuid,
        'is_center', COALESCE((member->>'is_center')::boolean, false)
      ) ORDER BY position
    ), '[]'::jsonb) INTO v_members
    FROM jsonb_array_elements(COALESCE(v_item->'members', '[]'::jsonb)) WITH ORDINALITY AS input(member, position)
    WHERE NULLIF(member->>'member_id', '') IS NOT NULL;

    SELECT COALESCE(jsonb_agg(
      jsonb_build_object(
        'row_number', (formation->>'row_number')::int,
        'member_count', jsonb_array_length(COALESCE(formation->'member_ids', '[]'::jsonb)),
        'member_ids', ARRAY(
          SELECT member_id::uuid
          FROM jsonb_array_elements_text(COALESCE(formation->'member_ids', '[]'::jsonb))
            WITH ORDINALITY AS input(member_id, slot)
          WHERE member_id <> ''
          ORDER BY slot
        )
      ) ORDER BY (formation->>'row_number')::int
    ), '[]'::jsonb) INTO v_formation_rows
    FROM jsonb_array_elements(COALESCE(v_item->'formation_rows', '[]'::jsonb)) AS formation;

    IF EXISTS (
      SELECT FROM jsonb_to_recordset(v_members) AS wanted(member_id uuid)
      GROUP BY wanted.member_id HAVING count(*) > 1
    ) OR EXISTS (
      SELECT FROM jsonb_to_recordset(v_formation_rows) AS wanted(row_number int)
      GROUP BY wanted.row_number HAVING count(*) > 1
    ) THEN
      RAISE unique_violation USING MESSAGE = 'duplicate setlist member or formation row';
    END IF;

    IF v_item_id IS NOT NULL THEN
      PERFORM FROM public.orbit_setlist_items
      WHERE performance_id = p_performance_id AND id = v_item_id;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'orbit_setlist_item not found: %', v_item_id;
      END IF;
    ELSIF NOT (v_item ? 'id') THEN
      -- 旧クライアントに項目 ID がない場合は、関連データを含め完全に同じ行だけ再利用する。
      -- 新クライアントの明示された null は新規項目を表す。
      SELECT existing.id INTO v_item_id
      FROM public.orbit_setlist_items AS existing
      WHERE existing.performance_id = p_performance_id
        AND NOT (existing.id = ANY(v_explicit_ids) OR existing.id = ANY(v_saved_ids))
        AND (existing.item_type, existing.track_id, existing.song_title, existing.note,
             existing.section, existing.performance_style, existing.performance_styles, existing.costume_note)
          IS NOT DISTINCT FROM (v_fields.item_type, v_fields.track_id, v_fields.song_title, v_fields.note,
             v_fields.section, v_fields.performance_style, v_fields.performance_styles, v_fields.costume_note)
        AND v_members = COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object('member_id', member.member_id, 'is_center', member.is_center)
            ORDER BY member.sort_order, member.id
          )
          FROM public.orbit_setlist_item_members AS member
          WHERE member.setlist_item_id = existing.id
        ), '[]'::jsonb)
        AND v_formation_rows = COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'row_number', formation.row_number, 'member_count', formation.member_count,
              'member_ids', ARRAY(
                SELECT member.member_id
                FROM public.orbit_setlist_item_formation_members AS member
                WHERE member.formation_row_id = formation.id ORDER BY member.slot_order
              )
            ) ORDER BY formation.row_number
          )
          FROM public.orbit_setlist_item_formation_rows AS formation
          WHERE formation.setlist_item_id = existing.id
        ), '[]'::jsonb)
      ORDER BY (existing.position = v_position) DESC, existing.position, existing.id
      LIMIT 1;
    END IF;

    IF v_item_id IS NULL THEN
      INSERT INTO public.orbit_setlist_items (
        performance_id, position, item_type, track_id, song_title, note,
        section, performance_style, performance_styles, costume_note
      ) VALUES (
        p_performance_id, v_position, v_fields.item_type, v_fields.track_id, v_fields.song_title, v_fields.note,
        v_fields.section, v_fields.performance_style, v_fields.performance_styles, v_fields.costume_note
      )
      RETURNING id INTO v_item_id;
    ELSE
      UPDATE public.orbit_setlist_items
      SET position = v_position, item_type = v_fields.item_type, track_id = v_fields.track_id,
          song_title = v_fields.song_title, note = v_fields.note, section = v_fields.section,
          performance_style = v_fields.performance_style, performance_styles = v_fields.performance_styles,
          costume_note = v_fields.costume_note
      WHERE id = v_item_id
        AND (position, item_type, track_id, song_title, note, section,
             performance_style, performance_styles, costume_note)
          IS DISTINCT FROM (v_position, v_fields.item_type, v_fields.track_id, v_fields.song_title,
            v_fields.note, v_fields.section, v_fields.performance_style, v_fields.performance_styles,
            v_fields.costume_note);
    END IF;

    DELETE FROM public.orbit_setlist_item_members AS existing
    WHERE existing.setlist_item_id = v_item_id AND NOT EXISTS (
      SELECT FROM jsonb_to_recordset(v_members) AS wanted(member_id uuid)
      WHERE wanted.member_id = existing.member_id
    );

    INSERT INTO public.orbit_setlist_item_members AS existing (setlist_item_id, member_id, is_center, sort_order)
    SELECT v_item_id, (member->>'member_id')::uuid, (member->>'is_center')::boolean, position - 1
    FROM jsonb_array_elements(v_members) WITH ORDINALITY AS wanted(member, position)
    ON CONFLICT (setlist_item_id, member_id) DO UPDATE
      SET is_center = excluded.is_center, sort_order = excluded.sort_order
      WHERE (existing.is_center, existing.sort_order) IS DISTINCT FROM (excluded.is_center, excluded.sort_order);

    DELETE FROM public.orbit_setlist_item_formation_rows AS existing
    WHERE existing.setlist_item_id = v_item_id AND NOT EXISTS (
      SELECT FROM jsonb_to_recordset(v_formation_rows) AS wanted(row_number int)
      WHERE wanted.row_number = existing.row_number
    );

    FOR v_formation_row IN
      SELECT * FROM jsonb_to_recordset(v_formation_rows) AS wanted(row_number int, member_count int, member_ids uuid[])
    LOOP
      IF EXISTS (
        SELECT FROM unnest(v_formation_row.member_ids) AS wanted(member_id)
        GROUP BY wanted.member_id HAVING count(*) > 1
      ) THEN
        RAISE unique_violation USING MESSAGE = 'duplicate setlist formation member';
      END IF;

      INSERT INTO public.orbit_setlist_item_formation_rows AS existing (setlist_item_id, row_number, member_count)
      VALUES (v_item_id, v_formation_row.row_number, v_formation_row.member_count)
      ON CONFLICT (setlist_item_id, row_number) DO UPDATE SET member_count = excluded.member_count
        WHERE existing.member_count IS DISTINCT FROM excluded.member_count
      RETURNING id INTO v_formation_row_id;

      IF NOT FOUND THEN
        SELECT id INTO v_formation_row_id FROM public.orbit_setlist_item_formation_rows
        WHERE setlist_item_id = v_item_id AND row_number = v_formation_row.row_number;
      END IF;

      DELETE FROM public.orbit_setlist_item_formation_members
      WHERE formation_row_id = v_formation_row_id AND NOT (member_id = ANY(v_formation_row.member_ids));

      UPDATE public.orbit_setlist_item_formation_members AS existing
      SET slot_order = wanted.position - 1
      FROM unnest(v_formation_row.member_ids) WITH ORDINALITY AS wanted(member_id, position)
      WHERE existing.formation_row_id = v_formation_row_id
        AND existing.member_id = wanted.member_id AND existing.slot_order <> wanted.position - 1;

      INSERT INTO public.orbit_setlist_item_formation_members (formation_row_id, member_id, slot_order)
      SELECT v_formation_row_id, wanted.member_id, wanted.position - 1
      FROM unnest(v_formation_row.member_ids) WITH ORDINALITY AS wanted(member_id, position)
      WHERE NOT EXISTS (
        SELECT FROM public.orbit_setlist_item_formation_members AS existing
        WHERE existing.formation_row_id = v_formation_row_id AND existing.member_id = wanted.member_id
      );
    END LOOP;

    v_saved_ids := array_append(v_saved_ids, v_item_id);
    v_position := v_position + 1;
  END LOOP;

  DELETE FROM public.orbit_setlist_items
  WHERE performance_id = p_performance_id AND NOT (id = ANY(v_saved_ids));
END;
$$;
