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

  test("editor は共有データを編集でき、削除・個人機能・監査ログは管理権限と分離される", async ({ context, page }, testInfo) => {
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
    const actorName = `入力代行 ${idSuffix.slice(0, 8)}`;
    const paginationPrefix = `Audit page ${idSuffix}`;
    const releaseTitle = `Audit release ${idSuffix}`;
    const eventTitle = `Editor E2E event ${idSuffix}`;
    const imagePath = `members/${idSuffix}/editor-test.png`;
    const png = Buffer.from(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aKz4AAAAASUVORK5CYII=",
      "base64"
    );

    async function signInAs(role: "editor" | "viewer" | "admin") {
      const email = `e2e-${role}-${randomUUID()}@example.test`;
      const password = randomUUID();
      const account = await service.auth.admin.createUser({
        email,
        password,
        email_confirm: true,
        app_metadata: { role },
        user_metadata: { display_name: role === "editor" ? actorName : role },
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
      const editorNames = await editor.client.rpc("read_orbit_audit_actor_names");
      expect(editorNames.error?.code).toBe("42501");
      const editorLog = await editor.client.from("orbit_audit_logs").select("id").eq("actor_id", editor.userId);
      expect(editorLog.error).toBeNull();
      expect(editorLog.data).toEqual([]);

      const type = await editor.client.from("orbit_event_types").select("id").limit(1).single();
      if (type.error) throw type.error;
      const group = await editor.client.from("orbit_groups").select("id").limit(1).single();
      if (group.error) throw group.error;
      const event = await editor.client.rpc("upsert_orbit_event", {
        p_id: null,
        p_payload: { title: eventTitle, event_type_id: type.data.id, date: "2026-08-23", group_ids: [group.data.id] },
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
      await page.goto("/admin/audit-logs");
      await expect(page).toHaveURL(/\/\?error=forbidden$/);

      await signInAs("viewer");
      await page.goto("/admin/audit-logs");
      await expect(page).toHaveURL(/\/\?error=forbidden$/);
      await page.goto("/people/new");
      await expect(page).toHaveURL(/\/\?error=forbidden$/);
      await page.goto("/mypage");
      await expect(page).toHaveURL(/\/mypage\/?$/);

      const pageRecords = await editor.client.from("orbit_people").insert(
        Array.from({ length: 25 }, (_, index) => ({ display_name: `${paginationPrefix} ${index}`, roles: ["lyrics"] }))
      );
      if (pageRecords.error) throw pageRecords.error;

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
      await expect(page.getByLabel("作成・更新情報").getByText(actorName, { exact: true })).toHaveCount(2);

      await page.goto("/admin");
      await page.getByRole("link", { name: /操作履歴/ }).click();
      await expect(page.getByRole("heading", { name: "操作履歴", exact: true })).toBeVisible();
      await expect(page.getByRole("link", { name: "管理に戻る" })).toHaveCount(0);
      await expect(page.getByText("時刻は日本時間です。", { exact: false })).toHaveCount(0);
      await expect(page.getByRole("link", { name: "解除" })).toHaveCSS("text-decoration-line", "none");
      await page.getByRole("combobox", { name: "操作者", exact: true }).selectOption({ label: actorName });
      await page.getByRole("combobox", { name: "対象データ種別" }).selectOption({ label: "制作陣" });
      await page.getByRole("button", { name: "絞り込む" }).click();
      await page.getByRole("link", { name: "次のページ" }).click();
      await expect(page.getByRole("navigation", { name: "操作履歴のページ切り替え" })).toContainText("2 ページ");
      await page.getByRole("combobox", { name: "操作種別" }).selectOption({ label: "更新" });
      const filteredRequest = (url: URL) => url.pathname === "/admin/audit-logs" && url.searchParams.get("operation") === "UPDATE";
      const { promise: waitForResults, resolve: releaseResults } = Promise.withResolvers<void>();
      await page.route(filteredRequest, async (route) => {
        await waitForResults;
        await route.continue();
      });
      try {
        await page.getByRole("button", { name: "絞り込む" }).click();
        await expect(page.getByRole("button", { name: "絞り込み中" })).toBeDisabled();
        await expect(page.getByRole("button", { name: "絞り込み中" })).toHaveAttribute("aria-busy", "true");
      } finally {
        releaseResults();
      }
      await expect(page.getByRole("button", { name: "絞り込む" })).toBeEnabled();
      await page.unroute(filteredRequest);
      await expect(page.getByRole("region", { name: "履歴一覧" }).getByRole("list").first().locator(":scope > li").filter({ hasText: revisedName })).toHaveCount(1);
      await expect(page.getByRole("main")).not.toContainText(editor.userId);
      await testInfo.attach("audit-history", { body: await page.screenshot({ fullPage: true }), contentType: "image/png" });
      await page.getByRole("link", { name: /変更内容を見る/ }).click();
      await expect(page.getByRole("link", { name: "操作履歴に戻る" })).toHaveCSS("text-decoration-line", "none");
      await expect(page.getByText(originalName, { exact: true })).toBeVisible();
      await expect(page.getByText(revisedName, { exact: true })).toBeVisible();
      await expect(page.getByRole("link", { name: `${revisedName}を編集` })).toHaveAttribute("href", `/people/${created.id}/edit`);
      await testInfo.attach("audit-difference", { body: await page.screenshot({ fullPage: true }), contentType: "image/png" });
      const detailPath = new URL(page.url()).pathname;
      await page.getByRole("link", { name: "操作履歴に戻る" }).click();
      await expect(page.getByRole("combobox", { name: "操作種別" })).toHaveValue("UPDATE");
      await page.getByRole("link", { name: "解除" }).click();
      await expect(page.getByRole("combobox", { name: "操作種別" })).toHaveValue("");

      await signInAs("editor");
      await page.goto(detailPath);
      await expect(page).toHaveURL(/\/\?error=forbidden$/);
      await signInAs("admin");
      await page.goto(`/admin/audit-logs?actor=${editor.userId}&table=orbit_event_groups`);
      await page.getByRole("link", { name: /変更内容を見る/ }).click();
      await expect(page.getByRole("link", { name: `${eventTitle}を編集` })).toHaveAttribute("href", `/admin/events/${event.data}/edit`);

      const [releaseGroup, releaseMember] = await Promise.all([
        admin.client.from("orbit_groups").select("id,name_ja").eq("is_catchall", false).limit(1).single(),
        admin.client.from("orbit_members").select("id,name_ja").limit(1).single(),
      ]);
      if (releaseGroup.error) throw releaseGroup.error;
      if (releaseMember.error) throw releaseMember.error;
      const release = await admin.client.from("orbit_releases").insert({
        group_id: releaseGroup.data.id, title: releaseTitle, release_type: "single", numbering: 497,
      }).select("id").single();
      if (release.error) throw release.error;
      const memberLink = await admin.client.from("orbit_release_members").insert({
        release_id: release.data.id, member_id: releaseMember.data.id,
      });
      if (memberLink.error) throw memberLink.error;

      await page.goto(`/admin/audit-logs?actor=${admin.userId}&table=orbit_releases`);
      await page.getByRole("link", { name: /変更内容を見る/ }).click();
      await expect(page.getByRole("heading", { name: "グループ", exact: true })).toBeVisible();
      await expect(page.getByText(releaseGroup.data.name_ja, { exact: true })).toBeVisible();
      await expect(page.getByText("シングル", { exact: true })).toBeVisible();
      await expect(page.getByRole("main")).not.toContainText(releaseGroup.data.id);

      await page.goto(`/admin/audit-logs?actor=${admin.userId}&table=orbit_release_members`);
      await expect(page.getByText(`参加メンバー　${releaseMember.data.name_ja}`)).toBeVisible();
      await page.getByRole("link", { name: /変更内容を見る/ }).click();
      await expect(page.getByText(releaseMember.data.name_ja, { exact: true })).toBeVisible();
      await expect(page.getByRole("main")).not.toContainText(releaseMember.data.id);

      const removed = await service.auth.admin.deleteUser(editor.userId);
      expect(removed.error).toBeNull();
      await page.goto(detailPath);
      await expect(page.getByText(/削除済アカウント/)).toBeVisible();
      await page.goto(`/people/${created.id}/edit`);
      await expect(page.getByLabel("作成・更新情報").getByText("削除済アカウント", { exact: true })).toHaveCount(2);

      await page.goto(`/admin/audit-logs?actor=${editor.userId}&start=2020-01-01&end=2020-01-02`);
      await expect(page.getByText("条件に一致する操作履歴はありません。")).toBeVisible();
    } finally {
      await Promise.all([
        service.from("orbit_people").delete().in("display_name", [originalName, revisedName]),
        service.from("orbit_people").delete().like("display_name", `${paginationPrefix}%`),
        service.from("orbit_events").delete().eq("title", eventTitle),
        service.from("orbit_releases").delete().eq("title", releaseTitle),
        service.storage.from("member-images").remove([imagePath]),
      ]);
      await Promise.all(userIds.map((id) => service.auth.admin.deleteUser(id)));
    }
  });
});
