import { RecordAttribution } from "@/components/admin/RecordAttribution";
import { requireOrbitEditorSession } from "@/lib/requireOrbitEditor";
import { redirect, notFound } from "next/navigation";
import { createSongRepository } from "@/repositories/songRepository";
import { getSong } from "@/usecases/getSong";
import { SongForm } from "@/components/admin/SongForm";
import { DeleteButton } from "@/components/admin/DeleteButton";
import { getSongFormMasterData } from "@/usecases/readOrbitAdminData";
import { updateSongAction, deleteSongAction } from "./actions";
import type {
  CreateSongInput,
  CreateSongVideoInput,
  Song,
  SongVideoType,
} from "@/types/song";
import type { ValidationError } from "@/types/errors";

type EditSongPageProps = {
  params: Promise<{ id: string }>;
};

function getVideoInitialValue(
  song: Song,
  type: SongVideoType
): CreateSongVideoInput {
  const video = song.videos.find((item) => item.type === type);
  return {
    id: video?.id ?? null,
    url: video?.url ?? "",
    publishedOn: video?.publishedOn ?? "",
    memo: video?.memo ?? "",
  };
}

export default async function EditSongPage({
  params,
}: EditSongPageProps) {
  const { supabase, isAdmin } = await requireOrbitEditorSession();
  const { id } = await params;

  const [song, { releases, members, people, groups }] = await Promise.all([
    getSong(createSongRepository(supabase), id),
    getSongFormMasterData(),
  ]);

  if (!song) {
    notFound();
  }

  const initialValues: CreateSongInput = {
    title: song.title,
    groupId: song.groupId,
    label: song.label ?? "",
    generation: song.generation ?? "",
    releaseLinks: song.releases.map((release) => ({
      releaseId: release.releaseId,
      trackNumber: String(release.trackNumber),
    })),
    lyricsPeople: song.credits
      .filter((credit) => credit.role === "lyrics")
      .map((credit) => credit.personName)
      .join(", "),
    musicPeople: song.credits
      .filter((credit) => credit.role === "music")
      .map((credit) => credit.personName)
      .join(", "),
    arrangementPeople: song.credits
      .filter((credit) => credit.role === "arrangement")
      .map((credit) => credit.personName)
      .join(", "),
    choreographyPeople: song.credits
      .filter((credit) => credit.role === "choreography")
      .map((credit) => credit.personName)
      .join(", "),
    // 参加メンバーの正典は orbit_track_members（ADR 0007 2026-07-24改訂）。
    // フォーメーションが未登録でも復元できる。
    participantMemberIds: song.participants.map((participant) => participant.memberId),
    formationRows: song.formationRows.map((row) => ({
      memberCount: String(row.memberCount),
      memberIds: row.members.map((member) => member.memberId),
    })),
    // センターの正典は楽曲参加メンバー（ADR 0007 2026-07-24改訂）。
    // フォーメーションが未登録でも復元できる。
    centerMemberIds: song.participants
      .filter((participant) => participant.isCenter)
      .map((participant) => participant.memberId),
    mv: {
      url: song.mv?.url ?? "",
      directorName: song.mv?.directorName ?? "",
      location: song.mv?.location ?? "",
      publishedOn: song.mv?.publishedOn ?? "",
      memo: song.mv?.memo ?? "",
    },
    videos: {
      dance_practice: getVideoInitialValue(song, "dance_practice"),
      call: getVideoInitialValue(song, "call"),
    },
    costumes: song.costumes.map((costume) => ({
      id: costume.id,
      stylistName: costume.stylistName,
      imagePath: costume.imagePath,
      note: costume.note ?? "",
    })),
    artistName: song.artistName ?? "",
    note: song.note ?? "",
  };

  async function handleSubmit(
    values: CreateSongInput
  ): Promise<{ errors?: ValidationError[] }> {
    "use server";
    const result = await updateSongAction(id, values);
    if (!result.errors) {
      redirect(`/songs/${id}`);
    }
    return result;
  }

  async function handleDelete(): Promise<{ error?: string }> {
    "use server";
    const result = await deleteSongAction(id);
    if (!result.error) {
      redirect("/admin/songs");
    }
    return result;
  }

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <h1 className="text-xl font-bold text-foreground">楽曲を編集</h1>
        {isAdmin && (
          <DeleteButton
            confirmMessage={`「${song.title}」を削除しますか？`}
            onDelete={handleDelete}
          />
        )}
      </div>
      {isAdmin && <RecordAttribution db={supabase} table="orbit_tracks" id={id} />}
      <SongForm
        mode="edit"
        initialValues={initialValues}
        groups={groups}
        releases={releases}
        members={members}
        people={people}
        onSubmit={handleSubmit}
      />
    </div>
  );
}
