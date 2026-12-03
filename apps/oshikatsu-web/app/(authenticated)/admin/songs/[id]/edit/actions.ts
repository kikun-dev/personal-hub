"use server";

import { requireAdmin } from "@/lib/requireAdmin";
import { requireOrbitEditor } from "@/lib/requireOrbitEditor";
import { createSongRepository } from "@/repositories/songRepository";
import { updateSong } from "@/usecases/updateSong";
import { deleteSong } from "@/usecases/deleteSong";
import { revalidateOrbitSongData } from "@/lib/revalidateOrbit";
import type { UpdateSongInput } from "@/types/song";
import type { ValidationError } from "@/types/errors";
import { RepositoryError } from "@/types/errors";
import {
  isDuplicateTrackNumberError,
  DUPLICATE_TRACK_NUMBER_MESSAGE,
} from "@/lib/releaseTrackErrors";
import { toRepositoryErrorLog } from "@/lib/logRepositoryError";

export async function updateSongAction(
  id: string,
  input: UpdateSongInput
): Promise<{ errors?: ValidationError[] }> {
  const supabase = await requireOrbitEditor();

  const repo = createSongRepository(supabase);

  try {
    const result = await updateSong(repo, id, input);
    if (!result.ok) {
      return { errors: result.errors };
    }

    revalidateOrbitSongData();
    return {};
  } catch (e) {
    if (e instanceof RepositoryError) {
      const errorLog = toRepositoryErrorLog(e);
      if (
        errorLog.cause?.code === "42501" &&
        errorLog.cause.message === "orbit_editor_cannot_delete_referenced_video"
      ) {
        return {
          errors: [{
            field: "_form",
            message: "スポットから参照されている動画を残して保存するか、管理者に参照の整理を依頼してください。",
          }],
        };
      }
      console.error("updateSongAction: repository error", { id, ...errorLog });
      if (isDuplicateTrackNumberError(e)) {
        return {
          errors: [{ field: "_form", message: DUPLICATE_TRACK_NUMBER_MESSAGE }],
        };
      }
      return {
        errors: [{ field: "_form", message: "楽曲が見つからないか、更新に失敗しました" }],
      };
    }
    throw e;
  }
}

export async function deleteSongAction(
  id: string
): Promise<{ error?: string }> {
  const supabase = await requireAdmin();

  const repo = createSongRepository(supabase);

  try {
    await deleteSong(repo, id);
    revalidateOrbitSongData();
    return {};
  } catch (e) {
    if (e instanceof RepositoryError) {
      return { error: "楽曲の削除に失敗しました" };
    }
    throw e;
  }
}
