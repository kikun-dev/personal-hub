import type { Database, TypedSupabaseClient } from "@personal-hub/supabase";

export type AuditLogRow = Database["public"]["Tables"]["orbit_audit_logs"]["Row"];
export type AuditLogSummary = Pick<AuditLogRow, "id" | "occurred_at" | "actor_id" | "operation" | "table_name" | "record_key" | "entity_refs">;

export type AuditListRow = AuditLogSummary & { before_member_id: string | null; after_member_id: string | null };

export type AuditLogQuery = {
  actor: string;
  operation: string;
  table: string;
  from: string;
  until: string;
  offset: number;
  limit: number;
};

export async function listAuditLogs(db: TypedSupabaseClient, filters: AuditLogQuery): Promise<AuditListRow[]> {
  let query = db.from("orbit_audit_logs")
    .select("id,occurred_at,actor_id,operation,table_name,record_key,entity_refs,before_member_id:before_data->>member_id,after_member_id:after_data->>member_id")
    .order("occurred_at", { ascending: false })
    .order("id", { ascending: false })
    .range(filters.offset, filters.offset + filters.limit - 1);

  if (filters.actor === "unknown") query = query.is("actor_id", null);
  else if (filters.actor) query = query.eq("actor_id", filters.actor);
  if (filters.operation) query = query.eq("operation", filters.operation);
  if (filters.table) query = query.eq("table_name", filters.table);
  if (filters.from) query = query.gte("occurred_at", filters.from);
  if (filters.until) query = query.lt("occurred_at", filters.until);

  const { data, error } = await query;
  if (error) throw error;
  return data;
}

export async function readAuditLog(db: TypedSupabaseClient, id: number) {
  const { data, error } = await db.from("orbit_audit_logs")
    .select("id,occurred_at,actor_id,operation,table_name,record_key,entity_refs,changed_fields,before_data,after_data")
    .eq("id", id)
    .maybeSingle();
  if (error) throw error;
  return data;
}

export async function readAuditActorNames(db: TypedSupabaseClient, ids: string[], includeHistory = false) {
  const { data, error } = await db.rpc("read_orbit_audit_actor_names", {
    p_actor_ids: ids,
    p_include_history: includeHistory,
  });
  if (error) throw error;

  const names = new Map<string, string>();
  if (Array.isArray(data)) {
    for (const item of data) {
      if (item && typeof item === "object" && !Array.isArray(item) &&
          typeof item.id === "string" && typeof item.name === "string") {
        names.set(item.id, item.name);
      }
    }
  }
  return names;
}

export const auditEntityNameColumns = {
  orbit_events: "title",
  orbit_lives: "name",
  orbit_live_performances: "performance_date",
  orbit_members: "name_ja",
  orbit_people: "display_name",
  orbit_releases: "title",
  orbit_spots: "name",
  orbit_tracks: "title",
  orbit_venues: "name",
  orbit_wiki_pages: "title",
  orbit_groups: "name_ja",
  orbit_event_types: "name",
  orbit_spot_source_subtypes: "name",
} as const;

export type AuditEntityTable = keyof typeof auditEntityNameColumns;

type AuditEntityRecord = {
  id: string;
  name: string | null;
  slug?: string;
  live_id?: string;
};

export async function readAuditEntities(db: TypedSupabaseClient, table: AuditEntityTable, ids: string[]) {
  const nameColumn = auditEntityNameColumns[table];
  const routeColumn = table === "orbit_wiki_pages" ? ",slug" : table === "orbit_live_performances" ? ",live_id" : "";
  const { data, error } = await db.from(table)
    .select(`id,name:${nameColumn}${routeColumn}`)
    .in("id", ids)
    .overrideTypes<AuditEntityRecord[], { merge: false }>();
  if (error) throw error;
  return data;
}

export async function readRecordAttribution(db: TypedSupabaseClient, table: AuditEntityTable, id: string) {
  const { data, error } = await db.from(table).select("created_by,updated_by").eq("id", id).maybeSingle();
  if (error) throw error;
  return data;
}
