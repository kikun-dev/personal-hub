BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(12);

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49530000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_groups (id, name_ja)
VALUES ('49530000-0000-0000-0000-000000000030', '差分保存テスト用グループ');
INSERT INTO public.orbit_members (id, name_ja, name_kana)
VALUES
  ('49530000-0000-0000-0000-000000000040', '差分保存テスト用メンバー一', 'テストイチ'),
  ('49530000-0000-0000-0000-000000000041', '差分保存テスト用メンバー二', 'テストニ');
INSERT INTO public.orbit_lives (id, name, live_type)
VALUES
  ('49530000-0000-0000-0000-000000000010', '差分保存テスト用ライブ', 'single'),
  ('49530000-0000-0000-0000-000000000011', '別ライブ', 'single');
INSERT INTO public.orbit_live_performances (id, live_id)
VALUES
  ('49530000-0000-0000-0000-000000000020', '49530000-0000-0000-0000-000000000010'),
  ('49530000-0000-0000-0000-000000000021', '49530000-0000-0000-0000-000000000011');
INSERT INTO public.orbit_setlist_items (id, performance_id, position, item_type)
VALUES ('49530000-0000-0000-0000-000000000022', '49530000-0000-0000-0000-000000000021', 0, 'mc');

CREATE TEMP TABLE test_payloads (
  name text PRIMARY KEY,
  payload jsonb NOT NULL
);

INSERT INTO test_payloads (name, payload) VALUES
('live', '{
  "name":"差分保存テスト用ライブ","live_type":"single",
  "performer_group_ids":["49530000-0000-0000-0000-000000000030"],
  "performer_member_ids":["49530000-0000-0000-0000-000000000040","49530000-0000-0000-0000-000000000041"],
  "performances":[{"id":"49530000-0000-0000-0000-000000000020","absences":[
    {"member_id":"49530000-0000-0000-0000-000000000041","note":"当初の休演メモ"}
  ]}]
}'),
('setlist', '{"items":[
  {"item_type":"song","song_title":"登録前の曲","performance_style":"full",
   "members":[{"member_id":"49530000-0000-0000-0000-000000000040","is_center":true},
              {"member_id":"49530000-0000-0000-0000-000000000041"}],
   "formation_rows":[{"row_number":1,"member_ids":["49530000-0000-0000-0000-000000000040",
                                                 "49530000-0000-0000-0000-000000000041"]}]},
  {"item_type":"mc","note":"案内"}
]}');

SELECT public.upsert_orbit_live('49530000-0000-0000-0000-000000000010', payload)
FROM test_payloads WHERE name = 'live';
SELECT public.replace_performance_setlist('49530000-0000-0000-0000-000000000020', payload)
FROM test_payloads WHERE name = 'setlist';

CREATE TEMP TABLE pre_edit_ids AS
SELECT 'group'::text AS relation, id FROM public.orbit_live_performer_groups
WHERE live_id = '49530000-0000-0000-0000-000000000010'
UNION ALL SELECT 'performer', id FROM public.orbit_live_performer_members
WHERE live_id = '49530000-0000-0000-0000-000000000010'
UNION ALL SELECT 'absence', id FROM public.orbit_live_performance_absences
WHERE performance_id = '49530000-0000-0000-0000-000000000020'
UNION ALL SELECT item_type, id FROM public.orbit_setlist_items
WHERE performance_id = '49530000-0000-0000-0000-000000000020'
UNION ALL SELECT 'setlist performer', performer.id FROM public.orbit_setlist_item_members AS performer
JOIN public.orbit_setlist_items AS item ON item.id = performer.setlist_item_id
WHERE item.performance_id = '49530000-0000-0000-0000-000000000020'
UNION ALL SELECT 'formation row', formation.id FROM public.orbit_setlist_item_formation_rows AS formation
JOIN public.orbit_setlist_items AS item ON item.id = formation.setlist_item_id
WHERE item.performance_id = '49530000-0000-0000-0000-000000000020'
UNION ALL SELECT 'formation member', member.id FROM public.orbit_setlist_item_formation_members AS member
JOIN public.orbit_setlist_item_formation_rows AS formation ON formation.id = member.formation_row_id
JOIN public.orbit_setlist_items AS item ON item.id = formation.setlist_item_id
WHERE item.performance_id = '49530000-0000-0000-0000-000000000020';

SET LOCAL request.jwt.claims = '{"sub":"49530000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

SELECT public.upsert_orbit_live('49530000-0000-0000-0000-000000000010', payload)
FROM test_payloads WHERE name = 'live';
SELECT public.replace_performance_setlist('49530000-0000-0000-0000-000000000020', payload)
FROM test_payloads WHERE name = 'setlist';

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE actor_id = auth.uid()),
  0::bigint,
  'unchanged live and legacy setlist requests do not rewrite audited rows'
);

SELECT is(
  (SELECT updated_by FROM public.orbit_lives WHERE id = '49530000-0000-0000-0000-000000000010'),
  '49530000-0000-0000-0000-000000000001'::uuid,
  'unchanged requests do not stamp the live'
);

SELECT public.upsert_orbit_live(
  '49530000-0000-0000-0000-000000000010',
  jsonb_set(payload, '{performances,0,absences,0,note}', '"変更後の休演メモ"')
) FROM test_payloads WHERE name = 'live';

SELECT is(
  (SELECT ARRAY[id, created_by, updated_by] FROM public.orbit_live_performance_absences
   WHERE performance_id = '49530000-0000-0000-0000-000000000020'),
  ARRAY[(SELECT id FROM pre_edit_ids WHERE relation = 'absence'),
        '49530000-0000-0000-0000-000000000001'::uuid, auth.uid()],
  'changing an absence preserves its ID and creator'
);

SELECT is(
  (SELECT ARRAY[performance.updated_by, live.updated_by]
   FROM public.orbit_live_performances AS performance JOIN public.orbit_lives AS live ON live.id = performance.live_id
   WHERE performance.id = '49530000-0000-0000-0000-000000000020'),
  ARRAY[auth.uid(), auth.uid()],
  'changing an absence stamps both the performance and the live'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE actor_id = auth.uid() AND table_name <> 'orbit_live_performance_absences'),
  0::bigint,
  'changing an absence leaves the performer links and the parents’ log entries untouched'
);

SET LOCAL request.jwt.claims = '{"sub":"49530000-0000-0000-0000-000000000003","app_metadata":{"role":"admin"}}';

SELECT public.replace_performance_setlist('49530000-0000-0000-0000-000000000020', jsonb_build_object(
  'items', jsonb_build_array(
    (payload->'items'->1) || jsonb_build_object('id', (SELECT id FROM pre_edit_ids WHERE relation = 'mc')),
    jsonb_set(payload->'items'->0, '{formation_rows,0,member_ids}',
      '["49530000-0000-0000-0000-000000000041","49530000-0000-0000-0000-000000000040"]'
    ) || jsonb_build_object('id', (SELECT id FROM pre_edit_ids WHERE relation = 'song'))
  )
)) FROM test_payloads WHERE name = 'setlist';

SELECT is(
  (SELECT array_agg(id ORDER BY position) FROM public.orbit_setlist_items
   WHERE performance_id = '49530000-0000-0000-0000-000000000020'),
  ARRAY[(SELECT id FROM pre_edit_ids WHERE relation = 'mc'),
        (SELECT id FROM pre_edit_ids WHERE relation = 'song')],
  'explicit IDs follow their items across a reorder'
);

SELECT is(
  (SELECT array_agg(id ORDER BY id) FROM public.orbit_setlist_item_formation_members
   WHERE formation_row_id = (SELECT id FROM pre_edit_ids WHERE relation = 'formation row')),
  (SELECT array_agg(id ORDER BY id) FROM pre_edit_ids WHERE relation = 'formation member'),
  'switching occupied slots keeps the formation member identities'
);

SELECT is(
  (SELECT member_id FROM public.orbit_setlist_item_formation_members
   WHERE formation_row_id = (SELECT id FROM pre_edit_ids WHERE relation = 'formation row') AND slot_order = 0),
  '49530000-0000-0000-0000-000000000041'::uuid,
  'switching occupied slots persists the new order'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_setlist_item_formation_members
   WHERE formation_row_id = (SELECT id FROM pre_edit_ids WHERE relation = 'formation row')
     AND created_by = '49530000-0000-0000-0000-000000000001' AND updated_by = auth.uid()),
  2::bigint,
  'switching occupied slots retains their creators and records the editor'
);

SELECT throws_ok(
  $$SELECT public.replace_performance_setlist(
      '49530000-0000-0000-0000-000000000020',
      '{"items":[{"id":"49530000-0000-0000-0000-000000000022","item_type":"mc"}]}'
    )$$,
  'P0001',
  'orbit_setlist_item not found: 49530000-0000-0000-0000-000000000022',
  'an ID from another performance cannot be used'
);

SELECT throws_ok(
  $$SELECT public.upsert_orbit_live('49530000-0000-0000-0000-000000000010',
      jsonb_set((SELECT payload FROM test_payloads WHERE name = 'live'), '{performer_group_ids}',
        '["49530000-0000-0000-0000-000000000030","49530000-0000-0000-0000-000000000030"]'))$$,
  '23505', 'duplicate live performer',
  'repeated existing performer groups still cause a unique violation'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_setlist_items
   WHERE performance_id = '49530000-0000-0000-0000-000000000020'
     AND created_by = '49530000-0000-0000-0000-000000000001'),
  2::bigint,
  'failed saves leave both original setlist items intact'
);

SELECT * FROM finish();
ROLLBACK;
