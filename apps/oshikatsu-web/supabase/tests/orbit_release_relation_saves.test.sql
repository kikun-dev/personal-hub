BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(20);

CREATE FUNCTION pg_temp.save_release(
  bonus_videos jsonb,
  track_links jsonb DEFAULT '[
    {"trackId":"49540000-0000-4000-8000-000000000021","trackNumber":1},
    {"trackId":"49540000-0000-4000-8000-000000000022","trackNumber":2}
  ]',
  title text DEFAULT '差分保存のリリース'
)
RETURNS void LANGUAGE sql AS $$
  SELECT public.update_release_with_relations(
    p_release_id => '49540000-0000-4000-8000-000000000010',
    p_title => title,
    p_group_id => '49540000-0000-4000-8000-000000000011',
    p_release_type => 'single',
    p_numbering => 1,
    p_release_date => NULL,
    p_artwork_path => NULL,
    p_artwork_person_name => NULL,
    p_bonus_videos => bonus_videos,
    p_member_ids => ARRAY['49540000-0000-4000-8000-000000000012'::uuid],
    p_track_links => track_links
  );
$$;

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49540000-0000-4000-8000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_groups (id, name_ja)
VALUES ('49540000-0000-4000-8000-000000000011', 'リリース差分保存グループ');
INSERT INTO public.orbit_members (id, name_ja, name_kana)
VALUES ('49540000-0000-4000-8000-000000000012', 'リリース差分保存メンバー', 'りりーす'),
       ('49540000-0000-4000-8000-000000000013', 'リリース差分保存非参加者', 'ひさんか');
INSERT INTO public.orbit_releases (id, group_id, title, release_type, numbering)
VALUES ('49540000-0000-4000-8000-000000000010', '49540000-0000-4000-8000-000000000011', '差分保存のリリース', 'single', 1),
       ('49540000-0000-4000-8000-000000000020', '49540000-0000-4000-8000-000000000011', '別リリース', 'single', 2);
INSERT INTO public.orbit_tracks (id, group_id, title)
VALUES ('49540000-0000-4000-8000-000000000021', '49540000-0000-4000-8000-000000000011', '差分保存の楽曲1'),
       ('49540000-0000-4000-8000-000000000022', '49540000-0000-4000-8000-000000000011', '差分保存の楽曲2');
INSERT INTO public.orbit_release_tracks (id, release_id, track_id, track_number)
VALUES ('49540000-0000-4000-8000-000000000031', '49540000-0000-4000-8000-000000000010', '49540000-0000-4000-8000-000000000021', 1),
       ('49540000-0000-4000-8000-000000000032', '49540000-0000-4000-8000-000000000010', '49540000-0000-4000-8000-000000000022', 2);
INSERT INTO public.orbit_release_members (id, release_id, member_id)
VALUES ('49540000-0000-4000-8000-000000000033', '49540000-0000-4000-8000-000000000010', '49540000-0000-4000-8000-000000000012');
INSERT INTO public.orbit_release_member_positions (id, release_id, member_id, is_front_special)
VALUES ('49540000-0000-4000-8000-000000000034', '49540000-0000-4000-8000-000000000010', '49540000-0000-4000-8000-000000000012', true);
INSERT INTO public.orbit_release_bonus_videos (id, release_id, edition, title, sort_order)
VALUES ('49540000-0000-4000-8000-000000000035', '49540000-0000-4000-8000-000000000010', 'A', '同じ特典', 0),
       ('49540000-0000-4000-8000-000000000036', '49540000-0000-4000-8000-000000000010', 'A', '同じ特典', 1),
       ('49540000-0000-4000-8000-000000000037', '49540000-0000-4000-8000-000000000020', 'B', '別特典', 0);

SET LOCAL request.jwt.claims = '{"sub":"49540000-0000-4000-8000-000000000002","app_metadata":{"role":"admin"}}';

SELECT pg_temp.save_release('[{"edition":" A ","title":"同じ特典"},{"edition":"A","title":"同じ特典"}]');
SELECT public.set_release_member_positions(
  '49540000-0000-4000-8000-000000000010',
  '[{"memberId":"49540000-0000-4000-8000-000000000012","isFrontSpecial":true}]'
);

SELECT is(
  (SELECT array_agg(id ORDER BY sort_order)
   FROM public.orbit_release_bonus_videos WHERE release_id = '49540000-0000-4000-8000-000000000010'),
  ARRAY['49540000-0000-4000-8000-000000000035'::uuid, '49540000-0000-4000-8000-000000000036'::uuid],
  'legacy payload keeps both equal bonus video rows'
);
SELECT is(
  (SELECT updated_by FROM public.orbit_release_members WHERE id = '49540000-0000-4000-8000-000000000033'),
  '49540000-0000-4000-8000-000000000001'::uuid,
  'an unchanged participant keeps the original link and attribution'
);
SELECT is(
  (SELECT updated_by FROM public.orbit_release_member_positions WHERE id = '49540000-0000-4000-8000-000000000034'),
  '49540000-0000-4000-8000-000000000001'::uuid,
  'an unchanged overlay keeps the original row and attribution'
);
SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE actor_id = auth.uid()),
  0::bigint,
  'an unchanged release save and overlay write no log rows'
);

SELECT public.set_release_member_positions(
  '49540000-0000-4000-8000-000000000010',
  '[{"memberId":"49540000-0000-4000-8000-000000000012","isHiatus":true}]'
);
SELECT is(
  (SELECT updated_by FROM public.orbit_releases WHERE id = '49540000-0000-4000-8000-000000000010'),
  auth.uid(),
  'an overlay-only edit stamps the owning release'
);

SET LOCAL request.jwt.claims = '{"sub":"49540000-0000-4000-8000-000000000003","app_metadata":{"role":"admin"}}';

SELECT pg_temp.save_release(
  '[{"id":"49540000-0000-4000-8000-000000000036","edition":"A","title":"編集した特典"},{"edition":"A","title":"同じ特典"}]',
  '[
    {"trackId":"49540000-0000-4000-8000-000000000021","trackNumber":2},
    {"trackId":"49540000-0000-4000-8000-000000000022","trackNumber":1}
  ]'
);
SELECT public.set_release_member_positions(
  '49540000-0000-4000-8000-000000000010',
  '[
    {"memberId":"49540000-0000-4000-8000-000000000012","isFrontSpecial":true},
    {"memberId":"49540000-0000-4000-8000-000000000013","isFrontSpecial":true}
  ]'
);

SELECT is(
  (SELECT array_agg(id ORDER BY sort_order)
   FROM public.orbit_release_bonus_videos WHERE release_id = '49540000-0000-4000-8000-000000000010'),
  ARRAY['49540000-0000-4000-8000-000000000036'::uuid, '49540000-0000-4000-8000-000000000035'::uuid],
  'explicit video IDs and legacy matches retain identity when reordered'
);
SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_release_bonus_videos
    WHERE id = '49540000-0000-4000-8000-000000000036'
      AND title = '編集した特典'
      AND created_by = '49540000-0000-4000-8000-000000000001'
      AND updated_by = auth.uid()
  ),
  'editing a video keeps its creator and records the editor'
);
SELECT is(
  (SELECT array_agg(id ORDER BY track_number)
   FROM public.orbit_release_tracks WHERE release_id = '49540000-0000-4000-8000-000000000010'),
  ARRAY['49540000-0000-4000-8000-000000000032'::uuid, '49540000-0000-4000-8000-000000000031'::uuid],
  'swapping occupied track numbers preserves both link IDs'
);
SELECT is(
  (SELECT count(*) FROM public.orbit_release_tracks
   WHERE release_id = '49540000-0000-4000-8000-000000000010'
     AND created_by = '49540000-0000-4000-8000-000000000001' AND updated_by = auth.uid()),
  2::bigint,
  'reordered links keep their creators and record the editor'
);
SELECT is(
  (SELECT array_agg(operation ORDER BY operation) FROM public.orbit_audit_logs
   WHERE actor_id = auth.uid() AND table_name = 'orbit_release_tracks'),
  ARRAY['UPDATE', 'UPDATE'],
  'a track number swap logs only two updates'
);
SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_release_member_positions
    WHERE id = '49540000-0000-4000-8000-000000000034' AND is_front_special AND NOT is_hiatus
      AND created_by = '49540000-0000-4000-8000-000000000001' AND updated_by = auth.uid()
  ) AND NOT EXISTS (
    SELECT FROM public.orbit_release_member_positions
    WHERE release_id = '49540000-0000-4000-8000-000000000010' AND member_id = '49540000-0000-4000-8000-000000000013'
  ),
  'a changed overlay updates in place and ignores non-participants'
);

SELECT throws_ok(
  $$SELECT pg_temp.save_release('[{"id":"49540000-0000-4000-8000-000000000037","edition":"B","title":"他の特典"}]',
    title => '無効な保存')$$,
  'P0002',
  'release bonus video not found',
  'a bonus video belonging to another release is rejected'
);
SELECT is(
  (SELECT title FROM public.orbit_releases WHERE id = '49540000-0000-4000-8000-000000000010'),
  '差分保存のリリース',
  'rejecting a foreign bonus video ID rolls back the parent edit'
);
SELECT throws_ok(
  $$SELECT pg_temp.save_release('[
    {"id":"49540000-0000-4000-8000-000000000036","edition":"A","title":"特典1"},
    {"id":"49540000-0000-4000-8000-000000000036","edition":"A","title":"特典2"}
  ]')$$,
  '22023',
  'duplicate release bonus video id',
  'a repeated bonus video ID is rejected'
);
SELECT throws_ok(
  $$SELECT pg_temp.save_release('[]', '[
    {"trackId":"49540000-0000-4000-8000-000000000021","trackNumber":1},
    {"trackId":"49540000-0000-4000-8000-000000000022","trackNumber":1}
  ]')$$,
  '23505',
  'duplicate key value violates unique constraint "idx_orbit_release_tracks_unique_release_track_number"',
  'duplicate destination track numbers are rejected'
);
SELECT throws_ok(
  $$SELECT public.set_release_member_positions('49540000-0000-4000-8000-000000000010', '[
    {"memberId":"49540000-0000-4000-8000-000000000012","isFrontSpecial":true},
    {"memberId":"49540000-0000-4000-8000-000000000012","isHiatus":true}
  ]')$$,
  '23505',
  'duplicate key value violates unique constraint "idx_orbit_release_member_positions_unique"',
  'duplicate eligible overlay positions are rejected'
);

SET LOCAL request.jwt.claims = '{"sub":"49540000-0000-4000-8000-000000000099","app_metadata":{"role":"admin"}}';

SELECT throws_ok(
  $$SELECT public.save_orbit_release(
    '49540000-0000-4000-8000-000000000010',
    '無効なポジションを含む保存', '49540000-0000-4000-8000-000000000011', 'single', 1,
    NULL, NULL, NULL, '[]', ARRAY['49540000-0000-4000-8000-000000000012']::uuid[], '[]',
    '[
      {"memberId":"49540000-0000-4000-8000-000000000012","isFrontSpecial":true},
      {"memberId":"49540000-0000-4000-8000-000000000012","isHiatus":true}
    ]'
  )$$,
  '23505',
  'duplicate key value violates unique constraint "idx_orbit_release_member_positions_unique"',
  'the combined save rejects invalid overlay positions'
);

SELECT ok(
  (SELECT title FROM public.orbit_releases WHERE id = '49540000-0000-4000-8000-000000000010') = '差分保存のリリース'
  AND (SELECT count(*) FROM public.orbit_release_tracks WHERE release_id = '49540000-0000-4000-8000-000000000010') = 2
  AND (SELECT count(*) FROM public.orbit_release_bonus_videos WHERE release_id = '49540000-0000-4000-8000-000000000010') = 2,
  'an overlay error rolls back the release and related writes'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE actor_id = auth.uid()),
  0::bigint,
  'an overlay error rolls back audit events for earlier writes'
);

SELECT public.save_orbit_release(
  NULL, 'リリースと選抜の同時登録', '49540000-0000-4000-8000-000000000011',
  'single', 99, NULL, NULL, NULL, '[]',
  ARRAY['49540000-0000-4000-8000-000000000012']::uuid[], '[]',
  '[{"memberId":"49540000-0000-4000-8000-000000000012","isHiatus":true}]'
);

SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_releases AS release
    JOIN public.orbit_release_member_positions AS position ON position.release_id = release.id
    WHERE release.title = 'リリースと選抜の同時登録' AND position.is_hiatus AND position.created_by = auth.uid()
  ),
  'a new release and its overlay are saved together'
);

SELECT * FROM finish();
ROLLBACK;
