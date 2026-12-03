import { beforeEach, describe, expect, it, vi } from "vitest";
import { requireAdmin } from "./requireAdmin";
import { requireOrbitEditorSession } from "./requireOrbitEditor";
import { requireOrbitUser } from "./requireOrbitUser";

const { getUser, client } = vi.hoisted(() => {
  const getUser = vi.fn();
  return { getUser, client: { auth: { getUser } } };
});

vi.mock("@personal-hub/supabase/server", () => ({
  createClient: async () => client,
}));
vi.mock("next/navigation", () => ({
  redirect: (path: string) => {
    throw new Error(`redirect to ${path}`);
  },
}));

describe("verified Sakalog session guards", () => {
  beforeEach(() => {
    getUser.mockReset();
  });

  it("redirects unauthenticated editor requests to login", async () => {
    getUser.mockResolvedValue({ data: { user: null } });
    await expect(requireOrbitEditorSession()).rejects.toThrow("redirect to /login");
  });

  it("allows an editor to save shared data and denies admin and personal entry points", async () => {
    getUser.mockResolvedValue({ data: { user: { app_metadata: { role: "editor" } } } });
    await expect(requireOrbitEditorSession()).resolves.toEqual({ supabase: client, isAdmin: false });
    await expect(requireAdmin()).rejects.toThrow("redirect to /");
    await expect(requireOrbitUser()).rejects.toThrow("redirect to /");
  });

  it("ignores a role written by the user in user_metadata", async () => {
    const user = { app_metadata: { role: "viewer" }, user_metadata: { role: "editor" } };
    getUser.mockResolvedValue({ data: { user } });
    await expect(requireOrbitEditorSession()).rejects.toThrow("redirect to /");
    await expect(requireOrbitUser()).resolves.toEqual({ supabase: client, user });
  });

  it("retains the admin path and includes verified privileges for cleanup", async () => {
    const user = { app_metadata: { role: "admin" } };
    getUser.mockResolvedValue({ data: { user } });
    await expect(requireAdmin()).resolves.toBe(client);
    await expect(requireOrbitEditorSession()).resolves.toEqual({ supabase: client, isAdmin: true });
    await expect(requireOrbitUser()).resolves.toEqual({ supabase: client, user });
  });
});
