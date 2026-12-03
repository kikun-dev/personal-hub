BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(8);

SELECT is(
  (
    SELECT count(*)
    FROM pg_catalog.pg_trigger AS trigger
    JOIN pg_catalog.pg_class AS target ON target.oid = trigger.tgrelid
    WHERE trigger.tgfoid = 'public.set_orbit_row_attribution()'::regprocedure
      AND target.relnamespace = 'public'::regnamespace
      AND NOT trigger.tgisinternal
      AND trigger.tgenabled = 'O'
  ),
  41::bigint,
  '41 Orbit tables have an enabled attribution trigger'
);

SELECT ok(
  EXISTS (SELECT FROM public.orbit_groups WHERE created_by IS NULL AND updated_by IS NULL),
  'existing groups with an unknown actor keep NULL attribution'
);

INSERT INTO auth.users (id) VALUES ('49500000-0000-0000-0000-000000000001');

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49500000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_groups (id, name_ja, updated_at, created_by, updated_by)
VALUES (
  '49500000-0000-0000-0000-000000000010',
  '監査テスト用グループ',
  '2000-01-01 00:00:00+00',
  '49500000-0000-0000-0000-000000000099',
  NULL
);

SELECT is(
  (SELECT ARRAY[created_by, updated_by] FROM public.orbit_groups WHERE id = '49500000-0000-0000-0000-000000000010'),
  ARRAY[auth.uid(), auth.uid()],
  'INSERT uses the authenticated actor and ignores supplied actors'
);

SET LOCAL request.jwt.claims = '{"sub":"49500000-0000-0000-0000-000000000002","app_metadata":{"role":"admin"}}';

UPDATE public.orbit_groups
SET created_by = NULL, updated_by = auth.uid(), color = color
WHERE id = '49500000-0000-0000-0000-000000000010';

SELECT is(
  (SELECT ARRAY[created_by, updated_by] FROM public.orbit_groups WHERE id = '49500000-0000-0000-0000-000000000010'),
  ARRAY['49500000-0000-0000-0000-000000000001'::uuid, '49500000-0000-0000-0000-000000000001'::uuid],
  'a no-op UPDATE cannot rewrite either actor even when the timestamp changes'
);

UPDATE public.orbit_groups
SET created_by = auth.uid(), updated_by = NULL, color = '#123456'
WHERE id = '49500000-0000-0000-0000-000000000010';

SELECT is(
  (SELECT ARRAY[created_by, updated_by] FROM public.orbit_groups WHERE id = '49500000-0000-0000-0000-000000000010'),
  ARRAY['49500000-0000-0000-0000-000000000001'::uuid, auth.uid()],
  'a real UPDATE preserves the creator and records the current actor'
);

RESET ROLE;
SET LOCAL request.jwt.claims = '{}';

DELETE FROM auth.users WHERE id = '49500000-0000-0000-0000-000000000001';

SELECT is(
  (SELECT created_by FROM public.orbit_groups WHERE id = '49500000-0000-0000-0000-000000000010'),
  '49500000-0000-0000-0000-000000000001'::uuid,
  'deleting the Auth account preserves the creator ID'
);

UPDATE public.orbit_groups
SET color = '#654321'
WHERE id = '49500000-0000-0000-0000-000000000010';

SELECT is(
  (SELECT updated_by FROM public.orbit_groups WHERE id = '49500000-0000-0000-0000-000000000010'),
  NULL::uuid,
  'a real UPDATE without an Auth subject clears the last actor'
);

SELECT ok(
  NOT has_function_privilege('authenticated', 'public.set_orbit_row_attribution()', 'EXECUTE')
    AND NOT has_function_privilege('anon', 'public.set_orbit_row_attribution()', 'EXECUTE'),
  'client roles cannot execute the trigger function'
);

SELECT * FROM finish();
ROLLBACK;
