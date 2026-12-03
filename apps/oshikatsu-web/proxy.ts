import { type NextRequest } from "next/server";
import { createAuthProxy } from "@personal-hub/supabase/proxy";
import { isOrbitEditorRoute } from "@/lib/orbitEditorRoutes";
import { ORBIT_CONTENT_EDIT_ROLES, ORBIT_PERSONAL_ROLES, ORBIT_READ_ROLES } from "@/lib/orbitRoles";

const authConfig = {
  publicExactPaths: [],
  publicRoutes: ["/login", "/auth"],
  routeMergeMode: "replace" as const,
  // 閲覧キャッシュは RLS を通らないため、アプリ境界でロールを確認する。
  allowedRoles: [...ORBIT_READ_ROLES],
};

const updateReadSession = createAuthProxy({
  ...authConfig,
  roleGuards: [
    { paths: ["/admin"], allowedRoles: ["admin"], redirectTo: "/" },
    { paths: ["/mypage"], allowedRoles: [...ORBIT_PERSONAL_ROLES], redirectTo: "/" },
  ],
});

const updateEditSession = createAuthProxy({
  ...authConfig,
  roleGuards: [{
    paths: ["/admin", "/people", "/venues", "/spots", "/wiki", "/lives"],
    allowedRoles: [...ORBIT_CONTENT_EDIT_ROLES],
    redirectTo: "/",
  }],
});

export async function proxy(request: NextRequest) {
  const updateSession = isOrbitEditorRoute(request.nextUrl.pathname)
    ? updateEditSession
    : updateReadSession;
  return await updateSession(request);
}

export const config = {
  matcher: [
    "/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp)$).*)",
  ],
};
