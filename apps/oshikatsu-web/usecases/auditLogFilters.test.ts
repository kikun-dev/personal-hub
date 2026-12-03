import { describe, expect, it } from "vitest";
import { auditPeriod, parseAuditId, parseAuditSearch } from "./auditLogFilters";
import { buildAuditChanges } from "./auditLogUsecase";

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
      { field: "title", before: "旧題", after: "新題" },
      { field: "private_notes", before: "値の記録なし", after: "値の記録なし" },
      { field: "start_time", before: "未設定", after: "空欄" },
      { field: "sort_order", before: "0", after: "1" },
    ]);
  });
});
