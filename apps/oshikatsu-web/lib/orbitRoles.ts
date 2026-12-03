export const ORBIT_READ_ROLES = ["admin", "viewer", "editor"] as const;
export const ORBIT_CONTENT_EDIT_ROLES = ["admin", "editor"] as const;
export const ORBIT_PERSONAL_ROLES = ["admin", "viewer"] as const;

export function isAdminRole(role: unknown): boolean {
  return role === "admin";
}

export function canReadOrbitContent(role: unknown): boolean {
  return ORBIT_READ_ROLES.some((allowedRole) => allowedRole === role);
}

export function canEditOrbitContent(role: unknown): boolean {
  return ORBIT_CONTENT_EDIT_ROLES.some((allowedRole) => allowedRole === role);
}

export function canUseOrbitPersonalData(role: unknown): boolean {
  return ORBIT_PERSONAL_ROLES.some((allowedRole) => allowedRole === role);
}
