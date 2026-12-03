import { describe, expect, it } from "vitest";
import { isOrbitEditorRoute } from "./orbitEditorRoutes";

describe("isOrbitEditorRoute", () => {
  it.each([
    "/admin",
    "/admin/events",
    "/admin/members/new",
    "/admin/songs/id/edit",
    "/admin/releases/id/edit/",
    "/admin/lives/id/edit",
    "/people/new",
    "/venues/id/edit",
    "/wiki/notes/edit",
    "/spots/id/edit",
    "/lives/id/performances/performance/setlist/edit",
  ])("recognizes %s as a content editing route", (path) => {
    expect(isOrbitEditorRoute(path)).toBe(true);
  });

  it.each([
    "/",
    "/admin/users",
    "/admin/roles/new",
    "/admin/audit",
    "/admin/events/id/delete",
    "/admin/events/id/edit/history",
    "/admin/events-archive",
    "/mypage",
    "/people",
    "/lives/id/performances/performance/setlist",
  ])("keeps %s outside the editor allowlist", (path) => {
    expect(isOrbitEditorRoute(path)).toBe(false);
  });
});
