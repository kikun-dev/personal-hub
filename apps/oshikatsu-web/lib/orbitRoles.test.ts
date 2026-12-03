import { describe, expect, it } from "vitest";
import { canEditOrbitContent, canUseOrbitPersonalData, isAdminRole } from "./orbitRoles";

describe("Sakalog role capabilities", () => {
  it.each([
    ["admin", true, true, true],
    ["viewer", false, true, false],
    ["editor", true, false, false],
    ["owner", false, false, false],
    [null, false, false, false],
    [42, false, false, false],
  ] as const)("handles role %s", (role, canEdit, canUsePersonalData, isAdmin) => {
    expect(canEditOrbitContent(role)).toBe(canEdit);
    expect(canUseOrbitPersonalData(role)).toBe(canUsePersonalData);
    expect(isAdminRole(role)).toBe(isAdmin);
  });
});
