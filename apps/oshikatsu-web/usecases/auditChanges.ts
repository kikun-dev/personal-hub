import type { AuditEntityTable } from "@/repositories/auditLogRepository";
import { LIVE_TYPE_LABELS, SETLIST_ITEM_TYPE_LABELS } from "@/types/live";
import { PERSON_ROLE_LABELS } from "@/types/person";
import { RELEASE_TYPE_LABELS } from "@/types/release";
import { SONG_LABEL_LABELS, SONG_VIDEO_TYPE_LABELS } from "@/types/song";
import { SPOT_SOURCE_TYPE_LABELS } from "@/types/spot";
import { isAuditUuid } from "./auditLogFilters";

export type AuditEntityRef = { table: AuditEntityTable; id: string };
type ChangeSource = { changed_fields: string[]; before_data: unknown; after_data: unknown; operation: string };

const referenceFields: Readonly<Record<string, { label: string; table: AuditEntityTable }>> = {
  artwork_person_id: { label: "アートワーク担当", table: "orbit_people" },
  director_person_id: { label: "監督", table: "orbit_people" },
  stylist_person_id: { label: "スタイリスト", table: "orbit_people" },
  person_id: { label: "制作陣", table: "orbit_people" },
  group_id: { label: "グループ", table: "orbit_groups" },
  successor_id: { label: "後継グループ", table: "orbit_groups" },
  member_id: { label: "メンバー", table: "orbit_members" },
  release_id: { label: "リリース", table: "orbit_releases" },
  track_id: { label: "楽曲", table: "orbit_tracks" },
  event_id: { label: "イベント", table: "orbit_events" },
  event_type_id: { label: "イベント種別", table: "orbit_event_types" },
  live_id: { label: "ライブ", table: "orbit_lives" },
  performance_id: { label: "公演", table: "orbit_live_performances" },
  venue_id: { label: "会場", table: "orbit_venues" },
  spot_id: { label: "聖地スポット", table: "orbit_spots" },
  subtype_id: { label: "出来事の種別", table: "orbit_spot_source_subtypes" },
};

const fieldLabels: Readonly<Record<string, string>> = {
  artwork_path: "ジャケット画像",
  appearance_id: "出来事",
  date: "日付",
  display_name: "名前",
  end_date: "終了日",
  formation_id: "フォーメーション",
  formation_row_id: "フォーメーションの列",
  item_type: "項目種別",
  is_center: "センター",
  is_front_special: "フロント特別枠",
  is_hiatus: "活動休止",
  label: "楽曲区分",
  live_type: "ライブ種別",
  name: "名称",
  name_ja: "名前（日本語）",
  numbering: "ナンバリング",
  performance_date: "公演日",
  release_date: "リリース日",
  release_type: "リリース種別",
  roles: "役割",
  setlist_item_id: "セットリストの項目",
  song_title: "楽曲名",
  sort_order: "表示順",
  source_type: "出典種別",
  start_time: "開始時刻",
  title: "タイトル",
  track_number: "曲順",
  video_id: "関連動画",
  video_type: "動画種別",
};

const valueLabels: Readonly<Record<string, Readonly<Record<string, string>>>> = {
  item_type: SETLIST_ITEM_TYPE_LABELS,
  label: SONG_LABEL_LABELS,
  live_type: LIVE_TYPE_LABELS,
  release_type: RELEASE_TYPE_LABELS,
  roles: PERSON_ROLE_LABELS,
  source_type: SPOT_SOURCE_TYPE_LABELS,
  video_type: SONG_VIDEO_TYPE_LABELS,
};

const systemFields = new Set(["id", "created_at", "updated_at", "created_by", "updated_by"]);

function ownValue<T>(record: Readonly<Record<string, T>>, key: string): T | undefined {
  return Object.hasOwn(record, key) ? record[key] : undefined;
}

function snapshotValue(snapshot: unknown, field: string): unknown {
  return snapshot !== null && typeof snapshot === "object" && !Array.isArray(snapshot)
    ? ownValue(snapshot as Record<string, unknown>, field)
    : undefined;
}

export function auditChangeReferences(row: ChangeSource): AuditEntityRef[] {
  return row.changed_fields.flatMap((field) => {
    const reference = ownValue(referenceFields, field);
    if (!reference) return [];
    return [snapshotValue(row.before_data, field), snapshotValue(row.after_data, field)]
      .filter(isAuditUuid)
      .map((id) => ({ table: reference.table, id }));
  });
}

function formatValue(value: unknown, field: string, entities: ReadonlyMap<string, { name: string }>): string {
  if (value === undefined) return "値の記録なし";
  if (value === null) return "未設定";
  if (value === "") return "空欄";
  if (typeof value === "boolean") return value ? "あり" : "なし";

  const reference = ownValue(referenceFields, field);
  if (reference && isAuditUuid(value)) {
    return entities.get(`${reference.table}/${value}`)?.name ?? "参照先が見つかりません";
  }
  if (field.endsWith("_id") && isAuditUuid(value)) return "参照先の名前を表示できません";

  const labels = ownValue(valueLabels, field);
  if (Array.isArray(value) && labels && value.every((item) => typeof item === "string")) {
    return value.map((item) => ownValue(labels, item) ?? item).join("、") || "なし";
  }
  if (typeof value === "string") return (labels && ownValue(labels, value)) ?? value;
  return JSON.stringify(value);
}

export function buildAuditChanges(row: ChangeSource, entities: ReadonlyMap<string, { name: string }> = new Map()) {
  return row.changed_fields.filter((field) => !systemFields.has(field)).map((field) => ({
    field,
    label: ownValue(referenceFields, field)?.label ?? ownValue(fieldLabels, field) ?? field,
    before: row.operation === "INSERT" ? "—" : formatValue(snapshotValue(row.before_data, field), field, entities),
    after: row.operation === "DELETE" ? "—" : formatValue(snapshotValue(row.after_data, field), field, entities),
  }));
}
