BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path TO public, extensions;
SELECT plan(22);

SELECT is(
  (
    SELECT count(*)
    FROM pg_catalog.pg_trigger AS t
    JOIN pg_catalog.pg_class AS target ON target.oid = t.tgrelid
    WHERE t.tgfoid = 'public.write_orbit_audit_log()'::regprocedure
      AND target.relnamespace = 'public'::regnamespace
      AND NOT t.tgisinternal
  ),
  40::bigint,
  'audit logs cover the 40 shared Orbit tables'
);

INSERT INTO auth.users (id) VALUES ('49510000-0000-0000-0000-000000000001');
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49510000-0000-0000-0000-000000000001","app_metadata":{"role":"admin"}}';

INSERT INTO public.orbit_lives (id, name, live_type, description)
VALUES ('49510000-0000-0000-0000-000000000010', '監査用ライブ', 'single', 'private description');

SELECT is(
  (SELECT actor_id FROM public.orbit_audit_logs WHERE table_name = 'orbit_lives' AND operation = 'INSERT'
   AND record_key = '{"id":"49510000-0000-0000-0000-000000000010"}'),
  auth.uid(),
  'authenticated INSERT records the actor'
);

SELECT is(
  (SELECT after_data FROM public.orbit_audit_logs WHERE table_name = 'orbit_lives' AND operation = 'INSERT'
   AND record_key = '{"id":"49510000-0000-0000-0000-000000000010"}'),
  '{"live_type":"single","name":"監査用ライブ"}'::jsonb,
  'only allowlisted values are captured'
);

UPDATE public.orbit_lives
SET description = 'new private description'
WHERE id = '49510000-0000-0000-0000-000000000010';

SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_audit_logs WHERE table_name = 'orbit_lives' AND operation = 'UPDATE'
      AND record_key = '{"id":"49510000-0000-0000-0000-000000000010"}'
      AND changed_fields = ARRAY['description'] AND before_data = after_data
  ),
  'editing a redacted field records the field name without its value'
);

UPDATE public.orbit_lives SET name = name WHERE id = '49510000-0000-0000-0000-000000000010';

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE table_name = 'orbit_lives' AND operation = 'UPDATE'
   AND record_key = '{"id":"49510000-0000-0000-0000-000000000010"}'),
  1::bigint,
  'a no-op UPDATE adds no log entry'
);

INSERT INTO public.orbit_live_performances (id, live_id)
VALUES ('49510000-0000-0000-0000-000000000011', '49510000-0000-0000-0000-000000000010');

INSERT INTO public.orbit_live_performance_absences (id, performance_id, member_id)
SELECT '49510000-0000-0000-0000-000000000012', '49510000-0000-0000-0000-000000000011', id
FROM public.orbit_members ORDER BY id LIMIT 1;

INSERT INTO public.orbit_live_attendances (id, user_id, performance_id, attended_type, note)
VALUES ('49510000-0000-0000-0000-000000000013', auth.uid(), '49510000-0000-0000-0000-000000000011', 'onsite', 'private');

SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_audit_logs
    WHERE table_name = 'orbit_live_performance_absences'
      AND record_key = '{"id":"49510000-0000-0000-0000-000000000012"}'
      AND entity_refs @> '[
        {"table":"orbit_lives","key":{"id":"49510000-0000-0000-0000-000000000010"}},
        {"table":"orbit_live_performances","key":{"id":"49510000-0000-0000-0000-000000000011"}}
      ]'
  ),
  'a nested child is associated with the performance and live'
);

INSERT INTO public.orbit_lives (id, name, live_type)
VALUES ('49510000-0000-0000-0000-000000000020', '監査用ライブ移動先', 'single');

UPDATE public.orbit_live_performances SET live_id = '49510000-0000-0000-0000-000000000020'
WHERE id = '49510000-0000-0000-0000-000000000011';

SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_audit_logs
    WHERE table_name = 'orbit_live_performances' AND operation = 'UPDATE'
      AND record_key = '{"id":"49510000-0000-0000-0000-000000000011"}'
      AND entity_refs @> '[
        {"table":"orbit_lives","key":{"id":"49510000-0000-0000-0000-000000000010"}},
        {"table":"orbit_lives","key":{"id":"49510000-0000-0000-0000-000000000020"}}
      ]'
  ),
  'reparenting keeps both the old and new live references'
);

UPDATE public.orbit_live_performances SET live_id = '49510000-0000-0000-0000-000000000010'
WHERE id = '49510000-0000-0000-0000-000000000011';

DELETE FROM public.orbit_lives WHERE id = '49510000-0000-0000-0000-000000000010';

SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_audit_logs
    WHERE table_name = 'orbit_live_performance_absences' AND operation = 'DELETE'
      AND record_key = '{"id":"49510000-0000-0000-0000-000000000012"}'
      AND actor_id = auth.uid()
      AND entity_refs @> '[{"table":"orbit_lives","key":{"id":"49510000-0000-0000-0000-000000000010"}}]'
  ),
  'a nested cascading DELETE retains the original live reference and actor'
);

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE table_name = 'orbit_live_attendances'),
  0::bigint,
  'personal attendance INSERT and cascaded DELETE are both excluded'
);

SELECT throws_ok(
  'INSERT INTO public.orbit_audit_logs DEFAULT VALUES', '42501', 'permission denied for table orbit_audit_logs',
  'an admin API client cannot insert a log'
);
SELECT throws_ok(
  $$UPDATE public.orbit_audit_logs SET actor_id = NULL$$, '42501', 'permission denied for table orbit_audit_logs',
  'an admin API client cannot edit logs'
);
SELECT throws_ok(
  'DELETE FROM public.orbit_audit_logs', '42501', 'permission denied for table orbit_audit_logs',
  'an admin API client cannot delete logs'
);

SET LOCAL request.jwt.claims = '{"app_metadata":{"role":"viewer"}}';
SELECT is((SELECT count(*) FROM public.orbit_audit_logs), 0::bigint, 'viewer cannot read logs');
SET LOCAL request.jwt.claims = '{"app_metadata":{"role":"editor"}}';
SELECT is((SELECT count(*) FROM public.orbit_audit_logs), 0::bigint, 'editor cannot read logs');
SELECT ok(
  NOT has_table_privilege('anon', 'public.orbit_audit_logs', 'SELECT')
  AND NOT has_function_privilege('authenticated', 'public.prune_orbit_audit_logs()', 'EXECUTE'),
  'anon cannot read and authenticated users cannot invoke cleanup'
);

RESET ROLE;
SET LOCAL request.jwt.claims = '{}';

CREATE TEMP TABLE orbit_audit_test_composite (
  first_key integer,
  second_key integer,
  label text,
  PRIMARY KEY (first_key, second_key)
);
CREATE TRIGGER audit AFTER INSERT OR UPDATE ON orbit_audit_test_composite
  FOR EACH ROW EXECUTE FUNCTION public.write_orbit_audit_log('label');

INSERT INTO orbit_audit_test_composite VALUES (1, 2, 'before');
UPDATE orbit_audit_test_composite SET second_key = 3, label = 'after';

SELECT is(
  (SELECT record_key FROM public.orbit_audit_logs WHERE table_name = 'orbit_audit_test_composite' AND operation = 'INSERT'),
  '{"first_key":1,"second_key":2}'::jsonb,
  'composite primary key includes both column names and values'
);
SELECT ok(
  EXISTS (
    SELECT FROM public.orbit_audit_logs
    WHERE table_name = 'orbit_audit_test_composite' AND operation = 'UPDATE'
      AND record_key = '{"first_key":1,"second_key":3}'
      AND previous_record_key = '{"first_key":1,"second_key":2}'
      AND before_data = '{"label":"before"}' AND after_data = '{"label":"after"}'
      AND actor_id IS NULL
  ),
  'compound key change records both keys and a subjectless write records NULL'
);

SAVEPOINT rolled_back_change;
INSERT INTO orbit_audit_test_composite VALUES (4, 5, 'rolled back');
ROLLBACK TO SAVEPOINT rolled_back_change;

SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE table_name = 'orbit_audit_test_composite'
   AND record_key = '{"first_key":4,"second_key":5}'),
  0::bigint,
  'rolling back a write rolls back its audit row'
);

UPDATE public.orbit_audit_logs
SET occurred_at = now() - interval '31 days'
WHERE table_name = 'orbit_audit_test_composite' AND operation = 'INSERT';

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"app_metadata":{"role":"admin"}}';
SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE table_name = 'orbit_audit_test_composite' AND operation = 'INSERT'),
  0::bigint,
  'admin cannot read an expired entry while waiting for the daily cleanup'
);
RESET ROLE;

SELECT public.prune_orbit_audit_logs();
SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE table_name = 'orbit_audit_test_composite' AND operation = 'INSERT'),
  0::bigint,
  'cleanup physically removes expired rows'
);
SELECT is(
  (SELECT count(*) FROM public.orbit_audit_logs WHERE table_name = 'orbit_audit_test_composite' AND operation = 'UPDATE'),
  1::bigint,
  'cleanup preserves recent rows'
);
SELECT ok(
  EXISTS (SELECT FROM cron.job WHERE jobname = 'orbit-audit-log-prune' AND active),
  'pg_cron schedules the cleanup'
);

SELECT * FROM finish();
ROLLBACK;
