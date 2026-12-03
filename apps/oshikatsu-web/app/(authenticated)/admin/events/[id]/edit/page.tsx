import { RecordAttribution } from "@/components/admin/RecordAttribution";
import { requireOrbitEditorSession } from "@/lib/requireOrbitEditor";
import { redirect, notFound } from "next/navigation";
import { createEventRepository } from "@/repositories/eventRepository";
import { EventForm } from "@/components/admin/EventForm";
import { DeleteButton } from "@/components/admin/DeleteButton";
import { getEventFormMasterData } from "@/usecases/readOrbitAdminData";
import { updateEventAction, deleteEventAction } from "./actions";
import type { UpdateEventInput } from "@/types/event";
import type { ValidationError } from "@/types/errors";

type EditEventPageProps = {
  params: Promise<{ id: string }>;
};

export default async function EditEventPage({
  params,
}: EditEventPageProps) {
  const { supabase, isAdmin } = await requireOrbitEditorSession();
  const { id } = await params;

  const [event, { eventTypes, groups, members }] = await Promise.all([
    createEventRepository(supabase).findById(id),
    getEventFormMasterData(),
  ]);

  if (!event) {
    notFound();
  }

  const initialValues: UpdateEventInput = {
    eventTypeId: event.eventTypeId,
    title: event.title,
    description: event.description,
    date: event.date,
    endDate: event.endDate ?? "",
    startTime: event.startTime ?? "",
    venue: event.venue ?? "",
    url: event.url ?? "",
    isMemberHistory: event.isMemberHistory,
    groupIds: event.groupIds,
    memberIds: event.memberIds,
  };

  async function handleSubmit(
    values: UpdateEventInput
  ): Promise<{ errors?: ValidationError[] }> {
    "use server";
    const result = await updateEventAction(id, values);
    if (!result.errors) {
      redirect("/admin/events");
    }
    return result;
  }

  async function handleDelete(): Promise<{ error?: string }> {
    "use server";
    const result = await deleteEventAction(id);
    if (!result.error) {
      redirect("/admin/events");
    }
    return result;
  }

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <h1 className="text-xl font-bold text-foreground">イベントを編集</h1>
        {isAdmin && (
          <DeleteButton
            confirmMessage={`「${event.title}」を削除しますか？`}
            onDelete={handleDelete}
          />
        )}
      </div>
      {isAdmin && <RecordAttribution db={supabase} table="orbit_events" id={id} />}
      <EventForm
        mode="edit"
        initialValues={initialValues}
        eventTypes={eventTypes}
        groups={groups}
        members={members}
        onSubmit={handleSubmit}
      />
    </div>
  );
}
