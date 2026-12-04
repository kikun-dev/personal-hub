---
name: migration
description: Supabaseのmigrationファイルを追加する。「migration作って」「マイグレーション追加」「テーブル追加して」「RLS変更して」などのDB変更時に使う。採番→RLS/インデックス/RPCのチェックリスト適用→関連ドキュメント更新まで一括で行う。
argument-hint: "<DB変更の内容> [対象アプリ: oshikatsu-web(デフォルト) | household-web]"
---

# Supabase migration 追加

`apps/<app>/supabase/migrations/` に migration を追加する。Claude / Codex 共用スキル。デフォルト対象は oshikatsu-web。

## 手順

### 1. 採番と命名

- 次番号 = そのアプリの `migrations/` 内の**最大番号 + 1**（3桁ゼロ埋め）
- **欠番は再利用しない**（oshikatsu-web は 036 が欠番だが、そのままにする）
- `seeds/` は migrations とは**別採番**。データ投入は migration ではなく seeds に置く
- ファイル名: `NNN_snake_case_summary.sql`（例: `045_add_owner_role_rls.sql`）
- ファイル冒頭に目的をコメントで書く（既存 migration の `-- ====` 区切りスタイルに合わせる）

### 2. 内容チェックリスト（該当するものを必ず適用）

- **新規テーブル**:
  - `ALTER TABLE ... ENABLE ROW LEVEL SECURITY` + 4操作分のポリシーを必ず付ける
  - ポリシーは既存パターンに合わせる（グローバルデータ: SELECT は `has_orbit_read_role()` /
    書き込みは `is_orbit_admin()`（045/046 パターン）。
    **ユーザー別データ**（`user_id` 列を持つ本人専用テーブル）: 4操作とも
    `has_orbit_read_role() AND user_id = (select auth.uid())`（`047` のパターン、ADR 0009））
  - `auth.*` 関数は `(select auth.role())` 形式で書く（`008_optimize_rls_auth_calls.sql` の最適化に合わせる）
- **ポリシーの動的一括置換**（`045`/`046` の DO ブロックパターン）を行う場合:
  ユーザー別テーブル（`orbit_live_attendances` 等、ADR 0009）を対象から**必ず除外**する
- **外部キー追加**: FK 列にインデックスを付ける（`009` / `024` で欠落を後追い修正した経緯あり）
- **RPC 関数**: `SECURITY INVOKER` を基本とし、`set search_path = ''` を必ず指定する
  （`005_fix_rpc_search_path.sql` で後追い修正した経緯あり）
- **複数テーブルの一括更新**: アプリ側で逐次更新せず、トランザクション RPC にまとめる
  （`012` / `015` / `022` / `031` のパターン）
- **Storage**: バケットポリシーには bucket_id + object key prefix 制約を付ける（`014` のパターン）
- **破壊的変更（DROP / 型変更）**: ロールバック方針を PR の DB / Migration セクションに書けるよう整理しておく

### 3. 適用と検証

- **ローカルで検証**（Docker + Supabase ローカル環境。詳細は `docs/ops/local-supabase.md`）:
  `apps/oshikatsu-web` で `supabase db reset` を実行し、新しい migration を含む
  全 migration + seed がエラーなく適用されることを確認する
  （同じ検証を CI の `db-verify` ジョブが PR 上でも自動実行する）
- スキーマを変えたら Database 型（`packages/supabase/src/database.types.ts`）を再生成する:
  ローカルからは `supabase gen types --lang=typescript`（`apps/oshikatsu-web` で実行）、
  本番反映後なら `pnpm --filter @personal-hub/supabase gen:types`（要 `npx --yes supabase@3.5.0 login` 済み）
- 影響するアプリの typecheck / lint と、関連画面の手動確認を行う
- **本番へ反映**: `supabase db push --remote` は本番 DB への書き込みのため **ユーザーが実行する**
  （CI の `db-verify` が緑であることを確認してから依頼する）

### 4. 関連ドキュメントの更新（該当する場合のみ）

- 新規テーブル・テーブル構成の変更 → `docs/ai/PROJECT.md` の「主要DBテーブル」リストを更新
- PR には `.github/PULL_REQUEST_TEMPLATE.md` の「DB / Migration」セクションを必ず記載
  （ファイル名・変更点・RLS/Policy 変更・Rollback 方針）

## 完了条件

- migration が正しい採番・命名で作成され、チェックリストの該当項目が適用されている
- ローカルで適用・動作確認済み（未適用ならその旨を明示）
- 関連ドキュメントが更新されている（該当する場合）
