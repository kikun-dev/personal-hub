import type { TypedSupabaseClient } from "@personal-hub/supabase";
import { getRecordAttribution, type AuditAttributionTable } from "@/usecases/auditLogUsecase";

export async function RecordAttribution({ db, table, id }: {
  db: TypedSupabaseClient;
  table: AuditAttributionTable;
  id: string;
}) {
  let record: Awaited<ReturnType<typeof getRecordAttribution>>;
  try {
    record = await getRecordAttribution(db, table, id);
  } catch (error) {
    console.error("Failed to read Sakalog record attribution", error);
    return <p className="text-sm text-foreground-secondary">作成・更新情報を取得できませんでした。ページを再読み込みすると再試行できます。</p>;
  }
  if (!record) return null;

  return (
    <dl aria-label="作成・更新情報" className="flex flex-wrap gap-x-6 gap-y-2 rounded-lg border border-border-subtle px-4 py-3 text-sm">
      <div className="min-w-0 break-words">
        <dt className="text-xs text-foreground-secondary">作成者</dt>
        <dd>{record.createdBy}</dd>
      </div>
      <div className="min-w-0 break-words">
        <dt className="text-xs text-foreground-secondary">最終更新者</dt>
        <dd>{record.updatedBy}</dd>
      </div>
    </dl>
  );
}
