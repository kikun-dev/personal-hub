BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(9);

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49540000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_releases (id, title, group_id, release_type)
SELECT '49540000-0000-0000-0000-000000000010', '曲順テスト', id, 'other'
FROM public.orbit_groups WHERE NOT is_catchall ORDER BY id LIMIT 1;

INSERT INTO public.orbit_tracks (id, title, group_id)
SELECT fixture.id, fixture.title, release.group_id
FROM public.orbit_releases AS release
CROSS JOIN (VALUES
  ('49540000-0000-0000-0000-000000000011'::uuid, '曲順テスト1'),
  ('49540000-0000-0000-0000-000000000012'::uuid, '曲順テスト2')
) AS fixture(id, title)
WHERE release.id = '49540000-0000-0000-0000-000000000010';

INSERT INTO public.orbit_release_tracks (id, release_id, track_id, track_number)
VALUES
  ('49540000-0000-0000-0000-000000000021', '49540000-0000-0000-0000-000000000010', '49540000-0000-0000-0000-000000000011', 1),
  ('49540000-0000-0000-0000-000000000022', '49540000-0000-0000-0000-000000000010', '49540000-0000-0000-0000-000000000012', 2);

INSERT INTO public.orbit_track_members (id, track_id, member_id, is_center)
SELECT '49540000-0000-0000-0000-000000000031', '49540000-0000-0000-0000-000000000011', id, false
FROM public.orbit_members ORDER BY id LIMIT 1;

SET LOCAL request.jwt.claims = '{"sub":"49540000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

SELECT public.update_release_with_relations(
  id, title, group_id, release_type, NULL, NULL, NULL, NULL, '[]', ARRAY[]::uuid[],
  '[{"trackId":"49540000-0000-0000-0000-000000000011","trackNumber":2},
    {"trackId":"49540000-0000-0000-0000-000000000012","trackNumber":1}]'
)
FROM public.orbit_releases WHERE id = '49540000-0000-0000-0000-000000000010';

SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_release_tracks WHERE id = '49540000-0000-0000-0000-000000000021'
      AND track_number = 2 AND created_by = '49540000-0000-0000-0000-000000000001' AND updated_by = auth.uid()
  ) AND EXISTS (
    SELECT FROM public.orbit_release_tracks WHERE id = '49540000-0000-0000-0000-000000000022'
      AND track_number = 1 AND created_by = '49540000-0000-0000-0000-000000000001' AND updated_by = auth.uid()
  ),
  'swapping occupied track numbers from the release keeps both link IDs and creators'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_tracks WHERE id IN (
    '49540000-0000-0000-0000-000000000011', '49540000-0000-0000-0000-000000000012'
  ) AND updated_by = auth.uid()),
  2::bigint,
  'release-side link edits stamp both tracks'
);

SELECT is(
  (SELECT updated_by FROM public.orbit_releases WHERE id = '49540000-0000-0000-0000-000000000010'),
  auth.uid(),
  'release-side link edits stamp the release'
);

SET LOCAL request.jwt.claims = '{"sub":"49540000-0000-0000-0000-000000000003","app_metadata":{"role":"admin"}}';

SELECT public.update_track_with_relations(
  '49540000-0000-0000-0000-000000000011', '曲順テスト1',
  '[{"releaseId":"49540000-0000-0000-0000-000000000010","trackNumber":3}]',
  '[]', jsonb_build_array(member_id), jsonb_build_array(member_id), '[]', NULL, '[]'
)
FROM public.orbit_track_members WHERE id = '49540000-0000-0000-0000-000000000031';

SELECT is(
  (SELECT track_number FROM public.orbit_release_tracks WHERE id = '49540000-0000-0000-0000-000000000021'),
  3,
  'changing a track number from the track editor preserves the release link ID'
);

SELECT is(
  (SELECT updated_by FROM public.orbit_releases WHERE id = '49540000-0000-0000-0000-000000000010'),
  auth.uid(),
  'a track-side link edit stamps the associated release'
);

SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_track_members WHERE id = '49540000-0000-0000-0000-000000000031'
      AND created_by = '49540000-0000-0000-0000-000000000001' AND is_center AND updated_by = auth.uid()
  ),
  'changing center status preserves the membership ID and creator'
);

SET LOCAL request.jwt.claims = '{"sub":"49540000-0000-0000-0000-000000000004","app_metadata":{"role":"admin"}}';

SELECT public.update_track_with_relations(
  '49540000-0000-0000-0000-000000000011', '曲順テスト1',
  '[{"releaseId":"49540000-0000-0000-0000-000000000010","trackNumber":3}]',
  '[]', jsonb_build_array(member_id), jsonb_build_array(member_id), '[]', NULL, '[]'
)
FROM public.orbit_track_members WHERE id = '49540000-0000-0000-0000-000000000031';

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE actor_id = auth.uid()),
  0::bigint,
  'a no-op track save adds no audit rows'
);

SELECT is(
  (SELECT updated_by FROM public.orbit_tracks WHERE id = '49540000-0000-0000-0000-000000000011'),
  '49540000-0000-0000-0000-000000000003'::uuid,
  'a no-op track save preserves the last actor'
);

DELETE FROM public.orbit_tracks WHERE id = '49540000-0000-0000-0000-000000000012';

SELECT is(
  (SELECT updated_by FROM public.orbit_releases WHERE id = '49540000-0000-0000-0000-000000000010'),
  auth.uid(),
  'deleting a track stamps the surviving release through the cascade'
);

SELECT * FROM finish();
ROLLBACK;
