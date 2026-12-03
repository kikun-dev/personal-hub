import { RecordAttribution } from "@/components/admin/RecordAttribution";
import { redirect, notFound } from "next/navigation";
import { requireOrbitEditorSession } from "@/lib/requireOrbitEditor";
import { getLiveDetailPageData } from "@/usecases/readOrbitLiveData";
import { getLiveFormMasterData } from "@/usecases/readOrbitAdminData";
import { SetlistEditor } from "@/components/lives/SetlistEditor";
import {
  replacePerformanceSetlistAction,
  resolveOriginalMembersAction,
} from "./actions";
import type { LivePerformance, SetlistItem, SetlistEditorItemInput } from "@/types/live";
import type { ValidationError } from "@/types/errors";
import { formatMonthDayWithWeekday } from "@/lib/formatters";

type SetlistEditPageProps = {
  params: Promise<{ id: string; performanceId: string }>;
};

// #261: セットリスト編集ビュー。参照ビュー（setlist/page.tsx）と同じデータソース
// （getLiveDetailPageData）から該当公演を取り出し、SetlistEditorItemInput へ変換して渡す。
function toSetlistEditorItem(item: SetlistItem): SetlistEditorItemInput {
  return {
    id: item.id,
    itemType: item.itemType,
    trackId: item.trackId ?? "",
    note: item.note ?? "",
    section: item.section,
    performanceStyles: item.performanceStyles,
    costumeNote: item.costumeNote ?? "",
    members: item.members.map((member) => ({
      memberId: member.memberId,
      isCenter: member.isCenter,
    })),
    formationRows: item.formationRows.map((row) => ({
      memberCount: String(row.memberCount),
      memberIds: row.members.map((member) => member.memberId),
    })),
  };
}

export default async function SetlistEditPage({ params }: SetlistEditPageProps) {
  // 編集権限をページでも確認する。保存時は Server Action でも確認する。
  const { supabase, isAdmin } = await requireOrbitEditorSession();

  const { id, performanceId } = await params;
  const live = await getLiveDetailPageData(id);
  if (!live) {
    notFound();
  }

  const performance = live.performances.find((p) => p.id === performanceId);
  if (!performance) {
    notFound();
  }

  const { songOptions } = await getLiveFormMasterData();

  const roster = live.performerMembers.map((member) => ({
    memberId: member.memberId,
    memberNameJa: member.memberNameJa,
  }));
  const rosterMemberIds = roster.map((member) => member.memberId);

  const initialItems = performance.setlistItems.map(toSetlistEditorItem);

  function formatPerformanceLabel(p: LivePerformance, fallbackIndex: number): string {
    if (!p.performanceDate && !p.venueName) {
      return `公演${fallbackIndex + 1}`;
    }
    const date = p.performanceDate ? formatMonthDayWithWeekday(p.performanceDate) : "";
    const venue = p.venueName ?? "";
    return [date, venue].filter(Boolean).join(" ");
  }

  const copySources = live.performances
    .filter((p) => p.id !== performanceId && p.setlistItems.length > 0)
    .map((p, index) => ({
      id: p.id,
      label: formatPerformanceLabel(p, index),
      items: p.setlistItems.map(toSetlistEditorItem),
    }));

  const performanceIndex = live.performances.findIndex((p) => p.id === performanceId);
  const performanceLabel = formatPerformanceLabel(performance, performanceIndex);

  async function handleSubmit(
    items: SetlistEditorItemInput[]
  ): Promise<{ errors?: ValidationError[] }> {
    "use server";
    const result = await replacePerformanceSetlistAction(
      performanceId,
      { items },
      rosterMemberIds
    );
    if (!result.errors) {
      redirect(`/lives/${id}/performances/${performanceId}/setlist`);
    }
    return result;
  }

  return (
    <div className="space-y-4">
      {isAdmin && <RecordAttribution db={supabase} table="orbit_live_performances" id={performanceId} />}
      <SetlistEditor
        live={{ id: live.id, name: live.name }}
        performanceId={performanceId}
        performanceLabel={performanceLabel}
        initialItems={initialItems}
        roster={roster}
        trackOptions={songOptions}
        copySources={copySources}
        onSubmit={handleSubmit}
        resolveOriginalMembers={resolveOriginalMembersAction}
      />
    </div>
  );
}
