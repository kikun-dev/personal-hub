"use client";

import { useRouter } from "next/navigation";
import { useTransition, type SubmitEvent } from "react";
import { Button } from "@/components/ui/Button";
import { PendingLink } from "@/components/ui/PendingLink";
import { auditOperationLabels, auditTableLabels, type AuditFilters } from "@/usecases/auditLogFilters";
import { auditLinkClass } from "./auditLinkStyles";

const fieldClass = "min-h-10 w-full min-w-0 rounded-lg border border-border-strong bg-background px-3 text-sm focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus-ring";

export function AuditFilterForm({ action, filters, actorOptions }: {
  action: string;
  filters: AuditFilters;
  actorOptions: { id: string; name: string }[];
}) {
  const router = useRouter();
  const [isPending, startTransition] = useTransition();

  function handleSubmit(event: SubmitEvent<HTMLFormElement>) {
    event.preventDefault();
    if (isPending) return;

    const query = new URLSearchParams();
    for (const [name, value] of new FormData(event.currentTarget)) {
      if (typeof value === "string" && value) query.set(name, value);
    }
    startTransition(() => router.push(query.size ? `${action}?${query}` : action));
  }

  return (
    <form action={action} method="get" onSubmit={handleSubmit} aria-label="履歴の絞り込み" className="space-y-4 rounded-lg border border-border-subtle p-4">
      <fieldset disabled={isPending} className="min-w-0 space-y-4">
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
            <Button type="submit" aria-busy={isPending} className="inline-flex min-h-11 min-w-28 items-center justify-center gap-2">
              {isPending && <span aria-hidden="true" className="size-3 shrink-0 animate-spin rounded-full border-2 border-current border-t-transparent motion-reduce:hidden" />}
              {isPending ? "絞り込み中" : "絞り込む"}
            </Button>
            <PendingLink href={action} feedback="global" className={auditLinkClass}>解除</PendingLink>
          </div>
        </div>
      </fieldset>
      <span role="status" className="sr-only">{isPending ? "操作履歴を絞り込んでいます" : ""}</span>
      {filters.invalidPeriod && <p role="alert" className="text-sm text-danger-text">開始日と終了日を確認してください。開始日は終了日以前に指定できます。</p>}
    </form>
  );
}
