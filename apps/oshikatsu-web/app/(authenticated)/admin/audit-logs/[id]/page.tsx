import { PendingLink } from "@/components/ui/PendingLink";
import { auditLinkClass } from "../auditLinkStyles";
import { requireAdmin } from "@/lib/requireAdmin";
import { parseAuditId, parseAuditSearch, type AuditSearchParams } from "@/usecases/auditLogFilters";
import { getAuditDetail } from "@/usecases/auditLogUsecase";
import { AuditEntryTargets, AuditEntryTime, AuditEntryTitle, auditPath, auditUrl } from "../auditDisplay";

export default async function AuditDetailPage({ params, searchParams }: {
  params: Promise<{ id: string }>;
  searchParams: Promise<AuditSearchParams>;
}) {
  const db = await requireAdmin();
  const id = parseAuditId((await params).id);
  const filters = parseAuditSearch(await searchParams);
  const entry = id === null ? null : await getAuditDetail(db, id);
  return (
    <div className="mx-auto max-w-5xl space-y-5">
      <header className="space-y-1">
        <PendingLink href={auditUrl(auditPath, filters)} feedback="global" className={`${auditLinkClass} mb-2`}>操作履歴に戻る</PendingLink>
        <h1 className="text-xl font-bold">{entry ? <AuditEntryTitle entry={entry} /> : "操作履歴が見つかりません"}</h1>
        {entry && <p className="break-words text-sm text-foreground-secondary"><AuditEntryTime value={entry.occurredAt} /> · {entry.actor}</p>}
      </header>
      {entry ? (
        <>
          {entry.targets.length > 0 && (
            <section aria-labelledby="audit-target-heading" className="space-y-1">
              <h2 id="audit-target-heading" className="text-base font-semibold">対象データ</h2>
              <AuditEntryTargets targets={entry.targets} showLinks />
            </section>
          )}
          <section aria-labelledby="audit-changes-heading" className="space-y-2">
            <h2 id="audit-changes-heading" className="text-base font-semibold">変更項目</h2>
            {entry.usesCurrentNames && <p className="text-sm text-foreground-secondary">参照先は現在の名前で表示しています。</p>}
            <ul className="divide-y divide-border-subtle border-y border-border-subtle">
              {entry.changes.map(({ field, label, before, after }) => (
                <li key={field} className="grid gap-2 px-2 py-3 text-sm sm:grid-cols-[minmax(8rem,1fr)_3fr]">
                  <h3 className="min-w-0 break-words font-medium">{label}</h3>
                  <dl className="grid min-w-0 gap-2 sm:grid-cols-2 sm:gap-4">
                    <div className="min-w-0">
                      <dt className="text-xs text-foreground-secondary">変更前</dt>
                      <dd className="whitespace-pre-wrap break-words">{before}</dd>
                    </div>
                    <div className="min-w-0">
                      <dt className="text-xs text-foreground-secondary">変更後</dt>
                      <dd className="whitespace-pre-wrap break-words">{after}</dd>
                    </div>
                  </dl>
                </li>
              ))}
            </ul>
          </section>
        </>
      ) : <p className="text-sm text-foreground-secondary">保存期間を過ぎた履歴は表示できません。</p>}
    </div>
  );
}
