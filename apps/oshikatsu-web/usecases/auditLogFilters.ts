import { parseStrictYmd } from "@/lib/dateParams";

export const AUDIT_PAGE_SIZE = 25;

export const auditTableLabels = {
  orbit_events: "イベント",
  orbit_event_groups: "イベントのグループ",
  orbit_event_members: "イベントのメンバー",
  orbit_event_types: "イベント種別",
  orbit_groups: "グループ",
  orbit_group_penlight_colors: "グループのペンライトカラー",
  orbit_lives: "ライブ",
  orbit_live_performances: "公演",
  orbit_live_performance_absences: "公演の欠席者",
  orbit_live_performer_groups: "ライブの出演グループ",
  orbit_live_performer_members: "ライブの出演メンバー",
  orbit_members: "メンバー",
  orbit_member_groups: "メンバーの所属",
  orbit_member_sns: "メンバーのSNS",
  orbit_people: "制作陣",
  orbit_releases: "リリース",
  orbit_release_bonus_videos: "リリースの特典映像",
  orbit_release_member_positions: "リリースのポジション",
  orbit_release_members: "リリースの参加メンバー",
  orbit_release_tracks: "リリースの収録曲",
  orbit_setlist_items: "セットリストの項目",
  orbit_setlist_item_members: "セットリストの出演メンバー",
  orbit_setlist_item_formation_rows: "セットリストのフォーメーション列",
  orbit_setlist_item_formation_members: "セットリストのフォーメーションメンバー",
  orbit_spots: "聖地スポット",
  orbit_spot_appearances: "スポットの出来事",
  orbit_spot_appearance_members: "スポットの出来事のメンバー",
  orbit_spot_photos: "スポットの写真",
  orbit_spot_source_subtypes: "スポットの出来事の種別",
  orbit_tracks: "楽曲",
  orbit_track_costumes: "楽曲の衣装",
  orbit_track_credits: "楽曲のクレジット",
  orbit_track_formation_members: "楽曲のフォーメーションメンバー",
  orbit_track_formation_rows: "楽曲のフォーメーション列",
  orbit_track_formations: "楽曲のフォーメーション",
  orbit_track_members: "楽曲の参加メンバー",
  orbit_track_mvs: "楽曲のMV",
  orbit_track_videos: "楽曲の関連動画",
  orbit_venues: "会場",
  orbit_wiki_pages: "Wikiページ",
} as const;

export const auditOperationLabels = { INSERT: "追加", UPDATE: "更新", DELETE: "削除" } as const;

export function auditTableLabel(table: string): string {
  return Object.hasOwn(auditTableLabels, table) ? auditTableLabels[table as keyof typeof auditTableLabels] : "共有データ";
}

export function auditOperationLabel(operation: string): string {
  return Object.hasOwn(auditOperationLabels, operation) ? auditOperationLabels[operation as keyof typeof auditOperationLabels] : "操作";
}

const UUID = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
export function isAuditUuid(value: unknown): value is string {
  return typeof value === "string" && UUID.test(value);
}

export function parseAuditId(value: string): number | null {
  const id = /^[1-9]\d*$/.test(value) ? Number(value) : NaN;
  return Number.isSafeInteger(id) ? id : null;
}

export type AuditSearchParams = Record<string, string | string[] | undefined>;

export function parseAuditSearch(params: AuditSearchParams) {
  const read = (key: string) => typeof params[key] === "string" ? params[key] : "";
  const actor = read("actor");
  const operation = read("operation");
  const table = read("table");
  const start = parseStrictYmd(read("start")) ? read("start") : "";
  const end = parseStrictYmd(read("end")) ? read("end") : "";
  const page = parseAuditId(read("page"));
  return {
    actor: actor === "unknown" || isAuditUuid(actor) ? actor.toLowerCase() : "",
    operation: Object.hasOwn(auditOperationLabels, operation) ? operation : "",
    table: Object.hasOwn(auditTableLabels, table) ? table : "",
    start,
    end,
    page: page && page <= Math.floor(2_147_483_647 / AUDIT_PAGE_SIZE) ? page : 1,
    invalidPeriod: Boolean((read("start") && !start) || (read("end") && !end) || (start && end && start > end)),
  };
}

export type AuditFilters = ReturnType<typeof parseAuditSearch>;

export function auditPeriod(filters: AuditFilters) {
  const from = filters.start ? new Date(`${filters.start}T00:00:00+09:00`).toISOString() : "";
  const until = filters.end
    ? new Date(Date.parse(`${filters.end}T00:00:00+09:00`) + 86_400_000).toISOString()
    : "";
  return { from, until };
}
