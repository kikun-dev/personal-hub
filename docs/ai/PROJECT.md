# personal-hub（正典ドキュメント）

## 1. ビジョン

personal-hub は、日常生活を支える複数アプリを統合する
個人専用のプラットフォームである。

主目的は収益化ではなく、
長期的に自分が使い続けられる基盤を構築すること。

保守性・拡張性・読みやすさを重視する。

---

## 2. アプリ構成（技術名 → ブランド名）

- household-web → Ledger（家計管理）
- oshikatsu-web → Sakalog（坂道グループの情報と推し活の記録アーカイブ。内部コード名・DB prefix は orbit のまま）
- tasks-web → Flow（タスク管理）

すべて Next.js ベースの Web アプリとして構成する。

---

## 3. 現在の技術スタック

- OS：Windows 11 + WSL2（Ubuntu）
- Node：24（.nvmrc にて固定）
- フロントエンド：Next.js 16（App Router） + TypeScript + Tailwind CSS 4
- パッケージ管理：pnpm（workspaces）
- データベース + 認証：Supabase（PostgreSQL + Google OAuth + RLS）
  - **oshikatsu-web と household-web は同一 Supabase プロジェクトを共有**（`orbit_` prefix によるテーブル名前空間分離。ADR 0005）。Vercel のデプロイのみ別プロジェクトで、両 URL を Supabase の Auth に登録している
  - ローカル開発：Docker + Supabase CLI ローカルスタック（oshikatsu-web、ADR 0012。`docs/ops/local-supabase.md`）
- 状態管理：ライブラリなし（Server Components + useState + URL params）
- チャート：recharts（household-web で導入済み）
- Markdown レンダリング：react-markdown + remark-gfm（oshikatsu-web の Wiki で導入済み、ADR 0011）
- リポジトリ：GitHub（private）
- CI：GitHub Actions（各アプリ配下の変更時に typecheck / lint / unit test（純関数・Vitest）/ build。oshikatsu-web は component test（jsdom・Testing Library）と migration の db-verify も実行）
- デプロイ：Vercel（household-web / oshikatsu-web）
- IDE：VS Code（Remote WSL）

---

## 4. モノレポ構成

```
personal-hub/
  apps/
    household-web/        ← Ledger（実装済み・デプロイ済み）
    oshikatsu-web/        ← Orbit（継続実装中）
    tasks-web/            ← Flow（未着手）
  packages/
    supabase/             ← @personal-hub/supabase（認証・DB クライアント共有）
  docs/
    ai/                   ← AI向けドキュメント
    advisor/              ← 外部/全体レビューと改善計画
    decisions/            ← ADR（設計判断記録）
  rules/                  ← プロジェクトルール
  .github/                ← Issue/PRテンプレート、CI
  CLAUDE.md
```

- 各アプリは独立した Next.js アプリとして存在する
- `packages/supabase` は認証・DB クライアントの共有パッケージ（PR #26 で導入済み）
- Supabase の生成型（Database型）は `packages/supabase/src/database.types.ts`。
  スキーマ変更後は `npx --yes supabase@2.122.1 login` 済みの状態で `pnpm --filter @personal-hub/supabase gen:types` を実行して再生成する

---

## 5. household-web（Ledger）の現状

### 機能
- **支出記録**（支出のみ。収入は管理しない）
- **推し活モード**（通常支出と推し活支出を切り替え可能）
  - 推し活時はカテゴリ不要、代わりにグループ名 + 活動タイプを指定
  - グループ名：乃木坂46, 櫻坂46, 日向坂46, その他（固定選択式）
  - 活動タイプ：11種類（ライブ・コンサート、グッズ購入 等）
- **ダッシュボード**（月次サマリー + 取引一覧）
- **取引編集・削除**
- **Google ログイン**

### アーキテクチャ（3層）
```
app/（UI層）→ usecases/（UseCase層）→ repositories/（Data層）
                                         ↓
                                    Supabase (PostgreSQL)
```

### DB テーブル
- `transactions` — 取引（type は常に "expense"、category_id は nullable）
- `categories` — カテゴリ（システムデフォルト + ユーザーカスタム）
- `payment_methods` — 支払い方法（現金, クレカ×3, QR決済, 口座振替, その他）

### 支払い方法
現金, クレカ(三井住友NL), クレカ(楽天), クレカ(ヨドバシ), QR決済, 口座振替, その他

---

## 6. oshikatsu-web（Sakalog）の現状

### 主な機能
- **トップページ**（Daily Story: 今日の予定 + 過去の同日 + 次の予定 + 最近の参加記録 + 日付から探す）
  - 通常イベント、誕生日、ライブ公演日、リリース日、MV/関連動画の配信日を集約表示する
  - 日次系のライブは公演（performance）単位で扱い、ライブ詳細へのリンクに選択日（`date`）と該当公演（`performance`）の context を引き継ぐ
  - Calendarはsemantic HTML table + native date linkを使い、today / selected / event summaryをaccessible nameへ集約する。月移動・日付選択・戻り導線ではfocusを探索文脈内へ維持する
- **メンバー一覧**（カードグリッド + グループ/ステータスフィルター）
- **メンバー詳細**（プロフィール + グループ履歴 + 来歴 + 参加楽曲 + シングル別選抜ポジション）
- **楽曲/リリース管理**（リリース中心モデル、クレジット、参加メンバー、センター、フォーメーション、MV、関連動画、衣装）
  - 楽曲は「参加メンバーのみ」「参加メンバー＋センター」「完全なフォーメーション」を段階的に登録でき、フォーメーション未解禁でも参加メンバーとセンターを保持できる（Issue #427）
- **ライブ/会場/セットリスト管理**（公演、出演メンバー、披露メンバー、披露タイプ）
  - セットリストの楽曲項目は登録済みの `orbit_tracks` 選択を必須とする。`song_title` はread互換のためDB列に残すが、write側では使用しない（Issue #422 / PR #428）
  - フォーメーション入力は楽曲管理と同じ操作モデル（列人数 / 割当人数 / 候補選択 / ドラッグ・キーボード並べ替え）。割当候補は披露メンバーに限り、センターは披露メンバー欄から指定する（Issue #423）
  - 「オリメン」で楽曲参加メンバーを一括反映できる。反映対象は オリメン ∩ 公演の出演可能メンバー（ロスター − 休演）で、公演日時点の未加入・卒業も除外し、件数と理由を項目内へ表示する（Issue #424）
  - 有効な `date` + `performance` context 付きのライブ詳細は「この公演」→「次の公演」→ツアー全体の順に表示し、元の日付へ戻る導線を持つ。直接訪問または不正な context では日付や公演を推測せず fallback 表示にする
  - 参戦記録は該当公演 context 内の独立した submodule として近接表示する。fallback carouselでは可視公演だけをkeyboard対象にし、参戦記録のfull formはactive公演でだけ展開する
- **制作陣管理**（人物マスタ、担当 role、担当楽曲一覧）
- **聖地マップ**（活動で訪れた場所の登録・地図表示・スポット詳細・写真）
  - スポットは出来事（グループ・種別・サブ種別・出典FK・メンバー・リンク・メモ）を1件以上持ち、単一カテゴリは持たない（ADR 0010 追記）
  - 絞り込みは 種別/都道府県 の select（URL同期）+ スポット名・サブ種別・メンバー名の横断テキスト検索（URL非同期、楽曲一覧と同方式）
  - 一覧の行クリックで地図移動、スポット名/InfoWindow から詳細ページへ（#292 案A）
  - 写真は Supabase Storage（`spot-photos` バケット）へアップロードし、`orbit_spot_photos.image_path` に object path を保持
  - 場所登録は Places Autocomplete（Places API New）、地図表示は Google Maps JS API + `@vis.gl/react-google-maps`（`GoogleMapsProvider` で language=ja / region=JP 固定）
- **Wiki**（参照用の静的ページ集。Markdown、管理画面から作成・編集）
- **管理画面**（メンバー/イベント/制作陣/リリース/楽曲/ライブ/会場/スポット/Wiki CRUD）
  - メンバー画像は Supabase Storage へアップロードし、`orbit_members.image_url` には object path を保持
  - 来歴はイベント管理で `is_member_history` を付与して管理（メンバー画面側での来歴入力は廃止）
- **Google ログイン**

### アーキテクチャ（3層）
household-web と同パターン。Repository に `userId` パラメータなし（グローバルデータ）。

### 閲覧導線の運用メモ
- 認証ガードは `proxy.ts` 側に集約する
- 閲覧系は read model 経由で取得し、`SUPABASE_SERVICE_ROLE_KEY` がある環境では shared cache を有効化する
- キーがない環境ではセッション付き server client にフォールバックし、機能優先で動作させる
- Top はbounded read modelで月 / 選択日 / 過去同日 / 次の予定を用途別に取得し、global readと認証付きRecent Attendanceを並列composeする。shared cacheのkey / tag / hit contractはunit testで固定する
- 公開一覧は `findAll` とは別に public list DTO を使い、一覧表示に不要な join を避ける
- メンバー/楽曲の一覧は、グループ絞り込みなしのとき `usecases/groupListSections.ts`（`createMemberSections` / `createSongSections`）でグループ別セクションに整形し、`GroupSectionHeading` + `*SectionList` / `*Grid` で表示する。グループ絞り込み時はフラットな `*Grid` にフォールバックする
- リリース一覧はグループ別セクションではなく、リリース日降順のフラット表示を基本とする
- 更新系は `updateTag` で `orbit:*` の top / list / detail tag を即時失効する

### 管理導線の運用メモ
- 編集対象本体はページ側の `createClient()` で取得し、即時性を優先する
- 候補マスタは `readOrbitAdminData.ts` 経由で取得し、共有可能なものだけ shared cache に載せる
- 管理フォームでは `findAll` / `findById` の重い payload を流用せず、option DTO を使う
- 制作陣更新は `people` だけでなく、関連する楽曲/リリース詳細キャッシュも失効する

### 楽曲/リリース管理の運用メモ
- 選抜/アンダー/期別と列は楽曲ラベル・フォーメーションから導出する。センターだけは導出せず、`orbit_track_members.is_center` を正典とする（ADR 0007の2026-07-24改訂 / Issue #426）
- フォーメーションは任意。存在する場合は、全列のメンバー集合と楽曲参加メンバー集合の完全一致をDB側で強制する。センターは参加メンバー内の最大2人で、フォーメーションがある場合のみ1列目に含まれる必要がある
- 楽曲の作成/更新は `create_track_with_relations_v2` / `update_track_with_relations_v2` が参加メンバー・センター・フォーメーションを同一トランザクションで保存する
- 楽曲参加メンバーは、その楽曲の初出リリース（最も古い非nullのリリース日を持つ紐づきリリース。同日はリリースIDでタイブレーク）の参加メンバーから選ぶ。アルバム・再録など後続リリースの参加者は候補に含めない。不変条件は `楽曲参加メンバー ⊆ 初出リリース参加メンバー`（完全一致は要求しない）（ADR 0007の2026-07-26再改訂 / Issue #427）
- 初出リリースはDBへ明示保持せず、`pickFirstDatedRelease`で都度導出する。不変条件は楽曲のcreate/updateに加え、リリースのcreate/update/deleteでもDB由来factを使ってmutation前に強制する。新規リリースと既存の最古日が同じ場合だけ、ID未確定のため同日の全候補へ部分集合条件を要求する（ADR 0007の2026-07-28追記 / Decision #432 / Issue #448）
- `orbit_release_members` はリリース全体の参加者・休業情報として独立管理し、楽曲参加メンバーの和集合から自動導出しない
- リリース×メンバーで手動保持する選抜ポジション情報は、福神/休業中 overlay に限定する
- 櫻坂46 1st〜5th Single の櫻エイト期は、`label = title` の代表トラックを基準に特別ルールで導出する
- 休業中は参加登録を保持したまま、リリース詳細の表示・人数集計から除外する
- 関連動画は `dance_practice` / `call` を保持する。`dance_practice` は櫻坂46では「Dance Practice」、日向坂46では「ひなリハ」と表示し、乃木坂46では表示対象外にする

### セットリスト編集の運用メモ
- フォーメーション列の編集UIと列操作は `components/admin/formation/FormationRowsEditor.tsx` / `lib/formationRows.ts` を楽曲管理と共有する（Issue #423）
- 保存境界（`validateSetlist`）で「列人数 == 割当人数」「フォーメーションがある場合は配置集合 == 披露メンバー集合」「センターは披露メンバー内の最大2人、フォーメーションがある場合は1列目」を検証する
- 「オリメン」反映の判定は Server Action 内で完結させ、在籍履歴・ロスター・休演・公演日はすべてDBから取得し直す。クライアントから分類を受け取らない（Issue #424）
- 除外理由は 未加入 → 卒業 → 休演 → ロスター外 の優先順位で1つだけ割り当て、件数の合計が重複しないようにする
- 反映は非同期のため、対象項目の楽曲変更・手動編集は進行中の操作をキャンセルする。保存と反映は相互に排他とし、requestId が一致しない応答は常に破棄する（`usecases/originalMemberOperation.ts`）

### 主要DBテーブル（`orbit_` プレフィクス）

既存41テーブルの `created_by` / `updated_by` は DB トリガーが認証主体の UUID を記録する。既存行の操作者は NULL のまま移行する。認証主体がない場合は今回の操作者を NULL とし、記録済みの作成者はアカウントが削除されても保持する。

- `orbit_groups` — グループ（successor_id で改名関係）
- `orbit_members` / `orbit_member_groups` / `orbit_member_sns` — メンバープロフィール、所属履歴、SNS
- `orbit_group_penlight_colors` — グループ別サイリウム色候補
- `orbit_event_types` / `orbit_events` / `orbit_event_groups` / `orbit_event_members` — イベント、グループ/メンバー紐づけ、来歴兼用イベント
- `orbit_people` — 制作陣マスタ
- `orbit_releases` / `orbit_release_tracks` / `orbit_release_members` / `orbit_release_bonus_videos` — リリース本体、収録曲、参加メンバー、特典映像
- `orbit_release_member_positions` — リリース×メンバーの選抜ポジション overlay（福神/休業中）
- `orbit_tracks` / `orbit_track_credits` / `orbit_track_members` / `orbit_track_formations` / `orbit_track_formation_rows` / `orbit_track_formation_members` / `orbit_track_mvs` / `orbit_track_videos` / `orbit_track_costumes` — 楽曲、クレジット、参加メンバー（センターの正典）、フォーメーション、MV、関連動画、衣装
- `orbit_venues` — 会場マスタ
- `orbit_lives` / `orbit_live_performances` / `orbit_live_performer_groups` / `orbit_live_performer_members` / `orbit_live_performance_absences` — ライブ、公演、出演/休演情報
- `orbit_setlist_items` / `orbit_setlist_item_members` — セットリスト、披露メンバー
- `orbit_live_attendances` — ライブ参加記録（**ユーザー別データ**。本人のみ読み書き、ADR 0009）
- `orbit_spots` / `orbit_spot_appearances` / `orbit_spot_appearance_members` / `orbit_spot_photos` / `orbit_spot_source_subtypes` — 聖地スポット、出来事（グループ・種別・サブ種別・出典FK: track/video/event/live）、出来事×メンバー、写真、サブ種別マスタ（ADR 0010。スポット単一カテゴリは持たず、種別は出来事側で表現する）
- `orbit_wiki_pages` — Wiki的静的ページ集（オーディション関係・持ち物リスト・外部リンク集等。slug/title/body_markdown/sort_order。#313 で閲覧、#314 で管理画面からの作成・編集・削除を追加）
- `orbit_audit_logs` — 共有40テーブルの30日操作ログ。管理者のみ参照できる。本人限定のライブ参加記録は対象外。

### 操作ログ（#495）

- 行トリガーが作成・更新・削除を同じトランザクションに記録する。操作者の UUID は Auth アカウント削除後も残る。認証主体がない場合は NULL。
- `record_key` は列名と値の JSONB で、複合主キーにも対応する。`entity_refs` は業務上の親への参照を保持し、既存行の付け替え時は移動元と移動先を記録する。
- 変更前後の値はテーブルごとの許可リストから取得する。URL・メディアパス・自由記述の変更は `changed_fields` で確認できる。
- 管理者用の参照範囲は直近30日。pg_cron が毎日期限切れを削除する。バックアップと復元手順は [バックアップ運用](../ops/backup-restore.md) を参照。
- イベント、メンバー、ライブ・公演・セットリスト、スポット、リリース、楽曲では、保存時に関連行の差分を反映する。既存行を更新する場合は行 ID と作成者を保持する。グループ色を含むこれらの関連行の編集は、同じトランザクション内で親の最終更新者に反映する。
- リリース本体・関連行・選抜ポジションは同じトランザクションで保存する。失敗時には元のデータと操作ログをともにロールバックする。
- リリースと楽曲の双方から扱う収録曲リンクは、両者の最終更新者に反映する。曲順や楽曲のフォーメーション枠を入れ替えても、同じ関連行の ID と作成者を保持する。楽曲動画は URL や種別を変更しても ID を維持するため、スポットからの参照を保持できる。
- 共有の参照マスタと、本人限定のライブ参加記録からは親の最終更新者を更新しない。

### 入力代行後の確認（#497）

1. 管理者は「管理」→「操作履歴」を開く。専用アカウントの表示名と作業日で絞り込み、必要に応じて操作種別と対象データ種別を指定する。日付・時刻は日本時間で表示する。
2. 「変更内容を見る」で記録済みの前後値を比較する。URL や自由記述など監査基盤で値を保持しない項目は、変更項目名を確認する。グループや参加メンバーなどの参照先は現在の名前で表示する。対象データから既存の編集画面を開いて修正する。
3. 30日経過後の作成者・最終更新者は、共有コンテンツの各編集画面にある「作成・更新情報」で確認できる。

操作者は Auth の `display_name`、`full_name`、`name` の順に表示する。削除済みのアカウントは「削除済アカウント」、認証主体の記録がない操作は「操作者不明」と表示する。UUID は照合と絞り込みに使う。migration 076 の管理者限定 RPC が表示名を返し、履歴の取得は管理者のセッションで既存 RLS を通す。

### RLS 方針

共有データは admin / viewer / editor が閲覧できる。作成・更新は admin / editor、エンティティ削除・管理・監査ログ閲覧は admin に限定する。editor の関連データ保存は対象の親を限定した RPC を使い、専用 DB ロールで関係の解除に必要な操作だけを実行する。

アプリ境界は proxy のルート制御と、ページ・Server Action の `requireOrbitEditor()` / `requireAdmin()` で認可する。共有キャッシュの service role は読み取りに使う。

ユーザー別データ（参加記録・マイページ）は admin / viewer の本人に限る。参加記録には引き続き `has_orbit_read_role() AND user_id = auth.uid()` を適用し、共有キャッシュの対象から除外する。editor のアカウント運用は [ADR 0008](../decisions/0008-orbit-admin-role-authorization.md) の #496 追記を参照。

### 今後の予定
`docs/orbit-roadmap.md` を参照。主要な設計判断は ADR 0005〜0016。
全体レビューと改善計画は `docs/advisor/007-oshikatsu-web-current-state-audit.md` を参照（第2回監査。前回は 006）。

---

## 7. 設計方針

- 可読性を最優先する
- 境界（フォーム・API・外部入力）では必ずバリデーションを行う
- UI / ドメイン / データ層の責務を明確に分離する
- 小さなPR単位で変更する
- 早すぎる最適化は行わない

---

## 8. 決定済みの設計判断（ADR）

| ADR | タイトル | 状態 |
|---|---|---|
| 0001 | 基本アーキテクチャとAI分担方針 | Accepted |
| 0002 | Supabase の採用（DB + 認証） | Accepted |
| 0003 | 状態管理方針 | Accepted |
| 0004 | チャートライブラリ（recharts）採用 | Accepted |
| 0005 | Orbit Phase 1 設計 | Accepted |
| 0006 | Orbit 閲覧導線の read cache 戦略 | Accepted |
| 0007 | Orbit 選抜ポジションと参加メンバー・フォーメーションの正典 | Accepted |
| 0008 | Orbit 認可レイヤーのオーナー限定化（app_metadata.role） | Accepted |
| 0009 | Orbit ユーザー別データ（参加記録）の導入方針 | Accepted |
| 0010 | 聖地巡礼マップの実装場所と地図ライブラリの採用 | Accepted |
| 0011 | Wiki的静的ページ集のコンテンツ管理と Markdown レンダリング | Accepted |
| 0012 | Supabase ローカル環境（Docker）の導入と migration 検証フロー | Accepted |
| 0013 | Sakalog主要閲覧ジャーニーのDaily Story方針 | Accepted |
| 0014 | テスト基盤としての Vitest 導入とテスト対象範囲 | Accepted |
| 0015 | Top routeのauth検証境界とremote call budget | Accepted |
| 0016 | authenticated shellの最大幅(1280px)とwide surfaceの扱い | Accepted |

---

## 9. 非目標（現時点ではやらないこと）

- パフォーマンス最適化の先回り実装（データ規模が問題になってから対応する）

これらは設計完了後に検討する。

### 方針を転換した項目

- ~~Docker 導入~~: 主要機能が揃い、本番 DB 直あての運用リスクが顕在化したため、
  Phase 4（運用基盤の整備）で Supabase ローカル環境として導入した
  （Issue #322 / **ADR 0012** / `docs/ops/local-supabase.md`）
- ~~テストは対象外~~: リファクタの安全性を機械的検証に頼ってきたが、ロジック退行を
  継続的に検知するため Phase 4 でテスト基盤（Vitest）を導入した（Issue #323 / ADR 0014）。
  #442 の再評価後、Sakalogでは操作密度の高いClient Componentに限り、jsdom・Testing Libraryの
  component testも追加した（Issue #450）。規約は `rules/implementation.md`「テスト」節を正とする
