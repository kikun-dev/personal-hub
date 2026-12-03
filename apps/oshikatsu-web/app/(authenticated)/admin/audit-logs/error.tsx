"use client";

import { Button } from "@/components/ui/Button";
import { PendingLink } from "@/components/ui/PendingLink";

export default function AuditHistoryError() {
  return (
    <div className="mx-auto max-w-5xl space-y-4">
      <PendingLink href="/admin" feedback="global" className="inline-flex min-h-8 items-center text-sm underline underline-offset-4">
        管理に戻る
      </PendingLink>
      <h1 className="text-xl font-bold">操作履歴を読み込めませんでした</h1>
      <p role="alert" className="text-sm text-foreground-secondary">ページを再読み込みすると、現在の絞り込み条件で再試行できます。</p>
      <Button onClick={() => window.location.reload()}>再読み込み</Button>
    </div>
  );
}
