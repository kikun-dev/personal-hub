BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(15);

CREATE FUNCTION pg_temp.save_event(group_ids jsonb, member_ids jsonb)
RETURNS uuid LANGUAGE sql AS $$
  SELECT public.upsert_orbit_event(
    '49520000-0000-0000-0000-000000000020',
    jsonb_build_object(
      'event_type_id', '49520000-0000-0000-0000-000000000010',
      'title', '差分保存イベント',
      'date', '2030-02-15',
      'group_ids', group_ids,
      'member_ids', member_ids
    )
  );
$$;

CREATE FUNCTION pg_temp.save_member(groups jsonb, sns jsonb)
RETURNS void LANGUAGE sql AS $$
  SELECT public.update_member_with_relations(
    p_member_id => '49520000-0000-0000-0000-000000000013',
    p_name_ja => '差分保存メンバー',
    p_name_kana => 'さぶんほぞん',
    p_name_en => NULL,
    p_date_of_birth => NULL,
    p_zodiac => NULL,
    p_blood_type => NULL,
    p_call_name => NULL,
    p_penlight_color_1 => NULL,
    p_penlight_color_2 => NULL,
    p_height_cm => NULL,
    p_hometown => NULL,
    p_memo => NULL,
    p_image_url => NULL,
    p_blog_url => NULL,
    p_blog_hashtag => NULL,
    p_talk_app_name => NULL,
    p_talk_app_url => NULL,
    p_talk_app_hashtag => NULL,
    p_groups => groups,
    p_sns => sns
  );
$$;

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49520000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_event_types (id, name)
VALUES ('49520000-0000-0000-0000-000000000010', '差分保存テスト');
INSERT INTO public.orbit_groups (id, name_ja)
VALUES ('49520000-0000-0000-0000-000000000011', '差分保存グループ1'),
       ('49520000-0000-0000-0000-000000000012', '差分保存グループ2');
INSERT INTO public.orbit_members (id, name_ja, name_kana)
VALUES ('49520000-0000-0000-0000-000000000013', '差分保存メンバー', 'さぶんほぞん'),
       ('49520000-0000-0000-0000-000000000014', '差分保存別メンバー', 'さぶんべつ');
INSERT INTO public.orbit_events (id, event_type_id, title, date)
VALUES ('49520000-0000-0000-0000-000000000020', '49520000-0000-0000-0000-000000000010', '差分保存イベント', '2030-02-15');

INSERT INTO public.orbit_event_groups (id, event_id, group_id)
VALUES ('49520000-0000-0000-0000-000000000021', '49520000-0000-0000-0000-000000000020', '49520000-0000-0000-0000-000000000011');
INSERT INTO public.orbit_event_members (id, event_id, member_id)
VALUES ('49520000-0000-0000-0000-000000000022', '49520000-0000-0000-0000-000000000020', '49520000-0000-0000-0000-000000000013');
INSERT INTO public.orbit_member_groups (id, member_id, group_id, generation)
VALUES ('49520000-0000-0000-0000-000000000023', '49520000-0000-0000-0000-000000000013', '49520000-0000-0000-0000-000000000011', '1');
INSERT INTO public.orbit_member_sns (id, member_id, sns_type, display_name, url, sort_order)
VALUES ('49520000-0000-0000-0000-000000000024', '49520000-0000-0000-0000-000000000013', 'x', '公式', 'https://example.test/official', 0),
       ('49520000-0000-0000-0000-000000000025', '49520000-0000-0000-0000-000000000013', 'x', '公式', 'https://example.test/official', 1),
       ('49520000-0000-0000-0000-000000000026', '49520000-0000-0000-0000-000000000014', 'x', '別メンバー', 'https://example.test/another', 0);

SET LOCAL request.jwt.claims = '{"sub":"49520000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

SELECT pg_temp.save_event(
  '["49520000-0000-0000-0000-000000000011", "49520000-0000-0000-0000-000000000011"]',
  '["49520000-0000-0000-0000-000000000013"]'
);

SELECT is(
  (SELECT created_by FROM public.orbit_event_groups WHERE id = '49520000-0000-0000-0000-000000000021'),
  '49520000-0000-0000-0000-000000000001'::uuid,
  'saving unchanged event groups preserves ID and creator, ignoring duplicate input'
);
SELECT is(
  (SELECT created_by FROM public.orbit_event_members WHERE id = '49520000-0000-0000-0000-000000000022'),
  '49520000-0000-0000-0000-000000000001'::uuid,
  'saving unchanged event members preserves ID and creator'
);
SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs
    WHERE actor_id = auth.uid()
      AND entity_refs @> '[{"table":"orbit_events","key":{"id":"49520000-0000-0000-0000-000000000020"}}]'),
  0::bigint,
  'an unchanged event save produces no audit records'
);

SELECT pg_temp.save_event(
  '["49520000-0000-0000-0000-000000000011", "49520000-0000-0000-0000-000000000012"]',
  '[]'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_event_members WHERE event_id = '49520000-0000-0000-0000-000000000020'),
  0::bigint,
  'removing an event member deletes the link'
);
SELECT is(
  (SELECT created_by FROM public.orbit_event_groups WHERE event_id = '49520000-0000-0000-0000-000000000020'
    AND group_id = '49520000-0000-0000-0000-000000000012'),
  auth.uid(),
  'only newly selected event groups are inserted under the current actor'
);
SELECT is(
  (SELECT updated_by FROM public.orbit_events WHERE id = '49520000-0000-0000-0000-000000000020'),
  auth.uid(),
  'event relation changes stamp the parent without changing its own business fields'
);

SELECT pg_temp.save_member(
  '[{"group_id":"49520000-0000-0000-0000-000000000011","generation":"1"}]',
  '[
    {"sns_type":"x","display_name":"公式","url":"https://example.test/official","sort_order":0},
    {"sns_type":"x","display_name":"公式","url":"https://example.test/official","sort_order":1}
  ]'
);
SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs
    WHERE actor_id = auth.uid() AND entity_refs @> '[{"table":"orbit_members","key":{"id":"49520000-0000-0000-0000-000000000013"}}]'),
  0::bigint,
  'legacy member save of identical groups and duplicate SNS does not write audit records'
);

SELECT pg_temp.save_member(
  '[{"group_id":"49520000-0000-0000-0000-000000000011","generation":"2"}]',
  '[
    {"id":"49520000-0000-0000-0000-000000000024","sns_type":"x","display_name":"公式を編集","url":"https://example.test/renamed","sort_order":0},
    {"sns_type":"x","display_name":"公式","url":"https://example.test/official","sort_order":1}
  ]'
);
SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_member_groups WHERE id = '49520000-0000-0000-0000-000000000023'
      AND generation = '2' AND created_by = '49520000-0000-0000-0000-000000000001' AND updated_by = auth.uid()
  ),
  'changing member group details preserves the relationship and creator'
);
SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_member_sns WHERE id = '49520000-0000-0000-0000-000000000024'
      AND display_name = '公式を編集' AND created_by = '49520000-0000-0000-0000-000000000001' AND updated_by = auth.uid()
  ),
  'an explicitly identified SNS is updated in place'
);
SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_member_sns WHERE id = '49520000-0000-0000-0000-000000000025'
      AND display_name = '公式' AND updated_by = '49520000-0000-0000-0000-000000000001'
  ),
  'an unchanged legacy SNS retains its identity even when another SNS is edited'
);
SELECT is(
  (SELECT updated_by FROM public.orbit_members WHERE id = '49520000-0000-0000-0000-000000000013'),
  auth.uid(),
  'member relation changes stamp the parent'
);

SELECT throws_ok(
  $$SELECT pg_temp.save_member('[]', '[{"id":"49520000-0000-0000-0000-000000000026"}]')$$,
  'P0002', 'member SNS not found', 'rejects an SNS ID belonging to another member'
);
SELECT is(
  (SELECT generation FROM public.orbit_member_groups WHERE id = '49520000-0000-0000-0000-000000000023'),
  '2', 'rejecting foreign SNS IDs rolls back the earlier group changes'
);
SELECT throws_ok(
  $$SELECT pg_temp.save_member('[]', '[{"id":"49520000-0000-0000-0000-000000000024"},{"id":"49520000-0000-0000-0000-000000000024"}]')$$,
  '22023', 'duplicate member SNS ID', 'rejects repeated explicit SNS IDs'
);
SELECT throws_ok(
  $$SELECT pg_temp.save_member('[{"group_id":"49520000-0000-0000-0000-000000000011","generation":"2"},{"group_id":"49520000-0000-0000-0000-000000000011","generation":"2"}]', '[]')$$,
  '23505', 'duplicate key value violates unique constraint "idx_orbit_member_groups_unique"',
  'retains the duplicate group validation even when both rows match saved data'
);

SELECT * FROM finish();
ROLLBACK;
