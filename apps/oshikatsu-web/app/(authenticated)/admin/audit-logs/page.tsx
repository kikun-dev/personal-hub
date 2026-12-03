import { PendingLink } from "@/components/ui/PendingLink";
import { auditLinkClass } from "./auditLinkStyles";
import { requireAdmin } from "@/lib/requireAdmin";
import { parseAuditSearch, type AuditSearchParams } from "@/usecases/auditLogFilters";
import { getAuditHistory } from "@/usecases/auditLogUsecase";
import { AuditEntryTargets, AuditEntryTime, AuditEntryTitle, auditPath, auditUrl } from "./auditDisplay";

import { AuditFilterForm } from "./AuditFilterForm";

export default async function AuditHistoryPage({ searchParams }: { searchParams: Promise<AuditSearchParams> }) {
  const db = await requireAdmin();
  const filters = parseAuditSearch(await searchParams);
  const { rows, actorOptions, hasNext } = await getAuditHistory(db, filters);
  return (
    <div className="mx-auto max-w-5xl space-y-5">
      <header className="space-y-1">
        <h1 className="text-xl font-bold">操作履歴</h1>
        <p className="text-sm text-foreground-secondary">直近30日間の共有データの変更を確認できます。</p>
      </header>

      <AuditFilterForm
        key={auditUrl(auditPath, filters)}
        action={auditPath}
        filters={filters}
        actorOptions={actorOptions}
      />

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
                <PendingLink href={auditUrl(`${auditPath}/${row.id}`, filters)} feedback="global" prefetch={false} className={`${auditLinkClass} w-fit`}>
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
