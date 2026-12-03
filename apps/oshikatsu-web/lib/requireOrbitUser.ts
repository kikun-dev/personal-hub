import { canUseOrbitPersonalData } from "./orbitRoles";
import { requireOrbitRole } from "./requireOrbitRole";

/** 参加記録などの本人用機能に限り、admin と viewer を許可する。 */
export async function requireOrbitUser() {
  const { supabase, user } = await requireOrbitRole(canUseOrbitPersonalData);
  return { supabase, user };
}
