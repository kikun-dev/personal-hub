import { Button } from "@/components/ui/Button";
import { PendingLink } from "@/components/ui/PendingLink";
import { requireAdmin } from "@/lib/requireAdmin";
import { auditOperationLabels, auditTableLabels, parseAuditSearch, type AuditSearchParams } from "@/usecases/auditLogFilters";
import { getAuditHistory } from "@/usecases/auditLogUsecase";
import { AuditEntryTargets, AuditEntryTime, AuditEntryTitle, auditLinkClass, auditPath, auditUrl } from "./auditDisplay";

const fieldClass = "min-h-10 w-full min-w-0 rounded-lg border border-border-strong bg-background px-3 text-sm focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus-ring";

export default async function AuditHistoryPage({ searchParams }: { searchParams: Promise<AuditSearchParams> }) {
  const db = await requireAdmin();
  const filters = parseAuditSearch(await searchParams);
  const { rows, actorOptions, hasNext } = await getAuditHistory(db, filters);
  return (
    <div className="mx-auto max-w-5xl space-y-5">
      <header className="space-y-1">
        <PendingLink href="/admin" feedback="global" className={`${auditLinkClass} text-sm`}>管理に戻る</PendingLink>
        <h1 className="text-xl font-bold">操作履歴</h1>
        <p className="text-sm text-foreground-secondary">直近30日間の共有データの変更を確認できます。時刻は日本時間です。</p>
      </header>

      <form action={auditPath} method="get" aria-label="履歴の絞り込み" className="space-y-4 rounded-lg border border-border-subtle p-4">
        <div className="grid gap-3 sm:grid-cols-3">
          <label className="min-w-0 space-y-1 text-sm font-medium">
            <span>操作者</span>
            <select name="actor" defaultValue={filters.actor} className={fieldClass}>
              <option value="">すべて</option>
              <option value="unknown">操作者不明</option>
              {filters.actor && filters.actor !== "unknown" && !actorOptions.some(({ id }) => id === filters.actor) && (
                <option value={filters.actor}>選択した操作者</option>
              )}
              {actorOptions.map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
            </select>
          </label>
          <label className="min-w-0 space-y-1 text-sm font-medium">
            <span>操作種別</span>
            <select name="operation" defaultValue={filters.operation} className={fieldClass}>
              <option value="">すべて</option>
              {Object.entries(auditOperationLabels).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
            </select>
          </label>
          <label className="min-w-0 space-y-1 text-sm font-medium">
            <span>対象データ種別</span>
            <select name="table" defaultValue={filters.table} className={fieldClass}>
              <option value="">すべて</option>
              {Object.entries(auditTableLabels).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
            </select>
          </label>
        </div>
        <div className="grid gap-3 sm:grid-cols-[1fr_1fr_auto] sm:items-end">
          <label className="min-w-0 space-y-1 text-sm font-medium">
            <span>開始日</span>
            <input type="date" name="start" defaultValue={filters.start} className={fieldClass} />
          </label>
          <label className="min-w-0 space-y-1 text-sm font-medium">
            <span>終了日</span>
            <input type="date" name="end" defaultValue={filters.end} className={fieldClass} />
          </label>
          <div className="flex items-center gap-4">
            <Button type="submit">絞り込む</Button>
            <PendingLink href={auditPath} feedback="global" className={`${auditLinkClass} text-sm`}>解除</PendingLink>
          </div>
        </div>
        {filters.invalidPeriod && <p role="alert" className="text-sm text-danger-text">開始日と終了日を確認してください。開始日は終了日以前に指定できます。</p>}
      </form>

      <section aria-label="履歴一覧">
        {rows.length ? (
          <ul className="divide-y divide-border-subtle border-y border-border-subtle">
            {rows.map((row) => (
              <li key={row.id} className="grid min-w-0 gap-1 px-2 py-3 sm:grid-cols-[10rem_minmax(0,1fr)_auto] sm:items-start sm:gap-4">
                <div className="flex min-w-0 flex-wrap items-baseline gap-x-3 break-words text-sm text-foreground-secondary sm:block sm:space-y-1">
                  <AuditEntryTime value={row.occurredAt} />
                  <p className="min-w-0 break-words">{row.actor}</p>
                </div>
                <div className="min-w-0 space-y-0.5">
                  <p className="text-sm font-medium"><AuditEntryTitle entry={row} /></p>
                  <AuditEntryTargets targets={row.targets} />
                  {row.relatedMember && <p className="break-words text-sm">参加メンバー　{row.relatedMember}</p>}
                </div>
                <PendingLink href={auditUrl(`${auditPath}/${row.id}`, filters)} feedback="global" prefetch={false} className={`${auditLinkClass} w-fit text-sm`}>
                  変更内容を見る<span className="sr-only">（<AuditEntryTitle entry={row} />、<AuditEntryTime value={row.occurredAt} />）</span>
                </PendingLink>
              </li>
            ))}
          </ul>
        ) : !filters.invalidPeriod && (
          <p className="rounded-lg border border-border-subtle p-5 text-sm text-foreground-secondary">
            {filters.page > 1 ? "このページに操作履歴はありません。" : "条件に一致する操作履歴はありません。"}
          </p>
        )}
        {!filters.invalidPeriod && (hasNext || filters.page > 1) && (
          <nav aria-label="操作履歴のページ切り替え" className="mt-3 flex flex-wrap items-center justify-center gap-4 text-sm">
            {filters.page > 1 && <PendingLink href={auditUrl(auditPath, filters, filters.page - 1)} feedback="global" className={auditLinkClass}>前のページ</PendingLink>}
            <span aria-current="page" className="tabular-nums">{filters.page} ページ</span>
            {hasNext && <PendingLink href={auditUrl(auditPath, filters, filters.page + 1)} feedback="global" className={auditLinkClass}>次のページ</PendingLink>}
          </nav>
        )}
      </section>
    </div>
  );
}
