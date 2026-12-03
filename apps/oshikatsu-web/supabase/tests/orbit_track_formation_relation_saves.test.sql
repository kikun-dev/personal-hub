BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(14);

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49571000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_groups (id, name_ja)
VALUES ('49571000-0000-0000-0000-000000000010', '楽曲フォーメーション差分保存グループ');
INSERT INTO public.orbit_members (id, name_ja, name_kana)
VALUES
  ('49571000-0000-0000-0000-000000000011', 'テスト一', 'テストイチ'),
  ('49571000-0000-0000-0000-000000000012', 'テスト二', 'テストニ'),
  ('49571000-0000-0000-0000-000000000013', 'テスト三', 'テストサン');
INSERT INTO public.orbit_releases (id, group_id, title, release_type)
VALUES (
  '49571000-0000-0000-0000-000000000020', '49571000-0000-0000-0000-000000000010',
  '楽曲フォーメーション差分保存リリース', 'digital_single'
);
INSERT INTO public.orbit_tracks (id, group_id, title)
VALUES (
  '49571000-0000-0000-0000-000000000030', '49571000-0000-0000-0000-000000000010',
  '楽曲フォーメーション差分保存'
);

CREATE FUNCTION pg_temp.save_formation(formation_rows jsonb) RETURNS void
LANGUAGE sql
AS $$
  SELECT public.update_track_with_relations_v2(
    p_track_id => '49571000-0000-0000-0000-000000000030',
    p_title => '楽曲フォーメーション差分保存',
    p_group_id => '49571000-0000-0000-0000-000000000010',
    p_label => NULL,
    p_generation => NULL,
    p_release_links => '[{"releaseId":"49571000-0000-0000-0000-000000000020","trackNumber":1}]',
    p_credits => '[]',
    p_track_member_ids => '["49571000-0000-0000-0000-000000000011","49571000-0000-0000-0000-000000000012","49571000-0000-0000-0000-000000000013"]',
    p_center_member_ids => '["49571000-0000-0000-0000-000000000011"]',
    p_formation_rows => formation_rows,
    p_mv => NULL,
    p_videos => '[]',
    p_costumes => '[]'
  );
$$;

CREATE TEMP TABLE track_formation_payloads (name text PRIMARY KEY, rows jsonb NOT NULL);
INSERT INTO track_formation_payloads VALUES
  ('initial', '[
    {"memberCount":2,"memberIds":["49571000-0000-0000-0000-000000000011","49571000-0000-0000-0000-000000000012"]},
    {"rowNumber":2,"memberCount":1,"memberIds":["49571000-0000-0000-0000-000000000013"]}
  ]'),
  ('swap', '[
    {"memberCount":2,"memberIds":["49571000-0000-0000-0000-000000000012","49571000-0000-0000-0000-000000000011"]},
    {"rowNumber":2,"memberCount":1,"memberIds":["49571000-0000-0000-0000-000000000013"]}
  ]'),
  ('move to first row', '[
    {"memberCount":3,"memberIds":["49571000-0000-0000-0000-000000000012","49571000-0000-0000-0000-000000000011","49571000-0000-0000-0000-000000000013"]}
  ]'),
  ('missing member', '[{"memberCount":2,"memberIds":["49571000-0000-0000-0000-000000000011","49571000-0000-0000-0000-000000000012"]}]'),
  ('misplaced center', '[
    {"memberCount":2,"memberIds":["49571000-0000-0000-0000-000000000012","49571000-0000-0000-0000-000000000013"]},
    {"rowNumber":2,"memberCount":1,"memberIds":["49571000-0000-0000-0000-000000000011"]}
  ]'),
  ('duplicate row', '[
    {"rowNumber":1,"memberCount":2,"memberIds":["49571000-0000-0000-0000-000000000011","49571000-0000-0000-0000-000000000012"]},
    {"rowNumber":1,"memberCount":1,"memberIds":["49571000-0000-0000-0000-000000000013"]}
  ]'),
  ('duplicate member', '[{"memberCount":4,"memberIds":["49571000-0000-0000-0000-000000000011","49571000-0000-0000-0000-000000000012","49571000-0000-0000-0000-000000000013","49571000-0000-0000-0000-000000000011"]}]');

SELECT pg_temp.save_formation(rows) FROM track_formation_payloads WHERE name = 'initial';

CREATE TEMP VIEW track_formation_assignments AS
SELECT formation.id AS formation_id, formation.created_by AS formation_creator,
       row.id AS row_id, row.created_by AS row_creator, row.row_number, row.member_count,
       slot.id, slot.member_id, slot.slot_order, slot.created_by
FROM public.orbit_track_formations AS formation
JOIN public.orbit_track_formation_rows AS row ON row.formation_id = formation.id
JOIN public.orbit_track_formation_members AS slot ON slot.formation_row_id = row.id
WHERE formation.track_id = '49571000-0000-0000-0000-000000000030';

CREATE TEMP TABLE original_track_formation AS SELECT * FROM track_formation_assignments;

SET LOCAL request.jwt.claims = '{"sub":"49571000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

SELECT pg_temp.save_formation(rows) FROM track_formation_payloads WHERE name = 'initial';

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE actor_id = auth.uid()
   AND table_name IN ('orbit_track_formations', 'orbit_track_formation_rows', 'orbit_track_formation_members')),
  0::bigint,
  'unchanged requests do not rewrite formation rows'
);
SELECT is(
  (SELECT updated_by FROM public.orbit_tracks WHERE id = '49571000-0000-0000-0000-000000000030'),
  '49571000-0000-0000-0000-000000000001'::uuid,
  'unchanged formation requests do not stamp the track'
);

SELECT pg_temp.save_formation(rows) FROM track_formation_payloads WHERE name = 'swap';

SELECT results_eq(
  $$SELECT formation_id, formation_creator, row_id, row_creator, id, member_id, created_by
    FROM track_formation_assignments ORDER BY id$$,
  $$SELECT formation_id, formation_creator, row_id, row_creator, id, member_id, created_by
    FROM original_track_formation ORDER BY id$$,
  'a swap preserves formation, row and slot IDs and creators'
);
SELECT results_eq(
  $$SELECT member_id FROM track_formation_assignments WHERE row_number = 1 ORDER BY slot_order$$,
  $$VALUES ('49571000-0000-0000-0000-000000000012'::uuid),
           ('49571000-0000-0000-0000-000000000011'::uuid)$$,
  'a swap updates both occupied slots'
);
SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE actor_id = auth.uid() AND table_name = 'orbit_track_formation_members'
    AND operation = 'UPDATE' AND changed_fields = ARRAY['slot_order']),
  2::bigint,
  'a swap records only the two position changes'
);
SELECT is(
  (SELECT updated_by FROM public.orbit_tracks WHERE id = '49571000-0000-0000-0000-000000000030'),
  auth.uid(),
  'a slot-only change stamps the track'
);

SELECT throws_ok($$SELECT pg_temp.save_formation(rows) FROM track_formation_payloads WHERE name = 'missing member'$$,
  '23514', 'formation members must exactly match track members: 49571000-0000-0000-0000-000000000030',
  'rejects a formation that omits a participant');
SELECT throws_ok($$SELECT pg_temp.save_formation(rows) FROM track_formation_payloads WHERE name = 'misplaced center'$$,
  '23514', 'track centers must be in the first formation row: 49571000-0000-0000-0000-000000000030',
  'rejects a center outside the first row');
SELECT throws_ok($$SELECT pg_temp.save_formation(rows) FROM track_formation_payloads WHERE name = 'duplicate row'$$,
  '23505', 'duplicate track formation row',
  'rejects duplicate formation row numbers');
SELECT throws_ok($$SELECT pg_temp.save_formation(rows) FROM track_formation_payloads WHERE name = 'duplicate member'$$,
  '23505', 'duplicate track formation member',
  'rejects duplicate members in the same row');
SELECT is(
  (SELECT count(*) FROM track_formation_assignments AS current
   JOIN original_track_formation AS original ON original.id = current.id),
  3::bigint,
  'invalid saves roll back formation and slot changes'
);

SELECT pg_temp.save_formation(rows) FROM track_formation_payloads WHERE name = 'move to first row';

SELECT results_eq(
  $$SELECT formation_id, row_id, id FROM track_formation_assignments
    WHERE member_id IN ('49571000-0000-0000-0000-000000000011', '49571000-0000-0000-0000-000000000012')
    ORDER BY member_id$$,
  $$SELECT formation_id, row_id, id FROM original_track_formation WHERE row_number = 1 ORDER BY member_id$$,
  'changing row count preserves the surviving formation, row and both existing placements'
);
SELECT is(
  (SELECT created_by FROM track_formation_assignments WHERE member_id = '49571000-0000-0000-0000-000000000013'),
  auth.uid(),
  'moving a member to a new row records a newly created placement'
);

SELECT pg_temp.save_formation('[]');

SELECT is(
  (SELECT count(*) FROM public.orbit_track_formations WHERE track_id = '49571000-0000-0000-0000-000000000030'),
  0::bigint,
  'clearing a formation removes the obsolete parent'
);

SELECT * FROM finish();
ROLLBACK;
