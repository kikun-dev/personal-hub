import type { TypedSupabaseClient } from "@personal-hub/supabase";
import {
  auditEntityNameColumns,
  listAuditLogs,
  readAuditActorNames,
  readAuditEntities,
  readAuditLog,
  readRecordAttribution,
  type AuditEntityTable,
  type AuditLogSummary,
  type AuditListRow,
} from "@/repositories/auditLogRepository";
import { AUDIT_PAGE_SIZE, auditPeriod, auditTableLabel, isAuditUuid, type AuditFilters } from "./auditLogFilters";
import { APP_TIME_ZONE } from "@/lib/dateParams";

import { auditChangeReferences, buildAuditChanges, type AuditEntityRef } from "./auditChanges";
type EntityDisplay = { name: string; href: string | null };
export type AuditAttributionTable = AuditEntityTable;

const dateTime = new Intl.DateTimeFormat("ja-JP", {
  timeZone: APP_TIME_ZONE,
  dateStyle: "medium",
  timeStyle: "medium",
});

export function formatAuditTime(value: string): string {
  return dateTime.format(new Date(value));
}

function isObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function entityRefs(row: AuditLogSummary): AuditEntityRef[] {
  const refs: unknown[] = Array.isArray(row.entity_refs) && row.entity_refs.length
    ? row.entity_refs
    : [{ table: row.table_name, key: row.record_key }];
  return refs.flatMap((ref) => {
    if (!isObject(ref) || typeof ref.table !== "string" || !Object.hasOwn(auditEntityNameColumns, ref.table) ||
        !isObject(ref.key) || !isAuditUuid(ref.key.id)) return [];
    return [{ table: ref.table as AuditEntityTable, id: ref.key.id }];
  });
}

const editRoutes: Partial<Record<AuditEntityTable, string>> = {
  orbit_events: "/admin/events",
  orbit_lives: "/admin/lives",
  orbit_members: "/admin/members",
  orbit_people: "/people",
  orbit_releases: "/admin/releases",
  orbit_spots: "/spots",
  orbit_tracks: "/admin/songs",
  orbit_venues: "/venues",
};

function entityHref(table: AuditEntityTable, record: { id: string; slug?: string; live_id?: string }): string | null {
  if (table === "orbit_wiki_pages" && record.slug) return `/wiki/${encodeURIComponent(record.slug)}/edit`;
  if (table === "orbit_live_performances" && record.live_id) {
    return `/lives/${record.live_id}/performances/${record.id}/setlist/edit`;
  }
  const prefix = editRoutes[table];
  return prefix ? `${prefix}/${record.id}/edit` : null;
}

async function resolveEntities(db: TypedSupabaseClient, refs: AuditEntityRef[]) {
  const idsByTable = new Map<AuditEntityTable, Set<string>>();
  for (const { table, id } of refs) {
    const ids = idsByTable.get(table) ?? new Set<string>();
    ids.add(id);
    idsByTable.set(table, ids);
  }

  const entities = new Map<string, EntityDisplay>();
  await Promise.all(Array.from(idsByTable, async ([table, ids]) => {
    const records = await readAuditEntities(db, table, [...ids]);
    for (const record of records) {
      entities.set(`${table}/${record.id}`, {
        name: record.name ?? auditTableLabel(table),
        href: entityHref(table, record),
      });
    }
  }));
  return entities;
}

export function auditActorLabel(ids: ReadonlyMap<string, string>, actor: string | null): string {
  return actor ? ids.get(actor) ?? "表示名未設定" : "操作者不明";
}

function auditDisplayRow(row: AuditLogSummary, names: ReadonlyMap<string, string>, entities: ReadonlyMap<string, EntityDisplay>) {
  const targets = entityRefs(row).map(({ table, id }) => ({
    key: `${table}/${id}`,
    type: auditTableLabel(table),
    entity: entities.get(`${table}/${id}`) ?? null,
  }));
  return {
    id: row.id,
    occurredAt: row.occurred_at,
    operation: row.operation,
    table: row.table_name,
    actor: auditActorLabel(names, row.actor_id),
    targets,
  };
}

function releaseMemberReference(row: AuditListRow): AuditEntityRef[] {
  if (row.table_name !== "orbit_release_members") return [];
  const id = row.after_member_id ?? row.before_member_id;
  return isAuditUuid(id) ? [{ table: "orbit_members", id }] : [];
}

export async function getAuditHistory(db: TypedSupabaseClient, filters: AuditFilters) {
  const logs = filters.invalidPeriod ? [] : await listAuditLogs(db, {
    ...filters,
    ...auditPeriod(filters),
    offset: (filters.page - 1) * AUDIT_PAGE_SIZE,
    limit: AUDIT_PAGE_SIZE + 1,
  });
  const visible = logs.slice(0, AUDIT_PAGE_SIZE);
  const actors = [...new Set(visible.flatMap((row) => row.actor_id ? [row.actor_id] : []))];
  const [names, entities] = await Promise.all([
    readAuditActorNames(db, actors, true),
    resolveEntities(db, visible.flatMap((row) => [...entityRefs(row), ...releaseMemberReference(row)])),
  ]);
  const actorOptions = Array.from(names, ([id, name]) => ({ id, name }))
    .sort((left, right) => left.name.localeCompare(right.name, "ja"));

  return {
    rows: visible.map((row) => {
      const [reference] = releaseMemberReference(row);
      return {
        ...auditDisplayRow(row, names, entities),
        relatedMember: reference ? entities.get(`${reference.table}/${reference.id}`)?.name ?? "参照先が見つかりません" : null,
      };
    }),
    actorOptions,
    hasNext: logs.length > AUDIT_PAGE_SIZE,
  };
}

export async function getAuditDetail(db: TypedSupabaseClient, id: number) {
  const row = await readAuditLog(db, id);
  if (!row) return null;
  const changeReferences = auditChangeReferences(row);
  const [names, entities] = await Promise.all([
    row.actor_id ? readAuditActorNames(db, [row.actor_id]) : Promise.resolve(new Map<string, string>()),
    resolveEntities(db, [...entityRefs(row), ...changeReferences]),
  ]);
  return { ...auditDisplayRow(row, names, entities), changes: buildAuditChanges(row, entities), usesCurrentNames: changeReferences.length > 0 };
}

export async function getRecordAttribution(db: TypedSupabaseClient, table: AuditAttributionTable, id: string) {
  const record = await readRecordAttribution(db, table, id);
  if (!record) return null;
  const ids = [...new Set([record.created_by, record.updated_by].filter(isAuditUuid))];
  const names = ids.length ? await readAuditActorNames(db, ids) : new Map<string, string>();
  return {
    createdBy: auditActorLabel(names, record.created_by),
    updatedBy: auditActorLabel(names, record.updated_by),
  };
}
