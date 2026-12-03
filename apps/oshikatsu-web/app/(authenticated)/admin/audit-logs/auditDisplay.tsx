import { PendingLink } from "@/components/ui/PendingLink";
import { auditLinkClass } from "./auditLinkStyles";
import { auditOperationLabel, auditTableLabel, type AuditFilters } from "@/usecases/auditLogFilters";
import { formatAuditTime, type getAuditDetail } from "@/usecases/auditLogUsecase";

export const auditPath = "/admin/audit-logs";

type AuditEntry = NonNullable<Awaited<ReturnType<typeof getAuditDetail>>>;

export function auditUrl(path: string, filters: AuditFilters, page = filters.page): string {
  const query = new URLSearchParams();
  for (const key of ["actor", "operation", "table", "start", "end"] as const) {
    if (filters[key]) query.set(key, filters[key]);
  }
  if (page > 1) query.set("page", String(page));
  return query.size ? `${path}?${query}` : path;
}

export function AuditEntryTitle({ entry }: { entry: Pick<AuditEntry, "operation" | "table"> }) {
  return <>{auditTableLabel(entry.table)}の{auditOperationLabel(entry.operation)}</>;
}

export function AuditEntryTime({ value }: { value: string }) {
  return <time dateTime={value} className="tabular-nums">{formatAuditTime(value)}</time>;
}

export function AuditEntryTargets({ targets, showLinks = false }: { targets: AuditEntry["targets"]; showLinks?: boolean }) {
  if (!targets.length) return null;
  return (
    <ul className="break-words text-sm">
      {targets.map(({ key, type, entity }) => (
        <li key={key} className="py-0.5">
          {showLinks && entity?.href ? (
            <PendingLink href={entity.href} prefetch={false} feedback="global" className={auditLinkClass}>
              {entity.name}を編集
            </PendingLink>
          ) : entity?.name ?? `削除済みの${type}`}
        </li>
      ))}
    </ul>
  );
}
