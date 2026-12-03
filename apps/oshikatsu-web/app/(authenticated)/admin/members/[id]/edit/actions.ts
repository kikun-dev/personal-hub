"use server";

import { requireAdmin } from "@/lib/requireAdmin";
import { requireOrbitEditorSession } from "@/lib/requireOrbitEditor";
import { createMemberRepository } from "@/repositories/memberRepository";
import { createMemberImageRepository } from "@/repositories/memberImageRepository";
import { updateMember } from "@/usecases/updateMember";
import { deleteMember } from "@/usecases/deleteMember";
import { uploadMemberImage } from "@/usecases/uploadMemberImage";
import { removeMemberImages } from "@/usecases/removeMemberImages";
import { revalidateOrbitMemberData } from "@/lib/revalidateOrbit";
import type { UpdateMemberInput, MemberImageUploadInput } from "@/types/member";
import type { ValidationError } from "@/types/errors";
import { RepositoryError } from "@/types/errors";

async function cleanupMemberImages(
  memberImageRepo: ReturnType<typeof createMemberImageRepository>,
  imagePaths: Array<string | null | undefined>
): Promise<void> {
  try {
    await removeMemberImages(memberImageRepo, imagePaths);
  } catch {
    // 削除失敗は本処理の結果を優先し、後続で手動回収できるようにする
  }
}

export async function updateMemberAction(
  id: string,
  input: UpdateMemberInput,
  imageFile?: MemberImageUploadInput
): Promise<{ errors?: ValidationError[] }> {
  const { supabase, isAdmin } = await requireOrbitEditorSession();

  const memberRepo = createMemberRepository(supabase);
  const memberImageRepo = createMemberImageRepository(supabase);
  let uploadedImagePath: string | null = null;

  try {
    const oldImagePath = isAdmin ? (await memberRepo.findById(id))?.imageUrl : null;
    const nextInput: UpdateMemberInput = { ...input };

    if (imageFile) {
      const uploadResult = await uploadMemberImage(memberImageRepo, {
        memberId: id,
        imageFile,
      });
      if (!uploadResult.ok) {
        return { errors: uploadResult.errors };
      }
      uploadedImagePath = uploadResult.data;
      nextInput.imageUrl = uploadedImagePath;
    }

    const result = await updateMember(memberRepo, id, nextInput);
    if (!result.ok) {
      if (isAdmin) {
        await cleanupMemberImages(memberImageRepo, [uploadedImagePath]);
      }
      return { errors: result.errors };
    }

    if (oldImagePath && oldImagePath !== nextInput.imageUrl) {
      await cleanupMemberImages(memberImageRepo, [oldImagePath]);
    }

    revalidateOrbitMemberData();
    return {};
  } catch (e) {
    if (isAdmin) {
      await cleanupMemberImages(memberImageRepo, [uploadedImagePath]);
    }

    if (e instanceof RepositoryError) {
      return {
        errors: [{ field: "_form", message: "メンバーが見つからないか、更新に失敗しました" }],
      };
    }
    throw e;
  }
}

export async function deleteMemberAction(
  id: string
): Promise<{ error?: string }> {
  const supabase = await requireAdmin();

  const memberRepo = createMemberRepository(supabase);
  const memberImageRepo = createMemberImageRepository(supabase);

  try {
    const existing = await memberRepo.findById(id);
    await deleteMember(memberRepo, id);

    await cleanupMemberImages(memberImageRepo, [existing?.imageUrl]);
    revalidateOrbitMemberData();
    return {};
  } catch (e) {
    if (e instanceof RepositoryError) {
      return { error: "メンバーの削除に失敗しました" };
    }
    throw e;
  }
}
