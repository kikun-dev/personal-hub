BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(10);

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49520000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_groups (id, name_ja)
VALUES
  ('49520000-0000-0000-0000-000000000010', '親監査テスト・移動元'),
  ('49520000-0000-0000-0000-000000000020', '親監査テスト・移動先');

SET LOCAL request.jwt.claims = '{"sub":"49520000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_group_penlight_colors (id, group_id, name, hex)
VALUES (
  '49520000-0000-0000-0000-000000000011',
  '49520000-0000-0000-0000-000000000010',
  '監査用の色',
  '#FFAABB'
);

SELECT is(
  (SELECT ARRAY[created_by, updated_by] FROM public.orbit_groups WHERE id = '49520000-0000-0000-0000-000000000010'),
  ARRAY['49520000-0000-0000-0000-000000000001'::uuid, auth.uid()],
  'a child INSERT stamps the parent and preserves its creator'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE table_name = 'orbit_groups' AND operation = 'UPDATE'
   AND record_key = '{"id":"49520000-0000-0000-0000-000000000010"}'),
  0::bigint,
  'stamping a parent does not write a synthetic UPDATE log'
);

SET LOCAL request.jwt.claims = '{"sub":"49520000-0000-0000-0000-000000000003","app_metadata":{"role":"admin"}}';

UPDATE public.orbit_groups SET updated_by = auth.uid()
WHERE id = '49520000-0000-0000-0000-000000000010';
UPDATE public.orbit_group_penlight_colors SET name = name
WHERE id = '49520000-0000-0000-0000-000000000011';

SELECT is(
  (SELECT updated_by FROM public.orbit_groups WHERE id = '49520000-0000-0000-0000-000000000010'),
  '49520000-0000-0000-0000-000000000002'::uuid,
  'direct audit-column updates and child no-ops cannot stamp the parent'
);

UPDATE public.orbit_group_penlight_colors SET group_id = '49520000-0000-0000-0000-000000000020'
WHERE id = '49520000-0000-0000-0000-000000000011';

SELECT is(
  (SELECT count(*) FROM public.orbit_groups WHERE id IN (
    '49520000-0000-0000-0000-000000000010',
    '49520000-0000-0000-0000-000000000020'
  ) AND updated_by = auth.uid()),
  2::bigint,
  'a move stamps both the previous parent and the new parent'
);

SAVEPOINT before_related_delete;
SET LOCAL request.jwt.claims = '{"sub":"49520000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

DELETE FROM public.orbit_group_penlight_colors WHERE id = '49520000-0000-0000-0000-000000000011';

SELECT is(
  (SELECT updated_by FROM public.orbit_groups WHERE id = '49520000-0000-0000-0000-000000000020'),
  auth.uid(),
  'removing a child stamps the surviving parent'
);

ROLLBACK TO SAVEPOINT before_related_delete;

SELECT is(
  (SELECT updated_by FROM public.orbit_groups WHERE id = '49520000-0000-0000-0000-000000000020'),
  auth.uid(),
  'rolling back the child change rolls back the parent actor'
);

SELECT ok(
  EXISTS (SELECT FROM public.orbit_group_penlight_colors WHERE id = '49520000-0000-0000-0000-000000000011'),
  'the child row is restored by rollback'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE table_name = 'orbit_group_penlight_colors' AND operation = 'DELETE'
   AND record_key = '{"id":"49520000-0000-0000-0000-000000000011"}'),
  0::bigint,
  'the child audit record is also rolled back'
);

SELECT ok(
  NOT has_function_privilege('authenticated', 'public.set_orbit_parent_attribution()', 'EXECUTE'),
  'client roles cannot call the parent stamping trigger'
);

RESET ROLE;
SET LOCAL request.jwt.claims = '{}';

UPDATE public.orbit_group_penlight_colors SET name = '認証主体なしの編集'
WHERE id = '49520000-0000-0000-0000-000000000011';

SELECT is(
  (SELECT updated_by FROM public.orbit_groups WHERE id = '49520000-0000-0000-0000-000000000020'),
  NULL::uuid,
  'a real subjectless child change clears the last actor on the parent'
);

SELECT * FROM finish();
ROLLBACK;
