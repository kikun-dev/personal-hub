import type { SupabaseClient } from "@personal-hub/supabase";
import { isAdminRole } from "./orbitRoles";
import { requireOrbitRole } from "./requireOrbitRole";

/** 削除・管理操作、および管理者専用ページの認可。 */
export async function requireAdmin(): Promise<SupabaseClient> {
  const { supabase } = await requireOrbitRole(isAdminRole);
  return supabase;
}
