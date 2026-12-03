import Link from "next/link";
import { Card } from "@/components/ui/Card";
import { Button } from "@/components/ui/Button";
import { getSessionRole, canEditOrbitContent } from "@/lib/getSessionRole";
import { getWikiPagesData } from "@/usecases/readOrbitWikiData";

export default async function WikiPage() {
  const pages = await getWikiPagesData();
  const role = await getSessionRole();
  const canEditContent = canEditOrbitContent(role);

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <h1 className="text-xl font-bold text-foreground">Wiki</h1>
        {canEditContent && (
          <Link href="/wiki/new">
            <Button>ページを追加</Button>
          </Link>
        )}
      </div>

      {pages.length === 0 ? (
        <p className="py-12 text-center text-sm text-foreground-secondary">
          ページが登録されていません
        </p>
      ) : (
        <ul className="space-y-2">
          {pages.map((page) => (
            <li key={page.id}>
              <Link href={`/wiki/${page.slug}`}>
                <Card className="transition-colors hover:border-border-strong">
                  <span className="text-sm font-semibold text-foreground">
                    {page.title}
                  </span>
                </Card>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
