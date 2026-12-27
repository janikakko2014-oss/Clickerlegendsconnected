import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const PROJECT_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const allowedOrigins = (Deno.env.get("ADMIN_ALLOWED_ORIGINS") ?? "https://janikakko2014-oss.github.io").split(",").map((x) => x.trim()).filter(Boolean);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function json(body: unknown, status = 200, origin = ""): Response {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
    "Cache-Control": "no-store",
    "Vary": "Origin",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  };
  if (origin && allowedOrigins.includes(origin)) headers["Access-Control-Allow-Origin"] = origin;
  else if (!origin) headers["Access-Control-Allow-Origin"] = "*";
  return new Response(JSON.stringify(body), { status, headers });
}

function restHeaders(extra: Record<string, string> = {}): Record<string, string> {
  return {
    apikey: SERVICE_KEY,
    Authorization: "Bearer " + SERVICE_KEY,
    "Content-Type": "application/json",
    ...extra,
  };
}

async function rest(path: string, init: RequestInit = {}): Promise<Response> {
  return await fetch(PROJECT_URL + "/rest/v1/" + path, {
    ...init,
    headers: { ...restHeaders(), ...(init.headers as Record<string, string> | undefined ?? {}) },
  });
}

async function rows(path: string): Promise<any[]> {
  const response = await rest(path);
  if (!response.ok) throw new Error("Database request failed");
  const data = await response.json();
  return Array.isArray(data) ? data : [];
}

async function audit(actor: string, action: string, target: string | null, details: unknown): Promise<void> {
  const response = await rest("admin_audit_log", {
    method: "POST",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({ actor_user_id: actor, action, target_user_id: target, details }),
  });
  if (!response.ok) throw new Error("Audit entry could not be written");
}

async function countRows(path: string): Promise<number> {
  const response = await rest(path, { method: "HEAD", headers: { Prefer: "count=exact" } });
  if (!response.ok) return 0;
  const range = response.headers.get("content-range") ?? "";
  const total = range.split("/")[1];
  return total && total !== "*" ? Number(total) : 0;
}

function safeLimit(value: string | null, fallback = 40): number {
  const n = Number(value ?? fallback);
  if (!Number.isInteger(n) || n < 1) return fallback;
  return Math.min(n, 100);
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin") ?? "";
  if (origin && !allowedOrigins.includes(origin)) return json({ error: "Origin is not allowed" }, 403, "");
  if (req.method === "OPTIONS") return new Response("ok", { status: 204, headers: {
    "Access-Control-Allow-Origin": origin || "*",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Vary": "Origin",
  }});
  if (req.method !== "GET" && req.method !== "POST") return json({ error: "GET or POST required" }, 405, origin);
  if (!PROJECT_URL || !SERVICE_KEY) return json({ error: "Server is not configured" }, 503, origin);

  const auth = req.headers.get("Authorization") ?? "";
  if (!/^Bearer\s+\S+$/i.test(auth)) return json({ error: "Sign in required" }, 401, origin);

  // The token is validated by Supabase Auth. Actor identity is always derived here.
  const userResponse = await fetch(PROJECT_URL + "/auth/v1/user", {
    headers: { apikey: SERVICE_KEY, Authorization: auth },
  });
  if (!userResponse.ok) return json({ error: "Session is invalid or expired" }, 401, origin);
  const user = await userResponse.json();
  if (!user?.id || !UUID.test(String(user.id))) return json({ error: "Invalid user identity" }, 401, origin);

  const roleResponse = await rest("admin_roles?user_id=eq." + encodeURIComponent(user.id) + "&select=role&limit=1");
  if (!roleResponse.ok) return json({ error: "Could not verify administrator role" }, 503, origin);
  const roleRows = await roleResponse.json();
  const role = roleRows?.[0]?.role;
  if (role !== "admin" && role !== "moderator") return json({ error: "PUPPE ADMIN access required" }, 403, origin);

  const isAdmin = role === "admin";
  const url = new URL(req.url);
  const action = url.searchParams.get("action") ?? (req.method === "POST" ? "moderate" : "overview");

  try {
    if (req.method === "GET") {
      if (action === "overview") {
        const [players, reports, servers, recentAudit] = await Promise.all([
          countRows("player_profiles?select=user_id"),
          countRows("player_reports?status=eq.open&select=id"),
          rows("server_heartbeats?select=server_id,status,players_online,rooms_active,cpu_percent,memory_bytes,latency_ms,updated_at&order=updated_at.desc&limit=10"),
          rows("admin_audit_log?select=id,actor_user_id,action,target_user_id,details,created_at&order=created_at.desc&limit=8"),
        ]);
        return json({
          role,
          players_total: players,
          reports_open: reports,
          servers,
          recent_audit: recentAudit,
          generated_at: new Date().toISOString(),
        }, 200, origin);
      }

      if (action === "players") {
        const limit = safeLimit(url.searchParams.get("limit"));
        const search = (url.searchParams.get("q") ?? "").trim().slice(0, 40).replace(/[,*%()]/g, " ");
        const params = new URLSearchParams({
          select: "user_id,username,created_at",
          order: "created_at.desc",
          limit: String(limit),
        });
        if (search) params.set("username", "ilike.*" + search + "*");
        const players = await rows("player_profiles?" + params.toString());
        return json({ role, players }, 200, origin);
      }

      if (action === "player") {
        const target = url.searchParams.get("user_id") ?? "";
        if (!UUID.test(target)) return json({ error: "A valid player ID is required" }, 400, origin);
        const [profiles, state, pets, sanctions] = await Promise.all([
          rows("player_profiles?user_id=eq." + target + "&select=user_id,username,created_at&limit=1"),
          rows("player_game_state?user_id=eq." + target + "&select=coins,lifetime_coins,tap_level,auto_level,rebirths,updated_at,active_room_id&limit=1"),
          rows("player_pets?user_id=eq." + target + "&select=id,pet_key,display_name,rarity,coin_multiplier,equipped,obtained_at&order=obtained_at.desc&limit=50"),
          rows("player_sanctions?user_id=eq." + target + "&select=id,action,reason,issued_at,expires_at,active&order=issued_at.desc&limit=50"),
        ]);
        return json({ role, profile: profiles[0] ?? null, state: state[0] ?? null, pets, sanctions }, 200, origin);
      }

      if (action === "reports") {
        const status = url.searchParams.get("status") ?? "open";
        const allowed = ["open", "reviewing", "resolved", "dismissed"];
        if (!allowed.includes(status)) return json({ error: "Invalid report status" }, 400, origin);
        const params = new URLSearchParams({
          select: "id,reporter_user_id,target_user_id,category,description,status,reviewer_user_id,resolution_note,created_at,updated_at",
          status: "eq." + status,
          order: "created_at.desc",
          limit: String(safeLimit(url.searchParams.get("limit"))),
        });
        return json({ role, reports: await rows("player_reports?" + params.toString()) }, 200, origin);
      }

      if (action === "audit") {
        return json({ role, entries: await rows("admin_audit_log?select=id,actor_user_id,action,target_user_id,details,created_at&order=created_at.desc&limit=" + safeLimit(url.searchParams.get("limit"), 50)) }, 200, origin);
      }

      if (action === "announcements") {
        return json({ role, announcements: await rows("game_announcements?select=id,title,body,audience,published,starts_at,ends_at,created_by,created_at,updated_at&order=created_at.desc&limit=50") }, 200, origin);
      }

      if (action === "settings") {
        if (!isAdmin) return json({ error: "Only an admin can view server settings" }, 403, origin);
        return json({ role, settings: await rows("server_settings?select=setting_key,setting_value,updated_by,updated_at&order=setting_key.asc") }, 200, origin);
      }

      if (action === "server") {
        return json({ role, servers: await rows("server_heartbeats?select=server_id,status,players_online,rooms_active,cpu_percent,memory_bytes,latency_ms,updated_at&order=updated_at.desc&limit=30") }, 200, origin);
      }

      return json({ error: "Unknown read action" }, 400, origin);
    }

    let body: Record<string, unknown>;
    try {
      body = await req.json();
      if (!body || typeof body !== "object" || Array.isArray(body)) throw new Error("Invalid body");
    } catch {
      return json({ error: "A valid JSON object is required" }, 400, origin);
    }

    if (action === "moderate") {
      const target = String(body.target_user_id ?? "");
      const moderationAction = String(body.action ?? "");
      const reason = typeof body.reason === "string" ? body.reason.slice(0, 500) : "";
      const duration = body.duration_seconds == null ? null : Number(body.duration_seconds);
      if (!UUID.test(target)) return json({ error: "Valid target player ID required" }, 400, origin);
      if (moderationAction === "perma_ban" || moderationAction === "unban") {
        if (!isAdmin) return json({ error: "This action requires an admin" }, 403, origin);
      }
      if (!["warn","mute","unmute","kick","temp_ban","perma_ban","unban"].includes(moderationAction)) {
        return json({ error: "Unsupported moderation action" }, 400, origin);
      }
      if (moderationAction === "temp_ban" && (!Number.isInteger(duration) || duration! < 60 || duration! > 2592000)) {
        return json({ error: "Temporary ban duration must be between 60 and 2592000 seconds" }, 400, origin);
      }
      const result = await rest("rpc/admin_apply_moderation", {
        method: "POST",
        body: JSON.stringify({
          p_actor_user_id: user.id,
          p_target_user_id: target,
          p_action: moderationAction,
          p_reason: reason,
          p_duration_seconds: duration,
        }),
      });
      if (!result.ok) return json({ error: "Moderation action was rejected by the server" }, 400, origin);
      return json(await result.json(), 200, origin);
    }

    if (action === "report_status") {
      const reportId = String(body.report_id ?? "");
      const status = String(body.status ?? "");
      const note = typeof body.note === "string" ? body.note.slice(0, 1000) : "";
      if (!UUID.test(reportId) || !["reviewing","resolved","dismissed"].includes(status)) {
        return json({ error: "Invalid report update" }, 400, origin);
      }
      const updated = await rest("player_reports?id=eq." + reportId, {
        method: "PATCH",
        headers: { Prefer: "return=representation" },
        body: JSON.stringify({ status, reviewer_user_id: user.id, resolution_note: note, updated_at: new Date().toISOString() }),
      });
      if (!updated.ok) return json({ error: "Could not update report" }, 503, origin);
      const data = await updated.json();
      await audit(user.id, "report." + status, data?.[0]?.target_user_id ?? null, { report_id: reportId, note });
      return json({ ok: true, report: data?.[0] ?? null }, 200, origin);
    }

    if (action === "announcement") {
      if (!isAdmin) return json({ error: "Only an admin can publish announcements" }, 403, origin);
      const title = typeof body.title === "string" ? body.title.trim().slice(0, 100) : "";
      const message = typeof body.body === "string" ? body.body.trim().slice(0, 3000) : "";
      const audience = String(body.audience ?? "all");
      if (title.length < 3 || !message || !["all","online"].includes(audience)) return json({ error: "Invalid announcement" }, 400, origin);
      const published = body.published === true;
      const inserted = await rest("game_announcements", {
        method: "POST",
        headers: { Prefer: "return=representation" },
        body: JSON.stringify({
          title, body: message, audience, published, created_by: user.id,
          starts_at: typeof body.starts_at === "string" ? body.starts_at : new Date().toISOString(),
          ends_at: typeof body.ends_at === "string" && body.ends_at ? body.ends_at : null,
        }),
      });
      if (!inserted.ok) return json({ error: "Could not create announcement" }, 503, origin);
      const data = await inserted.json();
      await audit(user.id, "announcement.create", null, { announcement_id: data?.[0]?.id, title, published });
      return json({ ok: true, announcement: data?.[0] ?? null }, 200, origin);
    }

    if (action === "setting") {
      if (!isAdmin) return json({ error: "Only an admin can change server settings" }, 403, origin);
      const key = String(body.setting_key ?? "");
      const allowedKeys = ["maintenance_mode","server_message","matchmaking_enabled","max_players"];
      if (!allowedKeys.includes(key)) return json({ error: "Unsupported server setting" }, 400, origin);
      const value = body.setting_value;
      if (key === "maintenance_mode" || key === "matchmaking_enabled") {
        if (typeof value !== "boolean") return json({ error: "This setting must be true or false" }, 400, origin);
      }
      if (key === "server_message" && (typeof value !== "string" || value.length > 300)) return json({ error: "Server message is too long or invalid" }, 400, origin);
      if (key === "max_players" && (!Number.isInteger(value) || Number(value) < 2 || Number(value) > 1000)) return json({ error: "Player limit must be from 2 to 1000" }, 400, origin);
      const updated = await rest("server_settings?on_conflict=setting_key", {
        method: "POST",
        headers: { Prefer: "resolution=merge-duplicates,return=representation" },
        body: JSON.stringify({ setting_key: key, setting_value: value, updated_by: user.id, updated_at: new Date().toISOString() }),
      });
      if (!updated.ok) return json({ error: "Could not save setting" }, 503, origin);
      await audit(user.id, "setting.update", null, { setting_key: key, setting_value: value });
      return json({ ok: true, settings: await updated.json() }, 200, origin);
    }

    if (action === "role") {
      if (!isAdmin) return json({ error: "Only an admin can manage roles" }, 403, origin);
      const target = String(body.user_id ?? "");
      const nextRole = String(body.role ?? "");
      if (!UUID.test(target) || !["admin","moderator"].includes(nextRole)) return json({ error: "Invalid role assignment" }, 400, origin);
      if (target === user.id) return json({ error: "Self-role changes are blocked to prevent admin lockout" }, 400, origin);
      const changed = await rest("admin_roles?on_conflict=user_id", {
        method: "POST",
        headers: { Prefer: "resolution=merge-duplicates,return=representation" },
        body: JSON.stringify({ user_id: target, role: nextRole }),
      });
      if (!changed.ok) return json({ error: "Could not assign role" }, 503, origin);
      await audit(user.id, "role.assign", target, { role: nextRole });
      return json({ ok: true, role: nextRole }, 200, origin);
    }

    return json({ error: "Unknown write action" }, 400, origin);
  } catch {
    return json({ error: "The admin request failed. Check permissions and server logs." }, 500, origin);
  }
});
