import { redirect } from "next/navigation";
import { createClient } from "@personal-hub/supabase/server";

/** Server Actions と保護ページは Auth サーバーで確認した app_metadata を使う。 */
export async function requireOrbitRole(isAllowed: (role: unknown) => boolean) {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect("/login");
  }

  const role: unknown = user.app_metadata.role;
  if (!isAllowed(role)) {
    redirect("/");
  }

  return { supabase, user, role };
}
