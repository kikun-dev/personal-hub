import { requireOrbitEditor } from "@/lib/requireOrbitEditor";
import { Suspense } from "react";
import { createClient } from "@personal-hub/supabase/server";
import { createEventRepository } from "@/repositories/eventRepository";
import { Button } from "@/components/ui/Button";
import { Badge } from "@/components/ui/Badge";
import { PendingLink } from "@/components/ui/PendingLink";
import { TextLink } from "@/components/ui/TextLink";
import { MonthSelector } from "@/components/events/MonthSelector";
import { parseMonthParams } from "@/lib/dateParams";
import { formatDate } from "@/lib/formatters";

type AdminEventsPageProps = {
  searchParams: Promise<{ year?: string; month?: string }>;
};

export default async function AdminEventsPage({
  searchParams,
}: AdminEventsPageProps) {
  await requireOrbitEditor();
  const params = await searchParams;
  const { year, month } = parseMonthParams(params);

  const supabase = await createClient();
  const repo = createEventRepository(supabase);
  const events = await repo.findByMonth(year, month);

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <h1 className="text-xl font-bold text-foreground">イベント管理</h1>
        <PendingLink href="/admin/events/new" feedback="global">
          <Button>新規追加</Button>
        </PendingLink>
      </div>

      <div className="flex justify-center">
        <Suspense fallback={<div className="h-10" />}>
          <MonthSelector
            year={year}
            month={month}
            basePath="/admin/events"
          />
        </Suspense>
      </div>

      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <thead>
            <tr className="border-b border-border-subtle text-left">
              <th className="pb-2 pr-4 font-medium text-foreground-secondary">日付</th>
              <th className="pb-2 pr-4 font-medium text-foreground-secondary">種別</th>
              <th className="pb-2 pr-4 font-medium text-foreground-secondary">タイトル</th>
              <th className="pb-2 font-medium text-foreground-secondary">操作</th>
            </tr>
          </thead>
          <tbody>
            {events.map((event) => (
              <tr
                key={event.id}
                className="border-b border-border-subtle"
              >
                <td className="py-2 pr-4 text-foreground-secondary">
                  {formatDate(event.date)}
                </td>
                <td className="py-2 pr-4">
                  <Badge
                    label={event.eventTypeName}
                    color={event.eventTypeColor}
                  />
                </td>
                <td className="py-2 pr-4 text-foreground">
                  {event.title}
                  <span className="ml-1 text-xs text-foreground-secondary">
                    {event.groupNames.join(", ")}
                  </span>
                </td>
                <td className="py-2">
                  <TextLink
                    href={`/admin/events/${event.id}/edit`}
                    feedback="global"
                    className="text-sm"
                  >
                    編集
                  </TextLink>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      {events.length === 0 && (
        <p className="py-12 text-center text-sm text-foreground-secondary">
          この月のイベントはありません
        </p>
      )}
    </div>
  );
}
