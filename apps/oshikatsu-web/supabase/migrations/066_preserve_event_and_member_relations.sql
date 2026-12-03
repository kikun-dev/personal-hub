-- ============================================================
-- 066: イベントとメンバーの関連行を差分保存する (#495)
-- ============================================================
-- 保存内容が同じ関連行は、行 ID と作成者を維持する。
-- 親の UPDATE から子の差分保存まで既存 RPC 内で実行する。

CREATE OR REPLACE FUNCTION public.upsert_orbit_event(
  p_id UUID,
  p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_event_id UUID;
BEGIN
  IF p_id IS NULL THEN
    INSERT INTO public.orbit_events (
      event_type_id, title, description, is_member_history,
      date, end_date, start_time, venue, url
    )
    VALUES (
      (p_payload->>'event_type_id')::uuid,
      p_payload->>'title',
      COALESCE(p_payload->>'description', ''),
      COALESCE((p_payload->>'is_member_history')::boolean, FALSE),
      (p_payload->>'date')::date,
      NULLIF(p_payload->>'end_date', '')::date,
      NULLIF(p_payload->>'start_time', '')::time,
      NULLIF(p_payload->>'venue', ''),
      NULLIF(p_payload->>'url', '')
    )
    RETURNING id INTO v_event_id;
  ELSE
    v_event_id := p_id;
    UPDATE public.orbit_events
    SET event_type_id = (p_payload->>'event_type_id')::uuid,
        title = p_payload->>'title',
        description = COALESCE(p_payload->>'description', ''),
        is_member_history = COALESCE((p_payload->>'is_member_history')::boolean, FALSE),
        date = (p_payload->>'date')::date,
        end_date = NULLIF(p_payload->>'end_date', '')::date,
        start_time = NULLIF(p_payload->>'start_time', '')::time,
        venue = NULLIF(p_payload->>'venue', ''),
        url = NULLIF(p_payload->>'url', '')
    WHERE id = v_event_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'event not found: %', v_event_id USING ERRCODE = 'P0002';
    END IF;
  END IF;

  WITH input AS (
    SELECT DISTINCT value::uuid AS group_id
    FROM jsonb_array_elements_text(COALESCE(p_payload->'group_ids', '[]'::jsonb)) AS value
  ), removed AS (
    DELETE FROM public.orbit_event_groups AS target
    WHERE target.event_id = v_event_id
      AND NOT EXISTS (SELECT FROM input WHERE input.group_id = target.group_id)
  )
  INSERT INTO public.orbit_event_groups (event_id, group_id)
  SELECT v_event_id, input.group_id
  FROM input
  WHERE NOT EXISTS (
    SELECT FROM public.orbit_event_groups AS existing
    WHERE existing.event_id = v_event_id AND existing.group_id = input.group_id
  );

  WITH input AS (
    SELECT DISTINCT value::uuid AS member_id
    FROM jsonb_array_elements_text(COALESCE(p_payload->'member_ids', '[]'::jsonb)) AS value
  ), removed AS (
    DELETE FROM public.orbit_event_members AS target
    WHERE target.event_id = v_event_id
      AND NOT EXISTS (SELECT FROM input WHERE input.member_id = target.member_id)
  )
  INSERT INTO public.orbit_event_members (event_id, member_id)
  SELECT v_event_id, input.member_id
  FROM input
  WHERE NOT EXISTS (
    SELECT FROM public.orbit_event_members AS existing
    WHERE existing.event_id = v_event_id AND existing.member_id = input.member_id
  );

  RETURN v_event_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_member_with_relations(
  p_member_id UUID,
  p_name_ja TEXT,
  p_name_kana TEXT,
  p_name_en TEXT,
  p_date_of_birth DATE,
  p_zodiac TEXT,
  p_blood_type TEXT,
  p_call_name TEXT,
  p_penlight_color_1 TEXT,
  p_penlight_color_2 TEXT,
  p_height_cm NUMERIC(4,1),
  p_hometown TEXT,
  p_memo TEXT,
  p_image_url TEXT,
  p_blog_url TEXT,
  p_blog_hashtag TEXT,
  p_talk_app_name TEXT,
  p_talk_app_url TEXT,
  p_talk_app_hashtag TEXT,
  p_groups JSONB,
  p_sns JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.orbit_members
  SET
    name_ja = p_name_ja,
    name_kana = p_name_kana,
    name_en = p_name_en,
    date_of_birth = p_date_of_birth,
    zodiac = p_zodiac,
    blood_type = p_blood_type,
    call_name = p_call_name,
    penlight_color_1 = p_penlight_color_1,
    penlight_color_2 = p_penlight_color_2,
    height_cm = p_height_cm,
    hometown = p_hometown,
    memo = p_memo,
    image_url = p_image_url,
    blog_url = p_blog_url,
    blog_hashtag = p_blog_hashtag,
    talk_app_name = p_talk_app_name,
    talk_app_url = p_talk_app_url,
    talk_app_hashtag = p_talk_app_hashtag
  WHERE id = p_member_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'member not found: %', p_member_id USING ERRCODE = 'P0002';
  END IF;

  -- 既存の一意制約と同じように、所属の重複は無変更行でも拒否する。
  IF EXISTS (
    SELECT FROM jsonb_array_elements(COALESCE(p_groups, '[]'::jsonb)) AS item
    GROUP BY (item->>'group_id')::uuid
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate key value violates unique constraint "idx_orbit_member_groups_unique"'
      USING ERRCODE = '23505', CONSTRAINT = 'idx_orbit_member_groups_unique';
  END IF;

  WITH input AS (
    SELECT
      (item->>'group_id')::uuid AS group_id,
      NULLIF(item->>'generation', '') AS generation,
      NULLIF(item->>'joined_at', '')::date AS joined_at,
      NULLIF(item->>'graduated_at', '')::date AS graduated_at
    FROM jsonb_array_elements(COALESCE(p_groups, '[]'::jsonb)) AS item
  ), removed AS (
    DELETE FROM public.orbit_member_groups AS target
    WHERE target.member_id = p_member_id
      AND NOT EXISTS (SELECT FROM input WHERE input.group_id = target.group_id)
  )
  INSERT INTO public.orbit_member_groups AS target (
    member_id, group_id, generation, joined_at, graduated_at
  )
  SELECT p_member_id, group_id, generation, joined_at, graduated_at
  FROM input
  ON CONFLICT (member_id, group_id) DO UPDATE
    SET generation = EXCLUDED.generation,
        joined_at = EXCLUDED.joined_at,
        graduated_at = EXCLUDED.graduated_at
  WHERE (target.generation, target.joined_at, target.graduated_at)
    IS DISTINCT FROM (EXCLUDED.generation, EXCLUDED.joined_at, EXCLUDED.graduated_at);

  -- SNS の ID が指定されていれば、同じメンバーの既存行に一対一で対応づける。
  IF EXISTS (
    SELECT FROM jsonb_array_elements(COALESCE(p_sns, '[]'::jsonb)) AS item
    WHERE item->>'id' IS NOT NULL
    GROUP BY (item->>'id')::uuid
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate member SNS ID' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT FROM jsonb_array_elements(COALESCE(p_sns, '[]'::jsonb)) AS item
    WHERE item->>'id' IS NOT NULL
      AND NOT EXISTS (
        SELECT FROM public.orbit_member_sns AS existing
        WHERE existing.id = (item->>'id')::uuid AND existing.member_id = p_member_id
      )
  ) THEN
    RAISE EXCEPTION 'member SNS not found' USING ERRCODE = 'P0002';
  END IF;

  -- ID を送らない既存クライアントでも、順序を含めて同じ内容の行は維持する。
  -- 同一内容が複数ある場合も、従来どおり件数を保持する。
  WITH input AS (
    SELECT
      ordinal,
      (item->>'id')::uuid AS id,
      item->>'sns_type' AS sns_type,
      item->>'display_name' AS display_name,
      COALESCE(item->>'url', '') AS url,
      NULLIF(item->>'hashtag', '') AS hashtag,
      COALESCE((item->>'sort_order')::int, 0) AS sort_order
    FROM jsonb_array_elements(COALESCE(p_sns, '[]'::jsonb)) WITH ORDINALITY AS entries(item, ordinal)
  ), ranked_input AS (
    SELECT input.*, row_number() OVER (
      PARTITION BY sns_type, display_name, url, hashtag, sort_order ORDER BY ordinal
    ) AS occurrence
    FROM input
    WHERE id IS NULL
  ), ranked_existing AS (
    SELECT id, sns_type, display_name, url, hashtag, sort_order, row_number() OVER (
      PARTITION BY sns_type, display_name, url, hashtag, sort_order ORDER BY id
    ) AS occurrence
    FROM public.orbit_member_sns AS existing
    WHERE member_id = p_member_id
      AND NOT EXISTS (SELECT FROM input WHERE input.id = existing.id)
  ), matched AS (
    SELECT id, ordinal FROM input WHERE id IS NOT NULL
    UNION ALL
    SELECT existing.id, input.ordinal
    FROM ranked_existing AS existing
    JOIN ranked_input AS input ON input.sns_type = existing.sns_type
      AND input.display_name = existing.display_name
      AND input.url = existing.url
      AND input.hashtag IS NOT DISTINCT FROM existing.hashtag
      AND input.sort_order = existing.sort_order
      AND input.occurrence = existing.occurrence
  ), removed AS (
    DELETE FROM public.orbit_member_sns AS target
    WHERE target.member_id = p_member_id
      AND NOT EXISTS (SELECT FROM matched WHERE matched.id = target.id)
  ), updated AS (
    UPDATE public.orbit_member_sns AS target
    SET sns_type = input.sns_type,
        display_name = input.display_name,
        url = input.url,
        hashtag = input.hashtag,
        sort_order = input.sort_order
    FROM matched
    JOIN input USING (ordinal)
    WHERE target.id = matched.id AND target.member_id = p_member_id
      AND (target.sns_type, target.display_name, target.url, target.hashtag, target.sort_order)
        IS DISTINCT FROM (input.sns_type, input.display_name, input.url, input.hashtag, input.sort_order)
  )
  INSERT INTO public.orbit_member_sns (member_id, sns_type, display_name, url, hashtag, sort_order)
  SELECT p_member_id, sns_type, display_name, url, hashtag, sort_order
  FROM input
  WHERE NOT EXISTS (SELECT FROM matched WHERE matched.ordinal = input.ordinal);
END;
$$;
