import Link from "next/link";
import { getVenuesPageData } from "@/usecases/readOrbitLiveData";
import { VenueTable } from "@/components/venues/VenueTable";
import { Button } from "@/components/ui/Button";
import { getSessionRole, canEditOrbitContent } from "@/lib/getSessionRole";

export default async function VenuesPage() {
  const venues = await getVenuesPageData();
  const role = await getSessionRole();
  const canEditContent = canEditOrbitContent(role);

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <h1 className="text-xl font-bold text-foreground">会場</h1>
        {canEditContent && (
          <Link href="/venues/new">
            <Button>新規追加</Button>
          </Link>
        )}
      </div>

      {venues.length === 0 ? (
        <p className="py-12 text-center text-sm text-foreground-secondary">
          会場が登録されていません
        </p>
      ) : (
        <VenueTable venues={venues} canEditContent={canEditContent} />
      )}
    </div>
  );
}
