BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(11);

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49560000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_releases (id, title, group_id, release_type)
SELECT '49560000-0000-0000-0000-000000000010', '関連情報監査テスト用リリース', id, 'other'
FROM public.orbit_groups WHERE name_ja = '櫻坂46';

INSERT INTO public.orbit_tracks (id, group_id, title)
SELECT '49560000-0000-0000-0000-000000000011', id, '関連情報監査テスト用楽曲'
FROM public.orbit_groups WHERE name_ja = '櫻坂46';
INSERT INTO public.orbit_tracks (id, group_id, title)
SELECT '49560000-0000-0000-0000-000000000012', id, '別の監査テスト用楽曲'
FROM public.orbit_groups WHERE name_ja = '櫻坂46';

CREATE FUNCTION pg_temp.save_track_details(payload jsonb)
RETURNS void
LANGUAGE sql
SET search_path = ''
AS $$
  SELECT public.update_track_with_relations_v2(
    '49560000-0000-0000-0000-000000000011',
    '関連情報監査テスト用楽曲',
    (SELECT id FROM public.orbit_groups WHERE name_ja = '櫻坂46'), NULL, NULL,
    '[{"releaseId":"49560000-0000-0000-0000-000000000010","trackNumber":1}]',
    payload->'credits', '[]', '[]', '[]', payload->'mv', payload->'videos', payload->'costumes'
  );
$$;

CREATE TEMP TABLE detail_payloads (name text PRIMARY KEY, payload jsonb NOT NULL);
INSERT INTO detail_payloads VALUES ('legacy', '{
  "credits":[{"role":"lyrics","personName":"監査テスト作詞者","sortOrder":0}],
  "mv":{"url":"https://example.test/mv","memo":"MVメモ"},
  "videos":[
    {"type":"call","url":"https://example.test/call"},
    {"type":"dance_practice","url":"https://example.test/dance"}
  ],
  "costumes":[{"stylistName":"監査テスト衣装担当","imagePath":"costumes/test.jpg","note":"衣装メモ"}]
}');

SELECT pg_temp.save_track_details(payload) FROM detail_payloads WHERE name = 'legacy';

CREATE TEMP TABLE track_detail_ids AS
SELECT 'credit'::text AS relation, id FROM public.orbit_track_credits
WHERE track_id = '49560000-0000-0000-0000-000000000011'
UNION ALL SELECT 'mv', id FROM public.orbit_track_mvs
WHERE track_id = '49560000-0000-0000-0000-000000000011'
UNION ALL SELECT video_type, id FROM public.orbit_track_videos
WHERE track_id = '49560000-0000-0000-0000-000000000011'
UNION ALL SELECT 'costume', id FROM public.orbit_track_costumes
WHERE track_id = '49560000-0000-0000-0000-000000000011';

INSERT INTO public.orbit_spots (id, name, latitude, longitude)
VALUES ('49560000-0000-0000-0000-000000000013', '関連動画監査テスト用スポット', 34, 135);
INSERT INTO public.orbit_spot_appearances (id, spot_id, source_type, video_id)
SELECT '49560000-0000-0000-0000-000000000014', '49560000-0000-0000-0000-000000000013', 'video', id
FROM track_detail_ids WHERE relation = 'call';

INSERT INTO public.orbit_track_costumes (id, track_id, stylist_person_id, image_path)
SELECT '49560000-0000-0000-0000-000000000015', '49560000-0000-0000-0000-000000000012', id, 'costumes/other.jpg'
FROM public.orbit_people WHERE display_name = '監査テスト衣装担当';
INSERT INTO public.orbit_track_videos (id, track_id, video_type, video_url)
VALUES ('49560000-0000-0000-0000-000000000016', '49560000-0000-0000-0000-000000000012', 'call', 'https://example.test/other');

SET LOCAL request.jwt.claims = '{"sub":"49560000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

SELECT pg_temp.save_track_details(payload) FROM detail_payloads WHERE name = 'legacy';

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE actor_id = auth.uid()),
  0::bigint,
  'unchanged legacy payload preserves credit, MV, costumes and video rows without auditing new changes'
);

INSERT INTO detail_payloads
SELECT 'edit', jsonb_set(
  jsonb_set(
    jsonb_set(
      jsonb_set(payload, '{credits,0,sortOrder}', '1'),
      '{mv,memo}', '"更新したMVメモ"'
    ),
    '{costumes,0}',
    (payload->'costumes'->0) || jsonb_build_object(
      'id', (SELECT id FROM track_detail_ids WHERE relation = 'costume'),
      'imagePath', 'costumes/edited.jpg'
    )
  ),
  '{videos,0}',
  (payload->'videos'->0) || jsonb_build_object(
    'id', (SELECT id FROM track_detail_ids WHERE relation = 'call'),
    'url', 'https://example.test/edited'
  )
)
FROM detail_payloads WHERE name = 'legacy';

SELECT pg_temp.save_track_details(payload) FROM detail_payloads WHERE name = 'edit';

SELECT ok(EXISTS (
  SELECT FROM public.orbit_track_credits AS credit
  WHERE credit.id = (SELECT id FROM track_detail_ids WHERE relation = 'credit')
    AND credit.sort_order = 1 AND credit.created_by = '49560000-0000-0000-0000-000000000001'
    AND credit.updated_by = auth.uid()
), 'credit reordering preserves its ID and creator');
SELECT ok(EXISTS (
  SELECT FROM public.orbit_track_mvs AS mv
  WHERE mv.id = (SELECT id FROM track_detail_ids WHERE relation = 'mv')
    AND mv.memo = '更新したMVメモ' AND mv.created_by = '49560000-0000-0000-0000-000000000001'
    AND mv.updated_by = auth.uid()
), 'MV editing preserves its ID and creator');
SELECT ok(EXISTS (
  SELECT FROM public.orbit_track_costumes AS costume
  WHERE costume.id = (SELECT id FROM track_detail_ids WHERE relation = 'costume')
    AND costume.image_path = 'costumes/edited.jpg' AND costume.created_by = '49560000-0000-0000-0000-000000000001'
    AND costume.updated_by = auth.uid()
), 'costume editing preserves its ID and creator');
SELECT ok(EXISTS (
  SELECT FROM public.orbit_track_videos AS video
  JOIN public.orbit_spot_appearances AS appearance ON appearance.video_id = video.id
  WHERE video.id = (SELECT id FROM track_detail_ids WHERE relation = 'call')
    AND video.video_url = 'https://example.test/edited' AND video.created_by = '49560000-0000-0000-0000-000000000001'
    AND video.updated_by = auth.uid()
), 'changing a video URL preserves its ID, creator and spot reference');

INSERT INTO detail_payloads
SELECT 'swap', jsonb_set(
  payload, '{videos}',
  jsonb_build_array(
    jsonb_build_object('id', (SELECT id FROM track_detail_ids WHERE relation = 'call'),
                       'type', 'dance_practice', 'url', 'https://example.test/edited'),
    jsonb_build_object('id', (SELECT id FROM track_detail_ids WHERE relation = 'dance_practice'),
                       'type', 'call', 'url', 'https://example.test/dance')
  )
)
FROM detail_payloads WHERE name = 'edit';

SELECT pg_temp.save_track_details(payload) FROM detail_payloads WHERE name = 'swap';

SELECT is(
  (SELECT video_type FROM public.orbit_track_videos
   WHERE id = (SELECT id FROM track_detail_ids WHERE relation = 'call')),
  'dance_practice',
  'swapping both occupied types in one save preserves the original video ID'
);
SELECT is(
  (SELECT updated_by FROM public.orbit_tracks WHERE id = '49560000-0000-0000-0000-000000000011'),
  auth.uid(),
  'child-only detail edits stamp the owning track'
);

SELECT throws_ok(
  $$SELECT pg_temp.save_track_details(jsonb_set(payload, '{costumes,0,id}', '"49560000-0000-0000-0000-000000000015"'))
    FROM detail_payloads WHERE name = 'swap'$$,
  'P0002', 'track costume not found', 'costume IDs from another track are rejected'
);
SELECT throws_ok(
  $$SELECT pg_temp.save_track_details(jsonb_set(payload, '{videos,0,id}', '"49560000-0000-0000-0000-000000000016"'))
    FROM detail_payloads WHERE name = 'swap'$$,
  'P0002', 'track video not found', 'video IDs from another track are rejected'
);
SELECT throws_ok(
  $$SELECT pg_temp.save_track_details(jsonb_set(payload, '{videos,1,id}', payload->'videos'->0->'id'))
    FROM detail_payloads WHERE name = 'swap'$$,
  '22023', 'duplicate track video ID', 'repeating an existing video ID is rejected'
);
SELECT throws_ok(
  $$SELECT pg_temp.save_track_details(jsonb_set(payload, '{credits}', (payload->'credits') || (payload->'credits')))
    FROM detail_payloads WHERE name = 'swap'$$,
  '23505', 'duplicate key value violates unique constraint "idx_orbit_track_credits_unique"',
  'duplicate credits still violate the unique key'
);

SELECT * FROM finish();
ROLLBACK;
