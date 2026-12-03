import { requireOrbitEditor } from "@/lib/requireOrbitEditor";
import { createClient } from "@personal-hub/supabase/server";
import { createMemberRepository } from "@/repositories/memberRepository";
import { listMembers } from "@/usecases/listMembers";
import { Button } from "@/components/ui/Button";
import { GroupBadge } from "@/components/ui/GroupBadge";
import { PendingLink } from "@/components/ui/PendingLink";
import { TextLink } from "@/components/ui/TextLink";

export default async function AdminMembersPage() {
  await requireOrbitEditor();
  const supabase = await createClient();
  const repo = createMemberRepository(supabase);
  const members = await listMembers(repo);

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <h1 className="text-xl font-bold text-foreground">メンバー管理</h1>
        <PendingLink href="/admin/members/new" feedback="global">
          <Button>新規追加</Button>
        </PendingLink>
      </div>

      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <thead>
            <tr className="border-b border-border-subtle text-left">
              <th className="pb-2 pr-4 font-medium text-foreground-secondary">名前</th>
              <th className="pb-2 pr-4 font-medium text-foreground-secondary">グループ</th>
              <th className="pb-2 font-medium text-foreground-secondary">操作</th>
            </tr>
          </thead>
          <tbody>
            {members.map((member) => (
              <tr
                key={member.id}
                className="border-b border-border-subtle"
              >
                <td className="py-2 pr-4">
                  <div>
                    <span className="text-foreground">{member.nameJa}</span>
                    <span className="ml-2 text-xs text-foreground-secondary">
                      {member.nameKana}
                    </span>
                  </div>
                </td>
                <td className="py-2 pr-4">
                  <div className="flex flex-wrap gap-1">
                    {member.groups.map((g) => (
                      <GroupBadge
                        key={g.id}
                        groupName={g.groupNameJa}
                        groupColor={g.groupColor}
                        generation={g.generation}
                      />
                    ))}
                  </div>
                </td>
                <td className="py-2">
                  <TextLink
                    href={`/admin/members/${member.id}/edit`}
                    prefetch={false}
                    feedback="global"
                    className="text-sm"
                  >
                    編集
                  </TextLink>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      {members.length === 0 && (
        <p className="py-12 text-center text-sm text-foreground-secondary">
          メンバーが登録されていません
        </p>
      )}
    </div>
  );
}
