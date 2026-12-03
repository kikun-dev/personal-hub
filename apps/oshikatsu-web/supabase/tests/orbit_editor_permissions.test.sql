BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(31);

SELECT ok(
  (SELECT NOT rolcanlogin AND NOT rolinherit AND NOT rolbypassrls AND NOT rolsuper
   AND NOT pg_has_role('authenticated', oid, 'MEMBER')
   AND NOT pg_has_role('authenticator', oid, 'MEMBER')
   FROM pg_roles WHERE rolname = 'orbit_content_writer'),
  'the private writer is unprivileged and inaccessible from API roles'
);
SELECT is(
  (SELECT count(*)
   FROM pg_proc AS f JOIN pg_namespace AS n ON n.oid = f.pronamespace
   WHERE n.nspname = 'public' AND f.proowner = 'orbit_content_writer'::regrole AND f.prosecdef),
  9::bigint,
  'all editor RPCs run as the restricted owner'
);
SELECT ok(
  NOT has_schema_privilege('authenticated', 'orbit_editor_private', 'USAGE')
  AND NOT has_table_privilege('orbit_content_writer', 'public.orbit_audit_logs', 'SELECT')
  AND NOT has_table_privilege('orbit_content_writer', 'public.orbit_live_attendances', 'DELETE')
  AND NOT has_table_privilege('orbit_content_writer', 'public.orbit_lives', 'DELETE'),
  'private routines and unrelated table privileges are outside the writer scope'
);
SELECT ok(
  NOT has_function_privilege('anon', 'public.upsert_orbit_event(uuid,jsonb)', 'EXECUTE'),
  'anon cannot call the event save RPC'
);

INSERT INTO auth.users (id) VALUES
  ('49600000-0000-4000-8000-000000000001'),
  ('49600000-0000-4000-8000-000000000002'),
  ('49600000-0000-4000-8000-000000000003');

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49600000-0000-4000-8000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_lives (id, name, live_type)
  VALUES ('49600000-0000-4000-8000-000000000010', 'editor permission live', 'single');
INSERT INTO public.orbit_live_performances (id, live_id)
  VALUES ('49600000-0000-4000-8000-000000000011', '49600000-0000-4000-8000-000000000010');
INSERT INTO public.orbit_live_attendances (user_id, performance_id, attended_type)
  VALUES ('49600000-0000-4000-8000-000000000001', '49600000-0000-4000-8000-000000000011', 'onsite');

INSERT INTO public.orbit_releases (id, title, group_id, release_type)
  SELECT '49600000-0000-4000-8000-000000000031', 'editor permission release', id, 'digital_single'
  FROM public.orbit_groups WHERE NOT is_catchall ORDER BY id LIMIT 1;
INSERT INTO public.orbit_tracks (id, title, group_id)
  SELECT '49600000-0000-4000-8000-000000000032', 'editor permission song', group_id
  FROM public.orbit_releases WHERE id = '49600000-0000-4000-8000-000000000031';
INSERT INTO public.orbit_release_tracks (release_id, track_id, track_number) VALUES
  ('49600000-0000-4000-8000-000000000031', '49600000-0000-4000-8000-000000000032', 1);
INSERT INTO public.orbit_track_videos (id, track_id, video_type, video_url) VALUES
  ('49600000-0000-4000-8000-000000000033', '49600000-0000-4000-8000-000000000032', 'call', 'https://example.test/editor');
INSERT INTO public.orbit_spots (id, name, latitude, longitude) VALUES
  ('49600000-0000-4000-8000-000000000034', 'editor permission spot', 35, 139);
INSERT INTO public.orbit_spot_appearances (spot_id, source_type, video_id) VALUES
  ('49600000-0000-4000-8000-000000000034', 'video', '49600000-0000-4000-8000-000000000033');

SET LOCAL request.jwt.claims = '{"sub":"49600000-0000-4000-8000-000000000002","app_metadata":{"role":"viewer"},"user_metadata":{"role":"editor"}}';

INSERT INTO public.orbit_live_attendances (user_id, performance_id, attended_type)
  VALUES ('49600000-0000-4000-8000-000000000002', '49600000-0000-4000-8000-000000000011', 'onsite');
SELECT is(
  (SELECT count(*) FROM public.orbit_live_attendances WHERE performance_id = '49600000-0000-4000-8000-000000000011'),
  1::bigint,
  'viewer keeps access to only their own attendance'
);
SELECT throws_ok(
  $$ SELECT public.upsert_orbit_event(NULL, '{}'::jsonb) $$,
  '42501', 'orbit_content_edit_forbidden',
  'a viewer cannot promote user metadata to the editor role'
);

SET LOCAL request.jwt.claims = '{"sub":"49600000-0000-4000-8000-000000000003","app_metadata":{"role":"editor"}}';

SELECT ok(
  EXISTS (SELECT FROM public.orbit_live_performances WHERE id = '49600000-0000-4000-8000-000000000011'),
  'editor can view the shared performance'
);
SELECT is(
  (SELECT count(*) FROM public.orbit_live_attendances WHERE performance_id = '49600000-0000-4000-8000-000000000011'),
  0::bigint,
  'editor cannot view private attendance'
);
SELECT throws_ok(
  $$ INSERT INTO public.orbit_live_attendances (user_id, performance_id, attended_type)
       VALUES ('49600000-0000-4000-8000-000000000003', '49600000-0000-4000-8000-000000000011', 'onsite') $$,
  '42501', 'new row violates row-level security policy for table "orbit_live_attendances"',
  'editor cannot create even their own private attendance'
);
SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs),
  0::bigint,
  'editor cannot read administrator audit data'
);
SELECT throws_ok(
  $$ SELECT public.upsert_orbit_live('49600000-0000-4000-8000-000000000010',
     '{"name":"invalid removal","live_type":"single","performances":[]}'::jsonb) $$,
  '42501', 'orbit_editor_cannot_delete_performance',
  'a full editor save cannot remove a performance and its private attendance'
);
SELECT is(
  (SELECT name FROM public.orbit_lives WHERE id = '49600000-0000-4000-8000-000000000010'),
  'editor permission live'::text,
  'failed performance removal rolls back the principal update'
);

SELECT public.upsert_orbit_live('49600000-0000-4000-8000-000000000010',
  '{"name":"editor permitted live edit","live_type":"single",
    "performances":[{"id":"49600000-0000-4000-8000-000000000011","performance_date":"2026-01-01"}]}'::jsonb);
SELECT is(
  (SELECT performance_date FROM public.orbit_live_performances WHERE id = '49600000-0000-4000-8000-000000000011'),
  '2026-01-01'::date,
  'editor can update an existing performance through its parent'
);

SELECT throws_ok(
  $$ SELECT public.update_track_with_relations_v2(
    id, title, group_id, label, generation,
    '[{"releaseId":"49600000-0000-4000-8000-000000000031","trackNumber":1}]'::jsonb,
    '[]'::jsonb, '[]'::jsonb, '[]'::jsonb, '[]'::jsonb, NULL, '[]'::jsonb, '[]'::jsonb
  ) FROM public.orbit_tracks WHERE id = '49600000-0000-4000-8000-000000000032' $$,
  '42501', 'orbit_editor_cannot_delete_referenced_video',
  'editor cannot indirectly unlink a video that another spot references'
);
SELECT public.update_track_with_relations_v2(
  id, title, group_id, label, generation,
  '[{"releaseId":"49600000-0000-4000-8000-000000000031","trackNumber":1}]'::jsonb,
  '[]'::jsonb, '[]'::jsonb, '[]'::jsonb, '[]'::jsonb, NULL,
  '[{"id":"49600000-0000-4000-8000-000000000033","type":"call","url":"https://example.test/editor-updated"}]'::jsonb,
  '[]'::jsonb
) FROM public.orbit_tracks WHERE id = '49600000-0000-4000-8000-000000000032';
SELECT is(
  (SELECT video_url FROM public.orbit_track_videos WHERE id = '49600000-0000-4000-8000-000000000033'),
  'https://example.test/editor-updated'::text,
  'editor can edit a referenced video without deleting it'
);

SELECT public.upsert_orbit_event(NULL, jsonb_build_object(
  'title', 'editor permission event',
  'event_type_id', (SELECT id FROM public.orbit_event_types ORDER BY id LIMIT 1), 'date', '2026-01-01',
  'group_ids', jsonb_build_array((SELECT id FROM public.orbit_groups ORDER BY id LIMIT 1))
));
SELECT ok(
  EXISTS (
    SELECT
    FROM public.orbit_events AS e
    JOIN public.orbit_event_groups AS g ON g.event_id = e.id
    WHERE e.title = 'editor permission event' AND e.created_by = auth.uid() AND g.created_by = auth.uid()
  ),
  'editor creation and related-write attribution use the caller identity'
);

DELETE FROM public.orbit_event_groups
  WHERE event_id = (SELECT id FROM public.orbit_events WHERE title = 'editor permission event');
DELETE FROM public.orbit_events WHERE title = 'editor permission event';
SELECT is(
  (SELECT count(*) FROM public.orbit_event_groups
   WHERE event_id = (SELECT id FROM public.orbit_events WHERE title = 'editor permission event')),
  1::bigint,
  'editor cannot directly delete the entity or its related rows'
);

SELECT public.upsert_orbit_event(id, jsonb_build_object(
  'title', title, 'event_type_id', event_type_id, 'date', date
)) FROM public.orbit_events WHERE title = 'editor permission event';
SELECT is(
  (SELECT count(*) FROM public.orbit_event_groups
   WHERE event_id = (SELECT id FROM public.orbit_events WHERE title = 'editor permission event')),
  0::bigint,
  'editor can remove a relationship only through the parent save RPC'
);

INSERT INTO public.orbit_people (id, display_name) VALUES
  ('49600000-0000-4000-8000-000000000020', 'editor permission staff');
UPDATE public.orbit_people SET roles = ARRAY['lyrics']
  WHERE id = '49600000-0000-4000-8000-000000000020';
SELECT is(
  (SELECT roles FROM public.orbit_people WHERE id = '49600000-0000-4000-8000-000000000020'),
  ARRAY['lyrics']::text[],
  'editor direct edits for a simple content master are allowed'
);
SELECT throws_ok(
  $$ UPDATE public.orbit_people SET id = '49600000-0000-4000-8000-000000000021'
       WHERE id = '49600000-0000-4000-8000-000000000020' $$,
  '42501', 'orbit_editor_cannot_modify_managed_columns',
  'editor cannot replace the identifier of a simple content row'
);

SELECT public.create_orbit_member(jsonb_build_object(
  'name_ja', 'editor permission member', 'name_kana', 'へんしゅう',
  'groups', jsonb_build_array(jsonb_build_object('group_id', (SELECT id FROM public.orbit_groups ORDER BY id LIMIT 1)))
));
SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_members AS m
    JOIN public.orbit_member_groups AS g ON g.member_id = m.id
    WHERE m.name_ja = 'editor permission member' AND m.created_by = auth.uid() AND g.created_by = auth.uid()
  ),
  'member and related groups are created atomically through the editor RPC'
);

SELECT throws_ok(
  $$ INSERT INTO public.orbit_tracks (title, group_id) SELECT 'editor invalid simple track', id
       FROM public.orbit_groups WHERE NOT is_catchall ORDER BY id LIMIT 1 $$,
  '42501', 'new row violates row-level security policy for table "orbit_tracks"',
  'regular tracks must use the bounded save RPC'
);
INSERT INTO public.orbit_tracks (title, group_id)
  SELECT 'editor permitted catch-all track', id FROM public.orbit_groups WHERE is_catchall;
SELECT is(
  (SELECT count(*) FROM public.orbit_tracks WHERE title = 'editor permitted catch-all track' AND created_by = auth.uid()),
  1::bigint,
  'editor can add catch-all tracks through the existing direct save path'
);

SELECT lives_ok(
  $$ INSERT INTO storage.objects (bucket_id, name) VALUES ('member-images', 'members/editor-permission.jpg') $$,
  'editor can upload a new image at the intended bucket prefix'
);
SELECT throws_ok(
  $$ INSERT INTO storage.objects (bucket_id, name) VALUES ('member-images', 'unrelated/editor-permission.jpg') $$,
  '42501', 'new row violates row-level security policy for table "objects"',
  'editor cannot upload outside the intended bucket prefix'
);
UPDATE storage.objects SET name = 'members/editor-permission-overwrite.jpg'
  WHERE bucket_id = 'member-images' AND name = 'members/editor-permission.jpg';

RESET ROLE;
SELECT ok(
  EXISTS (SELECT FROM storage.objects WHERE bucket_id = 'member-images' AND name = 'members/editor-permission.jpg'),
  'direct editor UPDATE leaves the Storage object in place'
);

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49600000-0000-4000-8000-000000000001","app_metadata":{"role":"admin"}}';
SELECT is(
  (SELECT count(*) FROM public.orbit_live_attendances WHERE performance_id = '49600000-0000-4000-8000-000000000011'),
  1::bigint,
  'admin keeps access to only their own attendance'
);
SELECT ok(
  EXISTS (SELECT FROM public.orbit_audit_logs
          WHERE actor_id = '49600000-0000-4000-8000-000000000003' AND table_name = 'orbit_events'),
  'admin can trace editor writes in the audit log'
);
DELETE FROM public.orbit_events WHERE title = 'editor permission event';
SELECT is(
  (SELECT count(*) FROM public.orbit_events WHERE title = 'editor permission event'),
  0::bigint,
  'admin may delete an entity as before'
);

RESET ROLE;
SET LOCAL ROLE service_role;
SET LOCAL request.jwt.claims = '{"role":"service_role"}';
SELECT lives_ok(
  $$ DELETE FROM public.orbit_track_videos WHERE id = '49600000-0000-4000-8000-000000000033' $$,
  'trusted service role can still delete through the new guard'
);

RESET ROLE;
ALTER FUNCTION public.upsert_orbit_event(uuid, jsonb) OWNER TO CURRENT_USER;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49600000-0000-4000-8000-000000000003","app_metadata":{"role":"editor"}}';
SELECT throws_ok(
  $$ SELECT public.upsert_orbit_event(NULL, '{}'::jsonb) $$,
  '42501', 'orbit_content_writer_required',
  'an editor RPC restored with an unscoped owner fails closed'
);

SELECT * FROM finish();
ROLLBACK;
