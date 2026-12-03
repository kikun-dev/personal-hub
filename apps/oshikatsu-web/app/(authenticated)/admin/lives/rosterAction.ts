"use server";

import { requireOrbitEditor } from "@/lib/requireOrbitEditor";
import { createMemberRepository } from "@/repositories/memberRepository";
import { computeLiveRoster } from "@/usecases/computeLiveRoster";

export async function computeLiveRosterAction(
  groupIds: string[],
  date: string
): Promise<{ memberIds: string[] }> {
  const supabase = await requireOrbitEditor();

  const repo = createMemberRepository(supabase);
  const memberIds = await computeLiveRoster(repo, groupIds, date);
  return { memberIds };
}
