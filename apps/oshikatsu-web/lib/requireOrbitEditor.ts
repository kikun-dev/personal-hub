import type { SupabaseClient } from "@personal-hub/supabase";
import { canEditOrbitContent, isAdminRole } from "./orbitRoles";
import { requireOrbitRole } from "./requireOrbitRole";

export async function requireOrbitEditorSession(): Promise<{
  supabase: SupabaseClient;
  isAdmin: boolean;
}> {
  const { supabase, role } = await requireOrbitRole(canEditOrbitContent);
  return { supabase, isAdmin: isAdminRole(role) };
}

/** 共有データの作成・更新用。削除と管理操作では requireAdmin を使う。 */
export async function requireOrbitEditor(): Promise<SupabaseClient> {
  const { supabase } = await requireOrbitEditorSession();
  return supabase;
}
