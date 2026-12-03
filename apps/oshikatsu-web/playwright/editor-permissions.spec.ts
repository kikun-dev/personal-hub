import { randomUUID } from "node:crypto";
import { expect, test, type BrowserContext } from "@playwright/test";
import { createClient, type Session } from "@supabase/supabase-js";

async function setSession(context: BrowserContext, supabaseUrl: URL, session: Session) {
  const cookieName = `sb-${supabaseUrl.hostname.split(".")[0]}-auth-token`;
  const value = `base64-${Buffer.from(JSON.stringify(session), "utf8").toString("base64url")}`;
  const chunks = value.match(/.{1,3180}/g) ?? [];
  await context.clearCookies();
  await context.addCookies(
    chunks.map((chunk, index) => ({
      name: chunks.length === 1 ? cookieName : `${cookieName}.${index}`,
      value: chunk,
      domain: "localhost",
      path: "/",
      sameSite: "Lax",
    }))
  );
}

test.describe("入力代行 editor の権限", () => {
  test.skip(process.env.E2E_LOCAL_SUPABASE !== "1", "アカウント作成は隔離ローカル Supabase 限定");
  test.use({ storageState: { cookies: [], origins: [] } });

  test("editor は共有データを編集でき、削除・個人機能・監査ログは管理権限と分離される", async ({ context, page }) => {
    test.setTimeout(60_000);
    const url = new URL(process.env.NEXT_PUBLIC_SUPABASE_URL ?? "");
    const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
    const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
    if (url.protocol !== "http:" || !["localhost", "127.0.0.1"].includes(url.hostname) || !anonKey || !serviceKey) {
      throw new Error("ローカル Supabase の URL とキーが必要です");
    }

    const authOptions = { auth: { autoRefreshToken: false, persistSession: false } };
    const service = createClient(url.href, serviceKey, authOptions);
    const userIds: string[] = [];
    const idSuffix = randomUUID();
    const originalName = `Editor E2E ${idSuffix}`;
    const revisedName = `Editor E2E 更新済み ${idSuffix}`;
    const eventTitle = `Editor E2E event ${idSuffix}`;
    const imagePath = `members/${idSuffix}/editor-test.png`;
    const png = Buffer.from(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aKz4AAAAASUVORK5CYII=",
      "base64"
    );

    async function signInAs(role: "editor" | "viewer" | "admin") {
      const email = `e2e-${role}-${idSuffix}@example.test`;
      const password = randomUUID();
      const account = await service.auth.admin.createUser({
        email,
        password,
        email_confirm: true,
        app_metadata: { role },
      });
      if (account.error) throw account.error;
      userIds.push(account.data.user.id);

      const client = createClient(url.href, anonKey!, authOptions);
      const { data, error } = await client.auth.signInWithPassword({ email, password });
      if (error) throw error;
      if (!data.session) throw new Error("テストアカウントのセッションを取得できませんでした");
      await setSession(context, url, data.session);
      return { client, userId: account.data.user.id };
    }

    try {
      const editor = await signInAs("editor");
      await page.goto("/admin");
      await expect(page.getByRole("heading", { name: "編集", exact: true })).toBeVisible();
      await page.goto("/people/new");
      await page.getByRole("textbox", { name: "名前*" }).fill(originalName);
      await page.getByRole("checkbox", { name: "作詞", exact: true }).check();
      await page.getByRole("button", { name: "登録する" }).click();
      await expect(page).toHaveURL(/\/people$/);

      const { data: created, error: readError } = await editor.client
        .from("orbit_people")
        .select("id, created_by")
        .eq("display_name", originalName)
        .single();
      if (readError) throw readError;
      expect(created.created_by).toBe(editor.userId);

      await page.goto(`/people/${created.id}/edit`);
      await expect(page.getByRole("heading", { name: "制作陣を編集" })).toBeVisible();
      await expect(page.getByRole("button", { name: "削除", exact: true })).toHaveCount(0);
      await page.getByRole("textbox", { name: "名前*" }).fill(revisedName);
      await page.getByRole("button", { name: "更新する" }).click();
      await expect(page).toHaveURL(/\/people$/);

      const forbiddenDeletion = await editor.client.from("orbit_people").delete().eq("id", created.id).select("id");
      expect(forbiddenDeletion.data ?? []).toEqual([]);
      const editorLog = await editor.client.from("orbit_audit_logs").select("id").eq("actor_id", editor.userId);
      expect(editorLog.error).toBeNull();
      expect(editorLog.data).toEqual([]);

      const type = await editor.client.from("orbit_event_types").select("id").limit(1).single();
      if (type.error) throw type.error;
      const event = await editor.client.rpc("upsert_orbit_event", {
        p_id: null,
        p_payload: { title: eventTitle, event_type_id: type.data.id, date: "2026-08-23" },
      });
      expect(event.error).toBeNull();
      const eventRead = await editor.client.from("orbit_events").select("created_by").eq("id", event.data).single();
      expect(eventRead.data?.created_by).toBe(editor.userId);

      const images = editor.client.storage.from("member-images");
      const imageUpload = await images.upload(imagePath, png, { contentType: "image/png" });
      expect(imageUpload.error).toBeNull();
      const imageOverwrite = await images.upload(imagePath, png, { contentType: "image/png", upsert: true });
      expect(imageOverwrite.error).not.toBeNull();
      await images.remove([imagePath]);
      const survivingImage = await service.storage.from("member-images").download(imagePath);
      expect(survivingImage.error).toBeNull();

      await page.goto("/mypage");
      await expect(page).toHaveURL(/\/\?error=forbidden$/);
      await page.goto("/admin/audit");
      await expect(page).toHaveURL(/\/\?error=forbidden$/);

      await signInAs("viewer");
      await page.goto("/people/new");
      await expect(page).toHaveURL(/\/\?error=forbidden$/);
      await page.goto("/mypage");
      await expect(page).toHaveURL(/\/mypage\/?$/);

      const admin = await signInAs("admin");
      await page.goto(`/people/${created.id}/edit`);
      await expect(page.getByRole("button", { name: "削除", exact: true })).toBeVisible();
      const { data: entries, error: logError } = await admin.client
        .from("orbit_audit_logs")
        .select("operation")
        .eq("table_name", "orbit_people")
        .eq("actor_id", editor.userId)
        .contains("record_key", { id: created.id });
      expect(logError).toBeNull();
      expect(entries?.map(({ operation }) => operation).sort()).toEqual(["INSERT", "UPDATE"]);
    } finally {
      await Promise.all([
        service.from("orbit_people").delete().in("display_name", [originalName, revisedName]),
        service.from("orbit_events").delete().eq("title", eventTitle),
        service.storage.from("member-images").remove([imagePath]),
      ]);
      await Promise.all(userIds.map((id) => service.auth.admin.deleteUser(id)));
    }
  });
});
