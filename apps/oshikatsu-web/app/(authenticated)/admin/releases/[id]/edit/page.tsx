import { RecordAttribution } from "@/components/admin/RecordAttribution";
import { requireOrbitEditorSession } from "@/lib/requireOrbitEditor";
import { redirect, notFound } from "next/navigation";
import { createReleaseRepository } from "@/repositories/releaseRepository";
import { getRelease } from "@/usecases/getRelease";
import { ReleaseForm } from "@/components/admin/ReleaseForm";
import { DeleteButton } from "@/components/admin/DeleteButton";
import { getReleaseFormMasterData } from "@/usecases/readOrbitAdminData";
import { updateReleaseAction, deleteReleaseAction } from "./actions";
import type { CreateReleaseInput, ReleaseImageUploadInput } from "@/types/release";
import type { ValidationError } from "@/types/errors";

type EditReleasePageProps = {
  params: Promise<{ id: string }>;
};

export default async function EditReleasePage({
  params,
}: EditReleasePageProps) {
  const { supabase, isAdmin } = await requireOrbitEditorSession();
  const { id } = await params;

  const [release, { groups, members, songOptions, people }] = await Promise.all([
    getRelease(createReleaseRepository(supabase), id),
    getReleaseFormMasterData(),
  ]);

  if (!release) {
    notFound();
  }

  const initialValues: CreateReleaseInput = {
    title: release.title,
    groupId: release.groupId,
    releaseType: release.releaseType,
    numbering: release.numbering ? String(release.numbering) : "",
    releaseDate: release.releaseDate ?? "",
    artworkPath: release.artworkPath ?? "",
    artworkPersonName: release.artworkPersonName ?? "",
    participantMemberIds: release.participantMemberIds,
    memberPositions: release.memberPositions.map((position) => ({
      memberId: position.memberId,
      isFrontSpecial: position.isFrontSpecial,
      isHiatus: position.isHiatus,
    })),
    bonusVideos: release.bonusVideos.map((bonus) => ({
      id: bonus.id,
      edition: bonus.edition,
      title: bonus.title,
      description: bonus.description ?? "",
    })),
    trackLinks: release.tracks.map((track) => ({
      trackId: track.trackId,
      trackNumber: String(track.trackNumber),
    })),
  };

  async function handleSubmit(
    values: CreateReleaseInput,
    imageFile?: ReleaseImageUploadInput
  ): Promise<{ errors?: ValidationError[] }> {
    "use server";
    const result = await updateReleaseAction(id, values, imageFile);
    if (!result.errors) {
      redirect("/admin/releases");
    }
    return result;
  }

  async function handleDelete(): Promise<{ error?: string }> {
    "use server";
    const result = await deleteReleaseAction(id);
    if (!result.error) {
      redirect("/admin/releases");
    }
    return result;
  }

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <h1 className="text-xl font-bold text-foreground">リリースを編集</h1>
        {isAdmin && (
          <DeleteButton
            confirmMessage={`「${release.title}」を削除しますか？`}
            onDelete={handleDelete}
          />
        )}
      </div>
      {isAdmin && <RecordAttribution db={supabase} table="orbit_releases" id={id} />}
      <ReleaseForm
        mode="edit"
        initialValues={initialValues}
        groups={groups}
        members={members}
        tracks={songOptions}
        people={people}
        onSubmit={handleSubmit}
      />
    </div>
  );
}
