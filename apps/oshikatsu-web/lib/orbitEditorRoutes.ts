const CONTENT_ROOT = /^(?:\/admin\/(?:members|events|songs|releases|lives))$/;
const CONTENT_FORM = /^\/(?:admin\/(?:members|events|songs|releases|lives)|people|venues|spots|wiki)\/(?:new|[^/]+\/edit)$/;
const SETLIST_FORM = /^\/lives\/[^/]+\/performances\/[^/]+\/setlist\/edit$/;

export function isOrbitEditorRoute(pathname: string): boolean {
  const path = pathname.replace(/\/$/, "");
  return path === "/admin" ||
    CONTENT_ROOT.test(path) ||
    CONTENT_FORM.test(path) ||
    SETLIST_FORM.test(path);
}
