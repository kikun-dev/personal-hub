-- ============================================================
-- 075: editor に親単位の保存 RPC を開放する (#496)
-- ============================================================
-- 従来の差分保存実装を非公開スキーマへ移し、呼び出し口だけを公開する。
-- 専用ロールで実行するため、関係の解除に必要な子 DELETE が直接 API に公開されない。

GRANT CREATE ON SCHEMA public TO orbit_content_writer;

ALTER FUNCTION public.upsert_orbit_event(uuid, jsonb) SET SCHEMA orbit_editor_private;
REVOKE EXECUTE ON FUNCTION orbit_editor_private.upsert_orbit_event(uuid, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.upsert_orbit_event(uuid, jsonb)
  TO orbit_content_writer;

CREATE FUNCTION public.upsert_orbit_event(
  p_id UUID,
  p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  RETURN orbit_editor_private.upsert_orbit_event(p_id, p_payload);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.upsert_orbit_event(uuid, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.upsert_orbit_event(uuid, jsonb) TO authenticated;
ALTER FUNCTION public.upsert_orbit_event(uuid, jsonb) OWNER TO orbit_content_writer;

ALTER FUNCTION public.update_member_with_relations(uuid, text, text, text, date, text, text, text, text, text, numeric, text, text, text, text, text, text, text, text, jsonb, jsonb) SET SCHEMA orbit_editor_private;
REVOKE EXECUTE ON FUNCTION orbit_editor_private.update_member_with_relations(uuid, text, text, text, date, text, text, text, text, text, numeric, text, text, text, text, text, text, text, text, jsonb, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.update_member_with_relations(uuid, text, text, text, date, text, text, text, text, text, numeric, text, text, text, text, text, text, text, text, jsonb, jsonb)
  TO orbit_content_writer;

CREATE FUNCTION public.update_member_with_relations(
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
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  PERFORM orbit_editor_private.update_member_with_relations(
    p_member_id, p_name_ja, p_name_kana, p_name_en,
    p_date_of_birth, p_zodiac, p_blood_type, p_call_name,
    p_penlight_color_1, p_penlight_color_2, p_height_cm, p_hometown,
    p_memo, p_image_url, p_blog_url, p_blog_hashtag,
    p_talk_app_name, p_talk_app_url, p_talk_app_hashtag, p_groups,
    p_sns
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.update_member_with_relations(uuid, text, text, text, date, text, text, text, text, text, numeric, text, text, text, text, text, text, text, text, jsonb, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.update_member_with_relations(uuid, text, text, text, date, text, text, text, text, text, numeric, text, text, text, text, text, text, text, text, jsonb, jsonb) TO authenticated;
ALTER FUNCTION public.update_member_with_relations(uuid, text, text, text, date, text, text, text, text, text, numeric, text, text, text, text, text, text, text, text, jsonb, jsonb) OWNER TO orbit_content_writer;

ALTER FUNCTION public.upsert_orbit_live(uuid, jsonb) SET SCHEMA orbit_editor_private;
REVOKE EXECUTE ON FUNCTION orbit_editor_private.upsert_orbit_live(uuid, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.upsert_orbit_live(uuid, jsonb)
  TO orbit_content_writer;

CREATE FUNCTION public.upsert_orbit_live(
  p_id UUID,
  p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  RETURN orbit_editor_private.upsert_orbit_live(p_id, p_payload);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.upsert_orbit_live(uuid, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.upsert_orbit_live(uuid, jsonb) TO authenticated;
ALTER FUNCTION public.upsert_orbit_live(uuid, jsonb) OWNER TO orbit_content_writer;

ALTER FUNCTION public.replace_performance_setlist(uuid, jsonb) SET SCHEMA orbit_editor_private;
REVOKE EXECUTE ON FUNCTION orbit_editor_private.replace_performance_setlist(uuid, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.replace_performance_setlist(uuid, jsonb)
  TO orbit_content_writer;

CREATE FUNCTION public.replace_performance_setlist(
  p_performance_id uuid,
  p_payload jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  PERFORM orbit_editor_private.replace_performance_setlist(p_performance_id, p_payload);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.replace_performance_setlist(uuid, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.replace_performance_setlist(uuid, jsonb) TO authenticated;
ALTER FUNCTION public.replace_performance_setlist(uuid, jsonb) OWNER TO orbit_content_writer;

ALTER FUNCTION public.upsert_orbit_spot(uuid, jsonb) SET SCHEMA orbit_editor_private;
REVOKE EXECUTE ON FUNCTION orbit_editor_private.upsert_orbit_spot(uuid, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.upsert_orbit_spot(uuid, jsonb)
  TO orbit_content_writer;

CREATE FUNCTION public.upsert_orbit_spot(
  p_id UUID,
  p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  RETURN orbit_editor_private.upsert_orbit_spot(p_id, p_payload);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.upsert_orbit_spot(uuid, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.upsert_orbit_spot(uuid, jsonb) TO authenticated;
ALTER FUNCTION public.upsert_orbit_spot(uuid, jsonb) OWNER TO orbit_content_writer;

ALTER FUNCTION public.save_orbit_release(uuid, text, uuid, text, int, date, text, text, jsonb, uuid[], jsonb, jsonb) SET SCHEMA orbit_editor_private;
REVOKE EXECUTE ON FUNCTION orbit_editor_private.save_orbit_release(uuid, text, uuid, text, int, date, text, text, jsonb, uuid[], jsonb, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.save_orbit_release(uuid, text, uuid, text, int, date, text, text, jsonb, uuid[], jsonb, jsonb)
  TO orbit_content_writer;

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
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  RETURN orbit_editor_private.save_orbit_release(
    p_release_id, p_title, p_group_id, p_release_type,
    p_numbering, p_release_date, p_artwork_path, p_artwork_person_name,
    p_bonus_videos, p_member_ids, p_track_links, p_positions
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.save_orbit_release(uuid, text, uuid, text, int, date, text, text, jsonb, uuid[], jsonb, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.save_orbit_release(uuid, text, uuid, text, int, date, text, text, jsonb, uuid[], jsonb, jsonb) TO authenticated;
ALTER FUNCTION public.save_orbit_release(uuid, text, uuid, text, int, date, text, text, jsonb, uuid[], jsonb, jsonb) OWNER TO orbit_content_writer;

ALTER FUNCTION public.update_track_with_relations_v2(uuid, text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb) SET SCHEMA orbit_editor_private;
REVOKE EXECUTE ON FUNCTION orbit_editor_private.update_track_with_relations_v2(uuid, text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.update_track_with_relations_v2(uuid, text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb)
  TO orbit_content_writer;

CREATE FUNCTION public.update_track_with_relations_v2(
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
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  PERFORM orbit_editor_private.update_track_with_relations_v2(
    p_track_id, p_title, p_group_id, p_label,
    p_generation, p_release_links, p_credits, p_track_member_ids,
    p_center_member_ids, p_formation_rows, p_mv, p_videos,
    p_costumes
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.update_track_with_relations_v2(uuid, text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.update_track_with_relations_v2(uuid, text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb) TO authenticated;
ALTER FUNCTION public.update_track_with_relations_v2(uuid, text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb) OWNER TO orbit_content_writer;

ALTER FUNCTION public.create_track_with_relations_v2(text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb) SET SCHEMA orbit_editor_private;
REVOKE EXECUTE ON FUNCTION orbit_editor_private.create_track_with_relations_v2(text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION orbit_editor_private.create_track_with_relations_v2(text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb)
  TO orbit_content_writer;

CREATE FUNCTION public.create_track_with_relations_v2(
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
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  RETURN orbit_editor_private.create_track_with_relations_v2(
    p_title, p_group_id, p_label, p_generation,
    p_release_links, p_credits, p_track_member_ids, p_center_member_ids,
    p_formation_rows, p_mv, p_videos, p_costumes
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.create_track_with_relations_v2(text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.create_track_with_relations_v2(text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb) TO authenticated;
ALTER FUNCTION public.create_track_with_relations_v2(text, uuid, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb) OWNER TO orbit_content_writer;

-- 作成と子の登録を同一トランザクションにまとめる。
CREATE FUNCTION public.create_orbit_member(p_payload jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  fields public.orbit_members%ROWTYPE;
  member_id uuid;
BEGIN
  PERFORM orbit_editor_private.assert_content_writer();
  fields := jsonb_populate_record(NULL::public.orbit_members, p_payload);

  INSERT INTO public.orbit_members (
    name_ja, name_kana, name_en, date_of_birth, zodiac, blood_type, call_name,
    penlight_color_1, penlight_color_2, height_cm, hometown, memo, image_url, blog_url,
    blog_hashtag, talk_app_name, talk_app_url, talk_app_hashtag
  ) VALUES (
    fields.name_ja, fields.name_kana, fields.name_en, fields.date_of_birth, fields.zodiac,
    fields.blood_type, fields.call_name, fields.penlight_color_1, fields.penlight_color_2,
    fields.height_cm, fields.hometown, fields.memo, fields.image_url, fields.blog_url,
    fields.blog_hashtag, fields.talk_app_name, fields.talk_app_url, fields.talk_app_hashtag
  )
  RETURNING id INTO member_id;

  PERFORM orbit_editor_private.update_member_with_relations(
    member_id, fields.name_ja, fields.name_kana, fields.name_en, fields.date_of_birth,
    fields.zodiac, fields.blood_type, fields.call_name, fields.penlight_color_1, fields.penlight_color_2,
    fields.height_cm, fields.hometown, fields.memo, fields.image_url, fields.blog_url,
    fields.blog_hashtag, fields.talk_app_name, fields.talk_app_url, fields.talk_app_hashtag,
    p_payload->'groups', p_payload->'sns'
  );
  RETURN member_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.create_orbit_member(jsonb) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.create_orbit_member(jsonb) TO authenticated;
ALTER FUNCTION public.create_orbit_member(jsonb) OWNER TO orbit_content_writer;

REVOKE CREATE ON SCHEMA public FROM orbit_content_writer;
