-- ============================================================
-- 071: リリースの関連行と選抜ポジションを差分保存する (#495)
-- ============================================================

CREATE OR REPLACE FUNCTION public.update_release_with_relations(
  p_release_id UUID,
  p_title TEXT,
  p_group_id UUID,
  p_release_type TEXT,
  p_numbering INT,
  p_release_date DATE,
  p_artwork_path TEXT,
  p_artwork_person_name TEXT,
  p_bonus_videos JSONB,
  p_member_ids UUID[],
  p_track_links JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_artwork_person_name TEXT;
  v_artwork_person_id UUID;
  v_explicit_video_ids UUID[];
  v_saved_video_ids UUID[] := ARRAY[]::UUID[];
  v_video RECORD;
  v_video_id UUID;
  v_track_links JSONB;
BEGIN
  -- リリース・楽曲両方から収録曲を保存する。親行の更新より先にロックする。
  PERFORM pg_advisory_xact_lock(hashtextextended('public.orbit_release_tracks', 0));

  v_artwork_person_name := NULLIF(BTRIM(COALESCE(p_artwork_person_name, '')), '');
  v_artwork_person_id := NULL;

  IF v_artwork_person_name IS NOT NULL THEN
    INSERT INTO public.orbit_people (display_name)
    VALUES (v_artwork_person_name)
    ON CONFLICT (display_name) DO NOTHING;

    SELECT id
    INTO v_artwork_person_id
    FROM public.orbit_people
    WHERE display_name = v_artwork_person_name;
  END IF;

  UPDATE public.orbit_releases
  SET
    title = p_title,
    group_id = p_group_id,
    release_type = p_release_type,
    numbering = p_numbering,
    release_date = p_release_date,
    artwork_path = p_artwork_path,
    artwork_person_id = v_artwork_person_id
  WHERE id = p_release_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'release not found: %', p_release_id USING ERRCODE = 'P0002';
  END IF;

  v_explicit_video_ids := ARRAY(
    SELECT (item->>'id')::UUID
    FROM jsonb_array_elements(COALESCE(p_bonus_videos, '[]'::JSONB)) AS items(item)
    WHERE item->>'id' IS NOT NULL
  );
  IF EXISTS (
    SELECT FROM unnest(v_explicit_video_ids) AS wanted(id)
    GROUP BY wanted.id HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate release bonus video id' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT FROM unnest(v_explicit_video_ids) AS wanted(id)
    WHERE NOT EXISTS (
      SELECT FROM public.orbit_release_bonus_videos AS existing
      WHERE existing.id = wanted.id AND existing.release_id = p_release_id
    )
  ) THEN
    RAISE EXCEPTION 'release bonus video not found' USING ERRCODE = 'P0002';
  END IF;

  FOR v_video IN
    SELECT
      item ? 'id' AS has_id,
      (item->>'id')::UUID AS id,
      NULLIF(BTRIM(item->>'edition'), '') AS edition,
      NULLIF(BTRIM(item->>'title'), '') AS title,
      NULLIF(BTRIM(item->>'description'), '') AS description,
      (ord - 1)::INT AS sort_order
    FROM jsonb_array_elements(COALESCE(p_bonus_videos, '[]'::JSONB)) WITH ORDINALITY AS bonus(item, ord)
    WHERE NULLIF(BTRIM(item->>'edition'), '') IS NOT NULL
      AND NULLIF(BTRIM(item->>'title'), '') IS NOT NULL
    ORDER BY ord
  LOOP
    v_video_id := v_video.id;
    IF NOT v_video.has_id THEN
      -- 旧 payload は内容が同じ未使用行を再利用する。新 UI の明示的な null は新規。
      SELECT existing.id INTO v_video_id
      FROM public.orbit_release_bonus_videos AS existing
      WHERE existing.release_id = p_release_id
        AND NOT (existing.id = ANY(v_explicit_video_ids) OR existing.id = ANY(v_saved_video_ids))
        AND (existing.edition, existing.title, existing.description)
          IS NOT DISTINCT FROM (v_video.edition, v_video.title, v_video.description)
      ORDER BY (existing.sort_order = v_video.sort_order) DESC, existing.sort_order, existing.id
      LIMIT 1;
    END IF;

    IF v_video_id IS NULL THEN
      INSERT INTO public.orbit_release_bonus_videos (release_id, edition, title, description, sort_order)
      VALUES (p_release_id, v_video.edition, v_video.title, v_video.description, v_video.sort_order)
      RETURNING id INTO v_video_id;
    ELSE
      UPDATE public.orbit_release_bonus_videos AS existing
      SET edition = v_video.edition, title = v_video.title,
          description = v_video.description, sort_order = v_video.sort_order
      WHERE existing.release_id = p_release_id AND existing.id = v_video_id
        AND (existing.edition, existing.title, existing.description, existing.sort_order)
          IS DISTINCT FROM (v_video.edition, v_video.title, v_video.description, v_video.sort_order);
    END IF;
    v_saved_video_ids := array_append(v_saved_video_ids, v_video_id);
  END LOOP;

  DELETE FROM public.orbit_release_bonus_videos
  WHERE release_id = p_release_id AND NOT (id = ANY(v_saved_video_ids));

  DELETE FROM public.orbit_release_members AS existing
  WHERE existing.release_id = p_release_id AND NOT EXISTS (
    SELECT FROM unnest(COALESCE(p_member_ids, ARRAY[]::UUID[])) AS wanted(member_id)
    WHERE wanted.member_id = existing.member_id
  );

  INSERT INTO public.orbit_release_members (release_id, member_id)
  SELECT p_release_id, member_id
  FROM (
    SELECT DISTINCT unnest(COALESCE(p_member_ids, ARRAY[]::UUID[])) AS member_id
  ) AS wanted
  WHERE NOT EXISTS (
    SELECT FROM public.orbit_release_members AS existing
    WHERE existing.release_id = p_release_id AND existing.member_id = wanted.member_id
  );

  SELECT COALESCE(jsonb_agg(to_jsonb(link)), '[]'::JSONB) INTO v_track_links
  FROM (
    SELECT (item->>'trackId')::UUID AS track_id, (item->>'trackNumber')::INT AS track_number
    FROM jsonb_array_elements(COALESCE(p_track_links, '[]'::JSONB)) AS links(item)
  ) AS link
  WHERE link.track_id IS NOT NULL AND link.track_number IS NOT NULL;

  IF EXISTS (
    SELECT FROM jsonb_to_recordset(v_track_links) AS wanted(track_id UUID)
    GROUP BY wanted.track_id HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate key value violates unique constraint "idx_orbit_release_tracks_unique_release_track"'
      USING ERRCODE = '23505';
  END IF;

  IF EXISTS (
    SELECT FROM jsonb_to_recordset(v_track_links) AS wanted(track_number INT)
    GROUP BY wanted.track_number HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate key value violates unique constraint "idx_orbit_release_tracks_unique_release_track_number"'
      USING ERRCODE = '23505';
  END IF;

  DELETE FROM public.orbit_release_tracks AS existing
  WHERE existing.release_id = p_release_id AND NOT EXISTS (
    SELECT FROM jsonb_to_recordset(v_track_links) AS wanted(track_id UUID)
    WHERE wanted.track_id = existing.track_id
  );

  -- 曲順の一意性は文末に確認されるため、既存リンク同士を一文で入れ替えられる。
  UPDATE public.orbit_release_tracks AS existing
  SET track_number = wanted.track_number
  FROM jsonb_to_recordset(v_track_links) AS wanted(track_id UUID, track_number INT)
  WHERE existing.release_id = p_release_id AND existing.track_id = wanted.track_id
    AND existing.track_number IS DISTINCT FROM wanted.track_number;

  INSERT INTO public.orbit_release_tracks (release_id, track_id, track_number)
  SELECT p_release_id, wanted.track_id, wanted.track_number
  FROM jsonb_to_recordset(v_track_links) AS wanted(track_id UUID, track_number INT)
  WHERE NOT EXISTS (
    SELECT FROM public.orbit_release_tracks AS existing
    WHERE existing.release_id = p_release_id AND existing.track_id = wanted.track_id
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.set_release_member_positions(
  p_release_id UUID,
  p_positions JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_release_type TEXT;
  v_positions JSONB;
BEGIN
  SELECT release_type INTO v_release_type
  FROM public.orbit_releases WHERE id = p_release_id FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  -- 既存の保存条件を維持し、シングルの参加メンバーの有効フラグだけを保持する。
  SELECT COALESCE(jsonb_agg(to_jsonb(position)), '[]'::JSONB) INTO v_positions
  FROM (
    SELECT
      NULLIF(item->>'memberId', '')::UUID AS member_id,
      COALESCE((item->>'isFrontSpecial')::BOOLEAN, false) AS is_front_special,
      COALESCE((item->>'isHiatus')::BOOLEAN, false) AS is_hiatus
    FROM jsonb_array_elements(COALESCE(p_positions, '[]'::JSONB)) AS positions(item)
  ) AS position
  JOIN public.orbit_release_members AS member
    ON member.release_id = p_release_id AND member.member_id = position.member_id
  WHERE v_release_type = 'single' AND (position.is_front_special OR position.is_hiatus);

  IF EXISTS (
    SELECT FROM jsonb_to_recordset(v_positions) AS wanted(member_id UUID)
    GROUP BY wanted.member_id HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate key value violates unique constraint "idx_orbit_release_member_positions_unique"'
      USING ERRCODE = '23505';
  END IF;

  DELETE FROM public.orbit_release_member_positions AS existing
  WHERE existing.release_id = p_release_id AND NOT EXISTS (
    SELECT FROM jsonb_to_recordset(v_positions) AS wanted(member_id UUID)
    WHERE wanted.member_id = existing.member_id
  );

  INSERT INTO public.orbit_release_member_positions AS existing (
    release_id, member_id, is_front_special, is_hiatus
  )
  SELECT p_release_id, wanted.member_id, wanted.is_front_special, wanted.is_hiatus
  FROM jsonb_to_recordset(v_positions) AS wanted(member_id UUID, is_front_special BOOLEAN, is_hiatus BOOLEAN)
  ON CONFLICT (release_id, member_id) DO UPDATE
    SET is_front_special = excluded.is_front_special, is_hiatus = excluded.is_hiatus
    WHERE (existing.is_front_special, existing.is_hiatus)
      IS DISTINCT FROM (excluded.is_front_special, excluded.is_hiatus);
END;
$$;

-- 本体と選抜ポジションをまとめて保存し、監査ログも途中で確定させない。
CREATE FUNCTION public.save_orbit_release(
  p_release_id uuid,
  p_title text,
  p_group_id uuid,
  p_release_type text,
  p_numbering int,
  p_release_date date,
  p_artwork_path text,
  p_artwork_person_name text,
  p_bonus_videos jsonb,
  p_member_ids uuid[],
  p_track_links jsonb,
  p_positions jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_release_id uuid := p_release_id;
BEGIN
  IF v_release_id IS NULL THEN
    v_release_id := public.create_release_with_relations(
      p_title, p_group_id, p_release_type, p_numbering, p_release_date, p_artwork_path,
      p_artwork_person_name, p_bonus_videos, p_member_ids, p_track_links
    );
  ELSE
    PERFORM public.update_release_with_relations(
      v_release_id, p_title, p_group_id, p_release_type, p_numbering, p_release_date, p_artwork_path,
      p_artwork_person_name, p_bonus_videos, p_member_ids, p_track_links
    );
  END IF;

  PERFORM public.set_release_member_positions(v_release_id, p_positions);
  RETURN v_release_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.save_orbit_release(uuid, text, uuid, text, int, date, text, text, jsonb, uuid[], jsonb, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.save_orbit_release(uuid, text, uuid, text, int, date, text, text, jsonb, uuid[], jsonb, jsonb)
  TO authenticated;
