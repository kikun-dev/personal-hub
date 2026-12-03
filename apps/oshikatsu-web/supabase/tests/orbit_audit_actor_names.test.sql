BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(9);

INSERT INTO auth.users (id, email, raw_user_meta_data, deleted_at) VALUES
  ('49700000-0000-4000-8000-000000000001', 'audit-editor@example.test', '{"display_name":"  入力代行  ","full_name":"別の名前"}', NULL),
  ('49700000-0000-4000-8000-000000000002', 'audit-deleted@example.test', '{"display_name":"旧表示名"}', now()),
  ('49700000-0000-4000-8000-000000000003', 'audit-unnamed@example.test', '{}', NULL),
  ('49700000-0000-4000-8000-000000000004', 'audit-oauth@example.test', '{"full_name":"管理者名"}', NULL);

INSERT INTO public.orbit_audit_logs (actor_id, operation, table_name, record_key, entity_refs, changed_fields, occurred_at)
VALUES
  ('49700000-0000-4000-8000-000000000001', 'UPDATE', 'orbit_people', '{}', '[]', '{}', now()),
  ('49700000-0000-4000-8000-000000000002', 'UPDATE', 'orbit_people', '{}', '[]', '{}', now() - interval '31 days');

SELECT ok(NOT has_function_privilege('anon', 'public.read_orbit_audit_actor_names(uuid[],boolean)', 'EXECUTE'), 'anonymous callers have no RPC grant');
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"49700000-0000-4000-8000-000000000001","app_metadata":{"role":"editor"},"user_metadata":{"role":"admin"}}';
SELECT throws_ok($$SELECT public.read_orbit_audit_actor_names()$$, '42501', 'Sakalog admin required', 'editor cannot resolve names');
SET LOCAL request.jwt.claims = '{"sub":"49700000-0000-4000-8000-000000000001","app_metadata":{"role":"viewer"}}';
SELECT throws_ok($$SELECT public.read_orbit_audit_actor_names()$$, '42501', 'Sakalog admin required', 'viewer cannot resolve names');
SET LOCAL request.jwt.claims = '{"app_metadata":{"role":"admin"}}';
SELECT throws_ok($$SELECT public.read_orbit_audit_actor_names()$$, '42501', 'Sakalog admin required', 'an admin session requires an authenticated subject');
SET LOCAL request.jwt.claims = '{"sub":"49700000-0000-4000-8000-000000000004","app_metadata":{"role":"admin"}}';

SELECT ok(public.read_orbit_audit_actor_names(p_include_history => true) @>
  '[{"id":"49700000-0000-4000-8000-000000000001","name":"入力代行"}]', 'history includes the current display name');
SELECT ok(NOT public.read_orbit_audit_actor_names(p_include_history => true) @>
  '[{"id":"49700000-0000-4000-8000-000000000002"}]', 'actor options exclude expired logs');
SELECT is(public.read_orbit_audit_actor_names(ARRAY[
  '49700000-0000-4000-8000-000000000002', '49700000-0000-4000-8000-000000000003',
  '49700000-0000-4000-8000-000000000004', '49700000-0000-4000-8000-000000000005'
]::uuid[]), '[
  {"id":"49700000-0000-4000-8000-000000000002","name":"削除済アカウント"},
  {"id":"49700000-0000-4000-8000-000000000003","name":"表示名未設定"},
  {"id":"49700000-0000-4000-8000-000000000004","name":"管理者名"},
  {"id":"49700000-0000-4000-8000-000000000005","name":"削除済アカウント"}
]'::jsonb, 'explicit attribution IDs work after log expiry without exposing emails or deleted metadata');
SELECT is(public.read_orbit_audit_actor_names(NULL, false), '[]'::jsonb, 'a null array is empty');
SELECT throws_ok($$SELECT public.read_orbit_audit_actor_names(array_fill(auth.uid(), ARRAY[101]))$$,
  '22023', 'Too many actor IDs', 'large direct requests are rejected');

SELECT * FROM finish();
ROLLBACK;
