"use server";

import { requireAdmin } from "@/lib/requireAdmin";
import { requireOrbitEditor } from "@/lib/requireOrbitEditor";
import { createLiveRepository } from "@/repositories/liveRepository";
import { toRepositoryErrorLog } from "@/lib/logRepositoryError";
import { revalidateOrbitLiveData } from "@/lib/revalidateOrbit";
import { updateLive } from "@/usecases/updateLive";
import { deleteLive } from "@/usecases/deleteLive";
import type { UpdateLiveInput } from "@/types/live";
import type { ValidationError } from "@/types/errors";
import { RepositoryError } from "@/types/errors";

export async function updateLiveAction(
  id: string,
  input: UpdateLiveInput
): Promise<{ errors?: ValidationError[] }> {
  const supabase = await requireOrbitEditor();

  const repo = createLiveRepository(supabase);

  try {
    const result = await updateLive(repo, id, input);
    if (!result.ok) {
      return { errors: result.errors };
    }

    revalidateOrbitLiveData();
    return {};
  } catch (e) {
    if (e instanceof RepositoryError) {
      const { cause } = toRepositoryErrorLog(e);
      if (cause?.code === "42501" && cause.message === "orbit_editor_cannot_delete_performance") {
        return {
          errors: [{
            field: "_form",
            message: "削除対象の公演を残して保存するか、管理者に公演の削除を依頼してください。",
          }],
        };
      }
      return {
        errors: [{ field: "_form", message: "ライブが見つからないか、更新に失敗しました" }],
      };
    }
    throw e;
  }
}

export async function deleteLiveAction(
  id: string
): Promise<{ error?: string }> {
  const supabase = await requireAdmin();

  const repo = createLiveRepository(supabase);

  try {
    await deleteLive(repo, id);
    revalidateOrbitLiveData();
    return {};
  } catch (e) {
    if (e instanceof RepositoryError) {
      return { error: "ライブの削除に失敗しました" };
    }
    throw e;
  }
}
