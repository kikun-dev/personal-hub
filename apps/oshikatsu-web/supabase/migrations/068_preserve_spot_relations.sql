-- ============================================================
-- 068: スポットの関連行を差分保存して作成者を維持する (#495)
-- ============================================================
-- 既存フォームから渡す子行の UUID は対象スポットに属する場合だけ受け付ける。
-- UUID を持たない旧形式は、内容が一致する既存行だけを再利用する。
-- 059 の RPC シグネチャと出典 FK の選択規則を維持する。

CREATE OR REPLACE FUNCTION public.upsert_orbit_spot(
  p_id UUID,
  p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_spot_id UUID;
  v_spot public.orbit_spots%ROWTYPE;
  v_appearances JSONB := COALESCE(p_payload->'appearances', '[]'::jsonb);
  v_photos JSONB := COALESCE(p_payload->'photos', '[]'::jsonb);
  v_requested_appearance_ids UUID[];
  v_requested_photo_ids UUID[];
  v_saved_appearance_ids UUID[] := '{}';
  v_saved_photo_ids UUID[] := '{}';
  v_appearance JSONB;
  v_appearance_row public.orbit_spot_appearances%ROWTYPE;
  v_subtype_name TEXT;
  v_member_ids UUID[];
  v_photo JSONB;
  v_photo_sort INT;
  v_matched_count BIGINT;
  v_photo_row public.orbit_spot_photos%ROWTYPE;
BEGIN
  v_spot.name := p_payload->>'name';
  v_spot.description := NULLIF(p_payload->>'description', '');
  v_spot.latitude := (p_payload->>'latitude')::double precision;
  v_spot.longitude := (p_payload->>'longitude')::double precision;
  v_spot.address := NULLIF(p_payload->>'address', '');
  v_spot.prefecture := NULLIF(p_payload->>'prefecture', '');
  v_spot.google_place_id := NULLIF(p_payload->>'google_place_id', '');
  v_spot.google_maps_url := NULLIF(p_payload->>'google_maps_url', '');

  IF p_id IS NULL THEN
    INSERT INTO public.orbit_spots (
      name, description, latitude, longitude, address,
      prefecture, google_place_id, google_maps_url
    ) VALUES (
      v_spot.name, v_spot.description, v_spot.latitude, v_spot.longitude, v_spot.address,
      v_spot.prefecture, v_spot.google_place_id, v_spot.google_maps_url
    )
    RETURNING id INTO v_spot_id;
  ELSE
    SELECT id INTO v_spot_id FROM public.orbit_spots WHERE id = p_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'orbit_spot not found: %', p_id USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.orbit_spots AS current
    SET name = v_spot.name,
        description = v_spot.description,
        latitude = v_spot.latitude,
        longitude = v_spot.longitude,
        address = v_spot.address,
        prefecture = v_spot.prefecture,
        google_place_id = v_spot.google_place_id,
        google_maps_url = v_spot.google_maps_url
    WHERE current.id = v_spot_id
      AND ROW(current.name, current.description, current.latitude, current.longitude, current.address,
              current.prefecture, current.google_place_id, current.google_maps_url)
        IS DISTINCT FROM
          ROW(v_spot.name, v_spot.description, v_spot.latitude, v_spot.longitude, v_spot.address,
              v_spot.prefecture, v_spot.google_place_id, v_spot.google_maps_url);
  END IF;

  SELECT ARRAY(SELECT (item->>'id')::uuid FROM jsonb_array_elements(v_appearances) AS item
               WHERE NULLIF(item->>'id', '') IS NOT NULL)
    INTO v_requested_appearance_ids;
  SELECT ARRAY(SELECT (item->>'id')::uuid FROM jsonb_array_elements(v_photos) AS item
               WHERE NULLIF(item->>'id', '') IS NOT NULL)
    INTO v_requested_photo_ids;

  PERFORM 1 FROM public.orbit_spot_appearances
  WHERE spot_id = v_spot_id AND id = ANY(v_requested_appearance_ids)
  ORDER BY id FOR NO KEY UPDATE;
  GET DIAGNOSTICS v_matched_count = ROW_COUNT;
  IF v_matched_count <> cardinality(v_requested_appearance_ids) THEN
    RAISE EXCEPTION 'invalid or duplicate orbit_spot_appearance id' USING ERRCODE = '22023';
  END IF;

  PERFORM 1 FROM public.orbit_spot_photos
  WHERE spot_id = v_spot_id AND id = ANY(v_requested_photo_ids)
  ORDER BY id FOR NO KEY UPDATE;
  GET DIAGNOSTICS v_matched_count = ROW_COUNT;
  IF v_matched_count <> cardinality(v_requested_photo_ids) THEN
    RAISE EXCEPTION 'invalid or duplicate orbit_spot_photo id' USING ERRCODE = '22023';
  END IF;

  FOR v_appearance IN SELECT * FROM jsonb_array_elements(v_appearances)
  LOOP
    v_appearance_row.id := NULLIF(v_appearance->>'id', '')::uuid;
    v_appearance_row.source_type := v_appearance->>'source_type';
    v_appearance_row.group_id := NULLIF(v_appearance->>'group_id', '')::uuid;
    v_appearance_row.subtype_id := NULL;
    v_appearance_row.track_id := CASE WHEN v_appearance_row.source_type = 'mv'
      THEN NULLIF(v_appearance->>'track_id', '')::uuid END;
    v_appearance_row.video_id := CASE WHEN v_appearance_row.source_type = 'video'
      THEN NULLIF(v_appearance->>'video_id', '')::uuid END;
    v_appearance_row.event_id := CASE WHEN v_appearance_row.source_type = 'event'
      THEN NULLIF(v_appearance->>'event_id', '')::uuid END;
    v_appearance_row.live_id := CASE WHEN v_appearance_row.source_type = 'live'
      THEN NULLIF(v_appearance->>'live_id', '')::uuid END;
    v_appearance_row.note := NULLIF(v_appearance->>'note', '');
    v_appearance_row.link_url := NULLIF(v_appearance->>'link_url', '');

    v_subtype_name := NULLIF(BTRIM(COALESCE(v_appearance->>'subtype_name', '')), '');
    IF v_subtype_name IS NOT NULL THEN
      INSERT INTO public.orbit_spot_source_subtypes (source_type, name)
      VALUES (v_appearance_row.source_type, v_subtype_name)
      ON CONFLICT (source_type, name) DO UPDATE SET name = EXCLUDED.name
      RETURNING id INTO v_appearance_row.subtype_id;
    END IF;

    SELECT ARRAY(
      SELECT value::uuid
      FROM jsonb_array_elements_text(COALESCE(v_appearance->'member_ids', '[]'::jsonb))
      WHERE value <> ''
      ORDER BY value::uuid
    ) INTO v_member_ids;

    IF (SELECT count(DISTINCT member_id) FROM unnest(v_member_ids) AS member_id)
        <> cardinality(v_member_ids) THEN
      RAISE EXCEPTION 'duplicate orbit_spot_appearance member' USING ERRCODE = '23505';
    END IF;

    IF NOT (v_appearance ? 'id') THEN
      SELECT current.id INTO v_appearance_row.id
      FROM public.orbit_spot_appearances AS current
      WHERE current.spot_id = v_spot_id
        AND current.id <> ALL(v_requested_appearance_ids)
        AND current.id <> ALL(v_saved_appearance_ids)
        AND ROW(current.source_type, current.group_id, current.subtype_id,
                current.track_id, current.video_id, current.event_id, current.live_id,
                current.note, current.link_url)
          IS NOT DISTINCT FROM
            ROW(v_appearance_row.source_type, v_appearance_row.group_id, v_appearance_row.subtype_id,
                v_appearance_row.track_id, v_appearance_row.video_id, v_appearance_row.event_id,
                v_appearance_row.live_id, v_appearance_row.note, v_appearance_row.link_url)
        AND ARRAY(SELECT member_id FROM public.orbit_spot_appearance_members
                  WHERE appearance_id = current.id ORDER BY member_id) = v_member_ids
      ORDER BY current.created_at, current.id
      LIMIT 1 FOR NO KEY UPDATE;
    END IF;

    IF v_appearance_row.id IS NULL THEN
      INSERT INTO public.orbit_spot_appearances (
        spot_id, source_type, group_id, subtype_id,
        track_id, video_id, event_id, live_id, note, link_url
      ) VALUES (
        v_spot_id, v_appearance_row.source_type, v_appearance_row.group_id, v_appearance_row.subtype_id,
        v_appearance_row.track_id, v_appearance_row.video_id, v_appearance_row.event_id,
        v_appearance_row.live_id, v_appearance_row.note, v_appearance_row.link_url
      )
      RETURNING id INTO v_appearance_row.id;
    ELSE
      UPDATE public.orbit_spot_appearances AS current
      SET source_type = v_appearance_row.source_type,
          group_id = v_appearance_row.group_id,
          subtype_id = v_appearance_row.subtype_id,
          track_id = v_appearance_row.track_id,
          video_id = v_appearance_row.video_id,
          event_id = v_appearance_row.event_id,
          live_id = v_appearance_row.live_id,
          note = v_appearance_row.note,
          link_url = v_appearance_row.link_url
      WHERE current.id = v_appearance_row.id
        AND current.spot_id = v_spot_id
        AND ROW(current.source_type, current.group_id, current.subtype_id,
                current.track_id, current.video_id, current.event_id, current.live_id,
                current.note, current.link_url)
          IS DISTINCT FROM
            ROW(v_appearance_row.source_type, v_appearance_row.group_id, v_appearance_row.subtype_id,
                v_appearance_row.track_id, v_appearance_row.video_id, v_appearance_row.event_id,
                v_appearance_row.live_id, v_appearance_row.note, v_appearance_row.link_url);
    END IF;

    DELETE FROM public.orbit_spot_appearance_members
    WHERE appearance_id = v_appearance_row.id AND member_id <> ALL(v_member_ids);

    INSERT INTO public.orbit_spot_appearance_members (appearance_id, member_id)
    SELECT v_appearance_row.id, requested.member_id
    FROM unnest(v_member_ids) AS requested(member_id)
    WHERE NOT EXISTS (
      SELECT 1 FROM public.orbit_spot_appearance_members AS current
      WHERE current.appearance_id = v_appearance_row.id AND current.member_id = requested.member_id
    );

    v_saved_appearance_ids := array_append(v_saved_appearance_ids, v_appearance_row.id);
  END LOOP;

  DELETE FROM public.orbit_spot_appearances
  WHERE spot_id = v_spot_id AND id <> ALL(v_saved_appearance_ids);

  FOR v_photo, v_photo_sort IN
    SELECT item, position - 1 FROM jsonb_array_elements(v_photos) WITH ORDINALITY AS photo(item, position)
  LOOP
    v_photo_row.id := NULLIF(v_photo->>'id', '')::uuid;
    v_photo_row.image_path := v_photo->>'image_path';
    v_photo_row.caption := NULLIF(v_photo->>'caption', '');

    IF NOT (v_photo ? 'id') THEN
      SELECT current.id INTO v_photo_row.id
      FROM public.orbit_spot_photos AS current
      WHERE current.spot_id = v_spot_id
        AND current.id <> ALL(v_requested_photo_ids)
        AND current.id <> ALL(v_saved_photo_ids)
        AND current.image_path = v_photo_row.image_path
        AND current.caption IS NOT DISTINCT FROM v_photo_row.caption
      ORDER BY current.sort_order, current.id
      LIMIT 1 FOR NO KEY UPDATE;
    END IF;

    IF v_photo_row.id IS NULL THEN
      INSERT INTO public.orbit_spot_photos (spot_id, image_path, caption, sort_order)
      VALUES (v_spot_id, v_photo_row.image_path, v_photo_row.caption, v_photo_sort)
      RETURNING id INTO v_photo_row.id;
    ELSE
      UPDATE public.orbit_spot_photos AS current
      SET image_path = v_photo_row.image_path,
          caption = v_photo_row.caption,
          sort_order = v_photo_sort
      WHERE current.id = v_photo_row.id
        AND current.spot_id = v_spot_id
        AND ROW(current.image_path, current.caption, current.sort_order)
          IS DISTINCT FROM ROW(v_photo_row.image_path, v_photo_row.caption, v_photo_sort);
    END IF;

    v_saved_photo_ids := array_append(v_saved_photo_ids, v_photo_row.id);
  END LOOP;

  DELETE FROM public.orbit_spot_photos
  WHERE spot_id = v_spot_id AND id <> ALL(v_saved_photo_ids);

  RETURN v_spot_id;
END;
$$;
