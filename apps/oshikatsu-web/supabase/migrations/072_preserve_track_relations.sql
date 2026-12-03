-- ============================================================
-- 072: 楽曲の関連行を差分保存する (#495)
-- ============================================================
-- RPC の引数と検証を維持しつつ、継続する関連行の ID・作成者を保持する。

CREATE OR REPLACE FUNCTION public.update_track_with_relations(
  p_track_id UUID,
  p_title TEXT,
  p_release_links JSONB,
  p_credits JSONB,
  p_track_member_ids JSONB,
  p_center_member_ids JSONB,
  p_formation_rows JSONB,
  p_mv JSONB,
  p_costumes JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_formation_id UUID;
  v_director_person_id UUID;
  v_mv_url TEXT;
  v_mv_director_name TEXT;
  v_mv_location TEXT;
  v_mv_published_on DATE;
  v_mv_memo TEXT;
  v_center_count INT;
  v_formation_rows jsonb;
  v_formation_row record;
  v_formation_row_id uuid;
  v_desired_credits jsonb;
  v_requested_costume_ids uuid[];
  v_saved_costume_ids uuid[] := ARRAY[]::uuid[];
  v_costume record;
  v_costume_id uuid;
BEGIN
  -- 曲順リンクはリリース側からも更新するため、共通ロックを親行より先に取得する。
  PERFORM pg_advisory_xact_lock(hashtextextended('public.orbit_release_tracks', 0));

  UPDATE public.orbit_tracks
  SET
    title = p_title
  WHERE id = p_track_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'track not found: %', p_track_id USING ERRCODE = 'P0002';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(COALESCE(p_release_links, '[]'::jsonb)) AS link("releaseId" uuid)
    GROUP BY link."releaseId"
    HAVING count(*) > 1
  ) THEN
    RAISE unique_violation USING
      MESSAGE = 'duplicate track release link',
      CONSTRAINT = 'idx_orbit_release_tracks_unique_release_track';
  END IF;

  DELETE FROM public.orbit_release_tracks AS current
  WHERE current.track_id = p_track_id
    AND NOT EXISTS (
      SELECT 1
      FROM jsonb_to_recordset(COALESCE(p_release_links, '[]'::jsonb)) AS link("releaseId" uuid)
      WHERE link."releaseId" = current.release_id
    );

  INSERT INTO public.orbit_release_tracks AS current (track_id, release_id, track_number)
  SELECT p_track_id, link."releaseId", link."trackNumber"
  FROM jsonb_to_recordset(COALESCE(p_release_links, '[]'::jsonb)) AS link("releaseId" uuid, "trackNumber" int)
  ON CONFLICT (release_id, track_id) DO UPDATE SET track_number = excluded.track_number
    WHERE current.track_number IS DISTINCT FROM excluded.track_number;

  IF NOT EXISTS (
    SELECT 1
    FROM public.orbit_release_tracks
    WHERE track_id = p_track_id
  ) THEN
    RAISE EXCEPTION 'track must have at least one release link: %', p_track_id USING ERRCODE = '23514';
  END IF;

  INSERT INTO public.orbit_people (display_name)
  SELECT DISTINCT credit.person_name
  FROM (
    SELECT NULLIF(BTRIM(item->>'personName'), '') AS person_name
    FROM jsonb_array_elements(COALESCE(p_credits, '[]'::jsonb)) AS credits(item)
  ) AS credit
  WHERE credit.person_name IS NOT NULL
  ON CONFLICT (display_name) DO NOTHING;

  SELECT COALESCE(jsonb_agg(credit), '[]'::jsonb)
  INTO v_desired_credits
  FROM (
    SELECT
      item->>'role' AS credit_role,
      people.id AS person_id,
      COALESCE((item->>'sortOrder')::int, (ord - 1)::int) AS sort_order
    FROM jsonb_array_elements(COALESCE(p_credits, '[]'::jsonb)) WITH ORDINALITY AS credits(item, ord)
    JOIN public.orbit_people AS people ON people.display_name = NULLIF(BTRIM(item->>'personName'), '')
  ) AS credit;

  IF EXISTS (
    SELECT FROM jsonb_to_recordset(v_desired_credits) AS desired(credit_role text, person_id uuid)
    WHERE desired.credit_role IS NOT NULL
    GROUP BY desired.credit_role, desired.person_id
    HAVING count(*) > 1
  ) THEN
    RAISE unique_violation USING
      MESSAGE = 'duplicate key value violates unique constraint "idx_orbit_track_credits_unique"',
      CONSTRAINT = 'idx_orbit_track_credits_unique';
  END IF;

  DELETE FROM public.orbit_track_credits AS existing
  WHERE existing.track_id = p_track_id
    AND NOT EXISTS (
      SELECT FROM jsonb_to_recordset(v_desired_credits) AS desired(credit_role text, person_id uuid)
      WHERE desired.credit_role = existing.credit_role AND desired.person_id = existing.person_id
    );

  INSERT INTO public.orbit_track_credits AS existing (track_id, credit_role, person_id, sort_order)
  SELECT p_track_id, desired.credit_role, desired.person_id, desired.sort_order
  FROM jsonb_to_recordset(v_desired_credits) AS desired(credit_role text, person_id uuid, sort_order int)
  ON CONFLICT (track_id, credit_role, person_id) DO UPDATE
    SET sort_order = EXCLUDED.sort_order
  WHERE existing.sort_order IS DISTINCT FROM EXCLUDED.sort_order;

  -- ------------------------------------------------------------
  -- 参加メンバーとセンター（正典）
  -- フォーメーションの有無に関わらず保存できる。センターは参加メンバー内の
  -- 最大2人（Wセンター可）に限定する。
  -- ------------------------------------------------------------
  SELECT COUNT(DISTINCT center.value)
  INTO v_center_count
  FROM jsonb_array_elements_text(COALESCE(p_center_member_ids, '[]'::JSONB)) AS center(value);

  IF v_center_count > 2 THEN
    RAISE EXCEPTION 'track centers must be at most 2: %', p_track_id USING ERRCODE = '23514';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(COALESCE(p_center_member_ids, '[]'::JSONB)) AS center(value)
    WHERE NOT EXISTS (
      SELECT 1
      FROM jsonb_array_elements_text(COALESCE(p_track_member_ids, '[]'::JSONB)) AS member(value)
      WHERE (member.value)::UUID = (center.value)::UUID
    )
  ) THEN
    RAISE EXCEPTION 'track centers must be track members: %', p_track_id USING ERRCODE = '23514';
  END IF;

  DELETE FROM public.orbit_track_members AS current
  WHERE current.track_id = p_track_id
    AND NOT EXISTS (
      SELECT 1
      FROM jsonb_array_elements_text(COALESCE(p_track_member_ids, '[]'::jsonb)) AS member(value)
      WHERE member.value::uuid = current.member_id
    );

  INSERT INTO public.orbit_track_members AS current (track_id, member_id, is_center)
  SELECT DISTINCT
    p_track_id,
    member.value::uuid,
    EXISTS (
      SELECT 1
      FROM jsonb_array_elements_text(COALESCE(p_center_member_ids, '[]'::jsonb)) AS center(value)
      WHERE center.value::uuid = member.value::uuid
    )
  FROM jsonb_array_elements_text(COALESCE(p_track_member_ids, '[]'::jsonb)) AS member(value)
  ON CONFLICT (track_id, member_id) DO UPDATE SET is_center = excluded.is_center
    WHERE current.is_center IS DISTINCT FROM excluded.is_center;

  IF jsonb_array_length(COALESCE(p_formation_rows, '[]'::jsonb)) = 0 THEN
    DELETE FROM public.orbit_track_formations
    WHERE track_id = p_track_id;
  ELSE
    -- フォーメーションがある場合、全列のメンバー集合と参加メンバー集合を
    -- 完全一致させる。部分集合は「未配置」と「入力漏れ」を区別できないため
    -- 許可しない（#425 / ADR 0007 2026-07-24改訂）。
    IF EXISTS (
      WITH assigned_members AS (
        SELECT DISTINCT (member.member_id_text)::UUID AS member_id
        FROM jsonb_array_elements(COALESCE(p_formation_rows, '[]'::JSONB)) AS formation_row(item)
        CROSS JOIN LATERAL jsonb_array_elements_text(
          COALESCE(formation_row.item->'memberIds', '[]'::JSONB)
        ) AS member(member_id_text)
      ),
      track_members AS (
        SELECT DISTINCT (value)::UUID AS member_id
        FROM jsonb_array_elements_text(COALESCE(p_track_member_ids, '[]'::JSONB)) AS members(value)
      )
      SELECT 1
      FROM assigned_members
      FULL OUTER JOIN track_members
        ON track_members.member_id = assigned_members.member_id
      WHERE assigned_members.member_id IS NULL
         OR track_members.member_id IS NULL
    ) THEN
      RAISE EXCEPTION 'formation members must exactly match track members: %', p_track_id USING ERRCODE = '23514';
    END IF;

    -- センターはフォーメーションがある場合のみ、1列目に含まれることを必須とする。
    IF EXISTS (
      SELECT 1
      FROM jsonb_array_elements_text(COALESCE(p_center_member_ids, '[]'::JSONB)) AS center(value)
      WHERE NOT EXISTS (
        SELECT 1
        FROM jsonb_array_elements(COALESCE(p_formation_rows, '[]'::JSONB)) WITH ORDINALITY AS formation_row(item, ord)
        CROSS JOIN LATERAL jsonb_array_elements_text(
          COALESCE(formation_row.item->'memberIds', '[]'::JSONB)
        ) AS member(member_id_text)
        WHERE COALESCE((formation_row.item->>'rowNumber')::INT, formation_row.ord::INT) = 1
          AND (member.member_id_text)::UUID = (center.value)::UUID
      )
    ) THEN
      RAISE EXCEPTION 'track centers must be in the first formation row: %', p_track_id USING ERRCODE = '23514';
    END IF;

    SELECT jsonb_agg(jsonb_build_object(
      'row_number', COALESCE((item->>'rowNumber')::int, position::int),
      'member_count', COALESCE((item->>'memberCount')::int, 0),
      'member_ids', ARRAY(
        SELECT member_id::uuid
        FROM jsonb_array_elements_text(COALESCE(item->'memberIds', '[]'::jsonb))
          WITH ORDINALITY AS input(member_id, slot)
        ORDER BY slot
      )
    )) INTO v_formation_rows
    FROM jsonb_array_elements(p_formation_rows) WITH ORDINALITY AS input(item, position);

    IF EXISTS (
      SELECT FROM jsonb_to_recordset(v_formation_rows) AS wanted(row_number int)
      GROUP BY wanted.row_number HAVING count(*) > 1
    ) THEN
      RAISE unique_violation USING MESSAGE = 'duplicate track formation row';
    END IF;

    INSERT INTO public.orbit_track_formations AS existing (track_id, column_count)
    VALUES (p_track_id, jsonb_array_length(v_formation_rows))
    ON CONFLICT (track_id) DO UPDATE SET column_count = excluded.column_count
      WHERE existing.column_count IS DISTINCT FROM excluded.column_count
    RETURNING id INTO v_formation_id;

    IF NOT FOUND THEN
      SELECT id INTO v_formation_id FROM public.orbit_track_formations
      WHERE track_id = p_track_id;
    END IF;

    DELETE FROM public.orbit_track_formation_rows AS existing
    WHERE existing.formation_id = v_formation_id AND NOT EXISTS (
      SELECT FROM jsonb_to_recordset(v_formation_rows) AS wanted(row_number int)
      WHERE wanted.row_number = existing.row_number
    );

    FOR v_formation_row IN
      SELECT * FROM jsonb_to_recordset(v_formation_rows) AS wanted(row_number int, member_count int, member_ids uuid[])
      ORDER BY row_number
    LOOP
      IF EXISTS (
        SELECT FROM unnest(v_formation_row.member_ids) AS wanted(member_id)
        WHERE wanted.member_id IS NOT NULL
        GROUP BY wanted.member_id HAVING count(*) > 1
      ) THEN
        RAISE unique_violation USING MESSAGE = 'duplicate track formation member';
      END IF;

      INSERT INTO public.orbit_track_formation_rows AS existing (formation_id, row_number, member_count)
      VALUES (v_formation_id, v_formation_row.row_number, v_formation_row.member_count)
      ON CONFLICT (formation_id, row_number) DO UPDATE SET member_count = excluded.member_count
        WHERE existing.member_count IS DISTINCT FROM excluded.member_count
      RETURNING id INTO v_formation_row_id;

      IF NOT FOUND THEN
        SELECT id INTO v_formation_row_id FROM public.orbit_track_formation_rows
        WHERE formation_id = v_formation_id AND row_number = v_formation_row.row_number;
      END IF;

      DELETE FROM public.orbit_track_formation_members AS existing
      WHERE existing.formation_row_id = v_formation_row_id AND NOT EXISTS (
        SELECT FROM unnest(v_formation_row.member_ids) AS wanted(member_id)
        WHERE wanted.member_id = existing.member_id
      );

      UPDATE public.orbit_track_formation_members AS existing
      SET slot_order = wanted.position - 1
      FROM unnest(v_formation_row.member_ids) WITH ORDINALITY AS wanted(member_id, position)
      WHERE existing.formation_row_id = v_formation_row_id
        AND existing.member_id = wanted.member_id
        AND existing.slot_order IS DISTINCT FROM wanted.position - 1;

      INSERT INTO public.orbit_track_formation_members (formation_row_id, member_id, slot_order)
      SELECT v_formation_row_id, wanted.member_id, wanted.position - 1
      FROM unnest(v_formation_row.member_ids) WITH ORDINALITY AS wanted(member_id, position)
      WHERE NOT EXISTS (
        SELECT FROM public.orbit_track_formation_members AS existing
        WHERE existing.formation_row_id = v_formation_row_id AND existing.member_id = wanted.member_id
      );
    END LOOP;
  END IF;

  v_mv_url := NULL;
  v_mv_director_name := NULL;
  v_mv_location := NULL;
  v_mv_published_on := NULL;
  v_mv_memo := NULL;

  IF p_mv IS NOT NULL THEN
    v_mv_url := NULLIF(BTRIM(COALESCE(p_mv->>'url', '')), '');
    v_mv_director_name := NULLIF(BTRIM(COALESCE(p_mv->>'directorName', '')), '');
    v_mv_location := NULLIF(BTRIM(COALESCE(p_mv->>'location', '')), '');
    v_mv_memo := NULLIF(BTRIM(COALESCE(p_mv->>'memo', '')), '');

    IF NULLIF(BTRIM(COALESCE(p_mv->>'publishedOn', '')), '') IS NOT NULL THEN
      v_mv_published_on := (p_mv->>'publishedOn')::DATE;
    END IF;
  END IF;

  IF v_mv_url IS NULL
    AND v_mv_director_name IS NULL
    AND v_mv_location IS NULL
    AND v_mv_published_on IS NULL
    AND v_mv_memo IS NULL
  THEN
    DELETE FROM public.orbit_track_mvs
    WHERE track_id = p_track_id;
  ELSE
    IF v_mv_director_name IS NOT NULL THEN
      INSERT INTO public.orbit_people (display_name)
      VALUES (v_mv_director_name)
      ON CONFLICT (display_name) DO NOTHING;

      SELECT id
      INTO v_director_person_id
      FROM public.orbit_people
      WHERE display_name = v_mv_director_name;
    ELSE
      v_director_person_id := NULL;
    END IF;

    INSERT INTO public.orbit_track_mvs AS existing (
      track_id,
      mv_url,
      director_person_id,
      location,
      published_on,
      memo
    )
    VALUES (
      p_track_id,
      COALESCE(v_mv_url, ''),
      v_director_person_id,
      v_mv_location,
      v_mv_published_on,
      v_mv_memo
    )
    ON CONFLICT (track_id) DO UPDATE
    SET
      mv_url = EXCLUDED.mv_url,
      director_person_id = EXCLUDED.director_person_id,
      location = EXCLUDED.location,
      published_on = EXCLUDED.published_on,
      memo = EXCLUDED.memo
    WHERE (existing.mv_url, existing.director_person_id, existing.location, existing.published_on, existing.memo)
      IS DISTINCT FROM (EXCLUDED.mv_url, EXCLUDED.director_person_id, EXCLUDED.location, EXCLUDED.published_on, EXCLUDED.memo);
  END IF;

  -- ID が指定された既存行を先に確保し、旧 payload の内容一致からは除外する。
  v_requested_costume_ids := ARRAY(
    SELECT (item->>'id')::uuid
    FROM jsonb_array_elements(COALESCE(p_costumes, '[]'::jsonb)) AS item
    WHERE item->>'id' IS NOT NULL
  );

  IF EXISTS (
    SELECT FROM unnest(v_requested_costume_ids) AS requested(id)
    GROUP BY requested.id
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate track costume ID' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT FROM unnest(v_requested_costume_ids) AS requested(id)
    WHERE NOT EXISTS (
      SELECT FROM public.orbit_track_costumes AS existing
      WHERE existing.track_id = p_track_id AND existing.id = requested.id
    )
  ) THEN
    RAISE EXCEPTION 'track costume not found' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.orbit_people (display_name)
  SELECT DISTINCT costume.stylist_name
  FROM (
    SELECT NULLIF(BTRIM(item->>'stylistName'), '') AS stylist_name
    FROM jsonb_array_elements(COALESCE(p_costumes, '[]'::jsonb)) AS costumes(item)
  ) AS costume
  WHERE costume.stylist_name IS NOT NULL
  ON CONFLICT (display_name) DO NOTHING;

  FOR v_costume IN
    SELECT
      (item->>'id')::uuid AS id,
      item ? 'id' AS has_id,
      people.id AS stylist_person_id,
      NULLIF(BTRIM(item->>'imagePath'), '') AS image_path,
      NULLIF(BTRIM(item->>'note'), '') AS note,
      (ord - 1)::int AS sort_order
    FROM jsonb_array_elements(COALESCE(p_costumes, '[]'::jsonb)) WITH ORDINALITY AS costumes(item, ord)
    JOIN public.orbit_people AS people ON people.display_name = NULLIF(BTRIM(item->>'stylistName'), '')
    WHERE NULLIF(BTRIM(item->>'imagePath'), '') IS NOT NULL
    ORDER BY ord
  LOOP
    v_costume_id := v_costume.id;

    IF v_costume_id IS NOT NULL THEN
      PERFORM FROM public.orbit_track_costumes AS existing
      WHERE existing.track_id = p_track_id AND existing.id = v_costume_id
      FOR NO KEY UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'track costume not found' USING ERRCODE = 'P0002';
      END IF;
    ELSIF NOT v_costume.has_id THEN
      -- 旧 payload は内容が一致する未使用の行だけ再利用する。明示された null は新規行。
      SELECT existing.id INTO v_costume_id
      FROM public.orbit_track_costumes AS existing
      WHERE existing.track_id = p_track_id
        AND existing.id <> ALL(v_requested_costume_ids)
        AND existing.id <> ALL(v_saved_costume_ids)
        AND (existing.stylist_person_id, existing.image_path, existing.note)
          IS NOT DISTINCT FROM (v_costume.stylist_person_id, v_costume.image_path, v_costume.note)
      ORDER BY (existing.sort_order = v_costume.sort_order) DESC, existing.sort_order, existing.id
      LIMIT 1 FOR NO KEY UPDATE;
    END IF;

    IF v_costume_id IS NULL THEN
      INSERT INTO public.orbit_track_costumes (track_id, stylist_person_id, image_path, note, sort_order)
      VALUES (p_track_id, v_costume.stylist_person_id, v_costume.image_path, v_costume.note, v_costume.sort_order)
      RETURNING id INTO v_costume_id;
    ELSE
      UPDATE public.orbit_track_costumes AS existing
      SET stylist_person_id = v_costume.stylist_person_id,
          image_path = v_costume.image_path,
          note = v_costume.note,
          sort_order = v_costume.sort_order
      WHERE existing.track_id = p_track_id AND existing.id = v_costume_id
        AND (existing.stylist_person_id, existing.image_path, existing.note, existing.sort_order)
          IS DISTINCT FROM (v_costume.stylist_person_id, v_costume.image_path, v_costume.note, v_costume.sort_order);
    END IF;

    v_saved_costume_ids := array_append(v_saved_costume_ids, v_costume_id);
  END LOOP;

  DELETE FROM public.orbit_track_costumes
  WHERE track_id = p_track_id AND id <> ALL(v_saved_costume_ids);

END;
$$;

CREATE OR REPLACE FUNCTION public.update_track_with_relations_v2(
  p_track_id UUID,
  p_title TEXT,
  p_group_id UUID,
  p_label TEXT,
  p_generation TEXT,
  p_release_links JSONB,
  p_credits JSONB,
  p_track_member_ids JSONB,
  p_center_member_ids JSONB,
  p_formation_rows JSONB,
  p_mv JSONB,
  p_videos JSONB,
  p_costumes JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_requested_video_ids uuid[];
  v_desired_videos jsonb;
BEGIN
  -- 曲順リンクはリリース側からも更新するため、共通ロックを親行より先に取得する。
  PERFORM pg_advisory_xact_lock(hashtextextended('public.orbit_release_tracks', 0));

  UPDATE public.orbit_tracks
  SET
    group_id = p_group_id,
    label = p_label,
    generation = p_generation
  WHERE id = p_track_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'track not found: %', p_track_id USING ERRCODE = 'P0002';
  END IF;

  PERFORM public.update_track_with_relations(
    p_track_id,
    p_title,
    p_release_links,
    p_credits,
    p_track_member_ids,
    p_center_member_ids,
    p_formation_rows,
    p_mv,
    p_costumes
  );

  PERFORM FROM public.orbit_track_videos AS existing
  WHERE existing.track_id = p_track_id
  ORDER BY existing.id
  FOR NO KEY UPDATE;

  v_requested_video_ids := ARRAY(
    SELECT (item->>'id')::uuid
    FROM jsonb_array_elements(COALESCE(p_videos, '[]'::jsonb)) AS item
    WHERE item->>'id' IS NOT NULL
  );

  IF EXISTS (
    SELECT FROM unnest(v_requested_video_ids) AS requested(id)
    GROUP BY requested.id
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate track video ID' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT FROM unnest(v_requested_video_ids) AS requested(id)
    WHERE NOT EXISTS (
      SELECT FROM public.orbit_track_videos AS existing
      WHERE existing.track_id = p_track_id AND existing.id = requested.id
    )
  ) THEN
    RAISE EXCEPTION 'track video not found' USING ERRCODE = 'P0002';
  END IF;

  -- 古い payload では (type, URL) が一致する行を再利用する。編集画面から ID が
  -- 渡る場合は URL が変わっても、スポットの参照が指す行をそのまま更新する。
  WITH parsed AS (
    SELECT
      (item->>'id')::uuid AS id,
      item ? 'id' AS has_id,
      NULLIF(BTRIM(item->>'type'), '') AS video_type,
      NULLIF(BTRIM(item->>'url'), '') AS video_url,
      NULLIF(BTRIM(item->>'publishedOn'), '')::date AS published_on,
      NULLIF(BTRIM(item->>'memo'), '') AS memo,
      ord
    FROM jsonb_array_elements(COALESCE(p_videos, '[]'::jsonb)) WITH ORDINALITY AS videos(item, ord)
  ), desired AS (
    SELECT DISTINCT ON (parsed.video_type, parsed.video_url)
      COALESCE(parsed.id, existing.id) AS id,
      parsed.video_type, parsed.video_url, parsed.published_on, parsed.memo
    FROM parsed
    LEFT JOIN public.orbit_track_videos AS existing ON NOT parsed.has_id
      AND existing.track_id = p_track_id
      AND existing.id <> ALL(v_requested_video_ids)
      AND existing.video_type = parsed.video_type AND existing.video_url = parsed.video_url
    WHERE parsed.video_type IS NOT NULL AND parsed.video_url IS NOT NULL
      AND (
        parsed.video_type <> 'dance_practice'
        OR EXISTS (
          SELECT FROM public.orbit_tracks AS tracks
          JOIN public.orbit_groups AS groups ON groups.id = tracks.group_id
          WHERE tracks.id = p_track_id AND groups.name_ja IN ('櫻坂46', '日向坂46')
        )
      )
    ORDER BY parsed.video_type, parsed.video_url, parsed.ord
  )
  SELECT COALESCE(jsonb_agg(desired), '[]'::jsonb)
  INTO v_desired_videos
  FROM desired;

  DELETE FROM public.orbit_track_videos AS existing
  WHERE existing.track_id = p_track_id
    AND NOT EXISTS (
      SELECT FROM jsonb_to_recordset(v_desired_videos) AS desired(id uuid)
      WHERE desired.id = existing.id
    );

  UPDATE public.orbit_track_videos AS existing
  SET video_type = desired.video_type,
      video_url = desired.video_url,
      published_on = desired.published_on,
      memo = desired.memo
  FROM jsonb_to_recordset(v_desired_videos)
    AS desired(id uuid, video_type text, video_url text, published_on date, memo text)
  WHERE existing.track_id = p_track_id AND existing.id = desired.id
    AND (existing.video_type, existing.video_url, existing.published_on, existing.memo)
      IS DISTINCT FROM (desired.video_type, desired.video_url, desired.published_on, desired.memo);

  INSERT INTO public.orbit_track_videos (track_id, video_type, video_url, published_on, memo)
  SELECT p_track_id, desired.video_type, desired.video_url, desired.published_on, desired.memo
  FROM jsonb_to_recordset(v_desired_videos)
    AS desired(id uuid, video_type text, video_url text, published_on date, memo text)
  WHERE desired.id IS NULL;

END;
$$;

CREATE OR REPLACE FUNCTION public.create_track_with_relations_v2(
  p_title TEXT,
  p_group_id UUID,
  p_label TEXT,
  p_generation TEXT,
  p_release_links JSONB,
  p_credits JSONB,
  p_track_member_ids JSONB,
  p_center_member_ids JSONB,
  p_formation_rows JSONB,
  p_mv JSONB,
  p_videos JSONB,
  p_costumes JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_track_id UUID;
BEGIN
  -- 曲順リンクはリリース側からも更新するため、共通ロックを親行より先に取得する。
  PERFORM pg_advisory_xact_lock(hashtextextended('public.orbit_release_tracks', 0));

  INSERT INTO public.orbit_tracks (
    title,
    group_id
  )
  VALUES (
    p_title,
    p_group_id
  )
  RETURNING id INTO v_track_id;

  PERFORM public.update_track_with_relations_v2(
    v_track_id,
    p_title,
    p_group_id,
    p_label,
    p_generation,
    p_release_links,
    p_credits,
    p_track_member_ids,
    p_center_member_ids,
    p_formation_rows,
    p_mv,
    p_videos,
    p_costumes
  );

  RETURN v_track_id;
END;
$$;
