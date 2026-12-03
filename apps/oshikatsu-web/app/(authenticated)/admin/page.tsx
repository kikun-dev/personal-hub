import { requireOrbitEditorSession } from "@/lib/requireOrbitEditor";
import { Card } from "@/components/ui/Card";
import { PendingLink } from "@/components/ui/PendingLink";

const sections = [
  {
    href: "/admin/members",
    title: "メンバー",
    subject: "メンバー",
  },
  {
    href: "/admin/events",
    title: "イベント",
    subject: "イベント",
  },
  {
    href: "/admin/songs",
    title: "楽曲",
    subject: "楽曲",
  },
  {
    href: "/admin/releases",
    title: "リリース",
    subject: "リリース作品",
  },
  {
    href: "/admin/lives",
    title: "ライブ",
    subject: "ライブ・公演",
  },
];

export default async function AdminPage() {
  const { isAdmin } = await requireOrbitEditorSession();
  const pageTitle = isAdmin ? "管理" : "編集";
  const actions = isAdmin ? "追加・編集・削除" : "追加・編集";

  return (
    <div className="space-y-6">
      <h1 className="text-xl font-bold text-foreground">{pageTitle}</h1>
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {sections.map((section) => (
          <PendingLink
            key={section.href}
            href={section.href}
            feedback="global"
          >
            <Card className="transition-colors hover:bg-surface-subtle">
              <h2 className="font-medium text-foreground">{section.title}{pageTitle}</h2>
              <p className="mt-1 text-sm text-foreground-secondary">
                {section.subject}の{actions}を行います
              </p>
            </Card>
          </PendingLink>
        ))}
        {isAdmin && (
          <PendingLink href="/admin/audit-logs" feedback="global">
            <Card className="transition-colors hover:bg-surface-subtle">
              <h2 className="font-medium text-foreground">操作履歴</h2>
              <p className="mt-1 text-sm text-foreground-secondary">直近30日間の変更を確認します</p>
            </Card>
          </PendingLink>
        )}
      </div>
    </div>
  );
}
