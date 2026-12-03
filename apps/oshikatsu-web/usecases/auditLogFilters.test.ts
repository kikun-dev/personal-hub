import { describe, expect, it } from "vitest";
import { auditPeriod, parseAuditId, parseAuditSearch } from "./auditLogFilters";
import { auditChangeReferences, buildAuditChanges } from "./auditChanges";

describe("audit filters", () => {
  it("converts both inclusive Japanese calendar days to a half-open UTC range", () => {
    const filters = parseAuditSearch({ start: "2026-02-28", end: "2026-03-01" });
    expect(filters.invalidPeriod).toBe(false);
    expect(auditPeriod(filters)).toEqual({
      from: "2026-02-27T15:00:00.000Z",
      until: "2026-03-01T15:00:00.000Z",
    });
  });

  it("rejects invalid days and reversed periods", () => {
    expect(parseAuditSearch({ start: "2026-02-30" }).invalidPeriod).toBe(true);
    expect(parseAuditSearch({ start: "2026-03-01", end: "2026-02-28" }).invalidPeriod).toBe(true);
  });

  it("validates operators, tables, and identifiers before building a query", () => {
    expect(parseAuditSearch({ actor: "bad", operation: "TRUNCATE", table: "constructor", page: "1e3" }))
      .toMatchObject({ actor: "", operation: "", table: "", page: 1 });
    expect(parseAuditSearch({ actor: "unknown", operation: "UPDATE", table: "orbit_members", page: "2" }))
      .toMatchObject({ actor: "unknown", operation: "UPDATE", table: "orbit_members", page: 2 });
    expect(parseAuditId("9007199254740992")).toBeNull();
  });
});

describe("audit differences", () => {
  it("distinguishes missing snapshots, null, and retained values", () => {
    expect(buildAuditChanges({
      operation: "UPDATE",
      changed_fields: ["title", "private_notes", "start_time", "sort_order"],
      before_data: { title: "旧題", start_time: null, sort_order: 0 },
      after_data: { title: "新題", start_time: "", sort_order: 1 },
    })).toEqual([
      { field: "title", label: "タイトル", before: "旧題", after: "新題" },
      { field: "private_notes", label: "private_notes", before: "値の記録なし", after: "値の記録なし" },
      { field: "start_time", label: "開始時刻", before: "未設定", after: "空欄" },
      { field: "sort_order", label: "表示順", before: "0", after: "1" },
    ]);
  });
});


describe("audit reference display", () => {
  const groupId = "a0000000-0000-0000-0000-000000000001";
  const memberId = "a0000000-0000-0000-0000-000000000002";

  it("shows a release's group and format in user-facing terms and omits generated fields", () => {
    const row = {
      operation: "INSERT",
      changed_fields: ["id", "created_at", "group_id", "release_type", "title"],
      before_data: null,
      after_data: { group_id: groupId, release_type: "single", title: "君ロス" },
    };
    expect(auditChangeReferences(row)).toEqual([{ table: "orbit_groups", id: groupId }]);
    expect(buildAuditChanges(row, new Map([[`orbit_groups/${groupId}`, { name: "乃木坂46" }]]))).toEqual([
      { field: "group_id", label: "グループ", before: "—", after: "乃木坂46" },
      { field: "release_type", label: "リリース種別", before: "—", after: "シングル" },
      { field: "title", label: "タイトル", before: "—", after: "君ロス" },
    ]);
  });

  it("shows a missing prior member distinctly from the new member", () => {
    const row = {
      operation: "UPDATE",
      changed_fields: ["member_id"],
      before_data: { member_id: groupId },
      after_data: { member_id: memberId },
    };
    expect(auditChangeReferences(row)).toEqual([
      { table: "orbit_members", id: groupId },
      { table: "orbit_members", id: memberId },
    ]);
    expect(buildAuditChanges(row, new Map([[`orbit_members/${memberId}`, { name: "テストメンバー" }]]))).toEqual([
      { field: "member_id", label: "メンバー", before: "参照先が見つかりません", after: "テストメンバー" },
    ]);
  });
});
