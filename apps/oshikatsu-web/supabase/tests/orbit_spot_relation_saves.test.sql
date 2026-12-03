BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(14);

CREATE TEMP TABLE spot_save_fixture (
  spot_id uuid,
  appearance_id uuid,
  removed_appearance_id uuid,
  member_link_id uuid,
  photo_id uuid,
  moved_photo_id uuid,
  original_payload jsonb
);
GRANT SELECT, INSERT, UPDATE ON spot_save_fixture TO authenticated;

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49530000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO spot_save_fixture (original_payload)
VALUES (jsonb_build_object(
  'name', '監査テスト用スポット', 'latitude', 35, 'longitude', 139,
  'appearances', jsonb_build_array(
    jsonb_build_object(
      'source_type', 'other', 'note', 'first',
      'member_ids', ARRAY(SELECT id FROM public.orbit_members ORDER BY id LIMIT 1)
    ),
    '{"source_type":"other","note":"removed"}'::jsonb
  ),
  'photos', '[{"image_path":"spots/first.jpg"},{"image_path":"spots/second.jpg"}]'::jsonb
));

UPDATE spot_save_fixture SET spot_id = public.upsert_orbit_spot(NULL, original_payload);

UPDATE spot_save_fixture AS fixture
SET appearance_id = (SELECT id FROM public.orbit_spot_appearances WHERE spot_id = fixture.spot_id AND note = 'first'),
    removed_appearance_id = (SELECT id FROM public.orbit_spot_appearances WHERE spot_id = fixture.spot_id AND note = 'removed'),
    photo_id = (SELECT id FROM public.orbit_spot_photos WHERE spot_id = fixture.spot_id AND sort_order = 0),
    moved_photo_id = (SELECT id FROM public.orbit_spot_photos WHERE spot_id = fixture.spot_id AND sort_order = 1);

UPDATE spot_save_fixture AS fixture
SET member_link_id = (SELECT id FROM public.orbit_spot_appearance_members WHERE appearance_id = fixture.appearance_id);

INSERT INTO public.orbit_spots (id, name, latitude, longitude)
VALUES ('49530000-0000-0000-0000-000000000010', '別の監査テスト用スポット', 35, 139);
INSERT INTO public.orbit_spot_appearances (id, spot_id, source_type)
VALUES ('49530000-0000-0000-0000-000000000011', '49530000-0000-0000-0000-000000000010', 'other');
INSERT INTO public.orbit_spot_photos (id, spot_id, image_path)
VALUES ('49530000-0000-0000-0000-000000000012', '49530000-0000-0000-0000-000000000010', 'spots/other.jpg');

SET LOCAL request.jwt.claims = '{"sub":"49530000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

SELECT is(
  (SELECT public.upsert_orbit_spot(spot_id, original_payload) FROM spot_save_fixture),
  (SELECT spot_id FROM spot_save_fixture),
  'legacy update with no changes saves the same spot'
);

SELECT ok(
  EXISTS (SELECT FROM public.orbit_spot_appearances AS a JOIN spot_save_fixture AS f ON a.id = f.appearance_id
          WHERE a.created_by = '49530000-0000-0000-0000-000000000001')
    AND EXISTS (SELECT FROM public.orbit_spot_appearance_members AS m JOIN spot_save_fixture AS f ON m.id = f.member_link_id
                WHERE m.created_by = '49530000-0000-0000-0000-000000000001')
    AND EXISTS (SELECT FROM public.orbit_spot_photos AS p JOIN spot_save_fixture AS f ON p.id = f.photo_id
                WHERE p.created_by = '49530000-0000-0000-0000-000000000001'),
  'legacy update preserves appearance, membership and photo identities and creators'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs
   WHERE table_name LIKE 'orbit_spot%' AND actor_id = '49530000-0000-0000-0000-000000000002'),
  0::bigint,
  'unchanged spot save has no audit entries'
);

SELECT is(
  (
    SELECT public.upsert_orbit_spot(
      spot_id,
      original_payload || jsonb_build_object(
        'appearances', jsonb_build_array(
          original_payload #> '{appearances,0}' || jsonb_build_object(
            'id', appearance_id, 'note', 'changed',
            'member_ids', ARRAY(SELECT id FROM public.orbit_members ORDER BY id LIMIT 2)
          )
        ),
        'photos', jsonb_build_array(
          original_payload #> '{photos,1}' || jsonb_build_object('id', moved_photo_id),
          original_payload #> '{photos,0}' || jsonb_build_object('id', photo_id, 'caption', 'changed')
        )
      )
    ) FROM spot_save_fixture
  ),
  (SELECT spot_id FROM spot_save_fixture),
  'edit with existing IDs saves an appearance edit, a member addition and a photo reorder'
);

SELECT ok(
  EXISTS (SELECT FROM public.orbit_spot_appearances AS a JOIN spot_save_fixture AS f ON a.id = f.appearance_id
          WHERE a.note = 'changed'
            AND a.created_by = '49530000-0000-0000-0000-000000000001'
            AND a.updated_by = auth.uid()),
  'editing an appearance keeps its creator and records its actual editor'
);

SELECT ok(
  NOT EXISTS (SELECT FROM public.orbit_spot_appearances AS a
              JOIN spot_save_fixture AS f ON a.id = f.removed_appearance_id),
  'appearance omitted from the form is deleted'
);

SELECT ok(
  EXISTS (SELECT FROM public.orbit_spot_appearance_members AS m JOIN spot_save_fixture AS f ON m.id = f.member_link_id
          WHERE m.created_by = '49530000-0000-0000-0000-000000000001')
    AND EXISTS (SELECT FROM public.orbit_spot_appearance_members AS m
                JOIN spot_save_fixture AS f ON m.appearance_id = f.appearance_id
                WHERE m.created_by = auth.uid() AND m.id <> f.member_link_id),
  'unchanged membership keeps its creator and the new membership records its own creator'
);

SELECT ok(
  EXISTS (SELECT FROM public.orbit_spot_photos AS p JOIN spot_save_fixture AS f ON p.id = f.photo_id
          WHERE p.caption = 'changed' AND p.sort_order = 1
            AND p.created_by = '49530000-0000-0000-0000-000000000001' AND p.updated_by = auth.uid())
    AND EXISTS (SELECT FROM public.orbit_spot_photos AS p JOIN spot_save_fixture AS f ON p.id = f.moved_photo_id
                WHERE p.sort_order = 0 AND p.created_by = '49530000-0000-0000-0000-000000000001'),
  'caption edits and reordering preserve photo IDs and creators'
);

SELECT throws_ok(
  $$SELECT public.upsert_orbit_spot(
    spot_id, original_payload || '{"name":"must roll back",
    "appearances":[{"id":"49530000-0000-0000-0000-000000000011","source_type":"other"}]}'::jsonb
  ) FROM spot_save_fixture$$,
  '22023', 'invalid or duplicate orbit_spot_appearance id',
  'appearance IDs belonging to a different spot are rejected'
);

SELECT is(
  (SELECT s.name FROM public.orbit_spots AS s JOIN spot_save_fixture AS f ON s.id = f.spot_id),
  '監査テスト用スポット',
  'invalid child IDs roll back the parent edit'
);

SELECT throws_ok(
  $$SELECT public.upsert_orbit_spot(
    spot_id, original_payload || '{"photos":[{"id":"49530000-0000-0000-0000-000000000012"}]}'::jsonb
  ) FROM spot_save_fixture$$,
  '22023', 'invalid or duplicate orbit_spot_photo id',
  'photo IDs belonging to a different spot are rejected'
);

SELECT throws_ok(
  $$SELECT public.upsert_orbit_spot(
    spot_id, original_payload || jsonb_build_object(
      'photos', jsonb_build_array(jsonb_build_object('id', photo_id), jsonb_build_object('id', photo_id))
    )
  ) FROM spot_save_fixture$$,
  '22023', 'invalid or duplicate orbit_spot_photo id',
  'duplicate existing IDs are rejected before writing any child'
);

SELECT is(
  (
    SELECT public.upsert_orbit_spot(
      spot_id, original_payload || jsonb_build_object(
        'appearances', jsonb_build_array(
          original_payload #> '{appearances,0}' || jsonb_build_object(
            'id', NULL, 'note', 'changed',
            'member_ids', ARRAY(SELECT id FROM public.orbit_members ORDER BY id LIMIT 2)
          )
        )
      )
    ) FROM spot_save_fixture
  ),
  (SELECT spot_id FROM spot_save_fixture),
  'an explicit null ID creates a fresh row even when a removed existing row had identical content'
);

SELECT ok(
  EXISTS (SELECT FROM public.orbit_spot_appearances AS a JOIN spot_save_fixture AS f ON a.spot_id = f.spot_id
          WHERE a.id <> f.appearance_id AND a.note = 'changed' AND a.created_by = auth.uid())
    AND NOT EXISTS (SELECT FROM public.orbit_spot_appearances AS a
                    JOIN spot_save_fixture AS f ON a.id = f.appearance_id),
  'replacing an appearance creates a new identity and creator'
);

SELECT * FROM finish();
ROLLBACK;
