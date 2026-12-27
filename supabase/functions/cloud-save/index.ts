import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const PROJECT_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function reply(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "authorization, apikey, content-type",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    },
  });
}

function headers(extra: Record<string, string> = {}): Record<string, string> {
  return { apikey: SERVICE_KEY, Authorization: "Bearer " + SERVICE_KEY, "Content-Type": "application/json", ...extra };
}

function boundedNumber(value: unknown, max: number): number | null {
  const number = Number(value);
  if (!Number.isFinite(number) || number < 0 || number > max) return null;
  return number;
}

function sanitizeSnapshot(input: unknown): Record<string, unknown> | null {
  if (!input || typeof input !== "object" || Array.isArray(input)) return null;
  const source = input as Record<string, unknown>;
  const result: Record<string, unknown> = {};

  for (const key of ["coins","gems","power","speed","total_coins","level","rebirths","eggs","selected_skin","world_index","quest_progress"]) {
    if (source[key] === undefined) continue;
    const max = key === "coins" || key === "total_coins" ? 1e15 : key === "world_index" ? 3 : key === "selected_skin" ? 5 : 1e9;
    const value = boundedNumber(source[key], max);
    if (value === null) return null;
    result[key] = value;
  }
  for (const key of ["world_index","selected_skin","rebirths","eggs"]) {
    if (result[key] !== undefined && !Number.isInteger(result[key])) return null;
  }

  if (source.owned_skins !== undefined) {
    if (!Array.isArray(source.owned_skins) || source.owned_skins.length > 64 || !source.owned_skins.every((x) => typeof x === "boolean")) return null;
    result.owned_skins = source.owned_skins;
  }
  if (source.upgrades !== undefined) {
    if (!source.upgrades || typeof source.upgrades !== "object" || Array.isArray(source.upgrades)) return null;
    const upgrades: Record<string, number> = {};
    for (const key of ["power","speed","auto","jump","luck"]) {
      const value = boundedNumber((source.upgrades as Record<string, unknown>)[key] ?? 0, 10000);
      if (value === null) return null;
      upgrades[key] = Math.floor(value);
    }
    result.upgrades = upgrades;
  }
  if (source.pets !== undefined) {
    if (!Array.isArray(source.pets) || source.pets.length > 100) return null;
    const pets: Array<Record<string, unknown>> = [];
    for (const item of source.pets) {
      if (!item || typeof item !== "object" || Array.isArray(item)) return null;
      const pet = item as Record<string, unknown>;
      const name = typeof pet.name === "string" ? pet.name.slice(0, 64) : "";
      const rarityRaw = typeof pet.rarity === "string" ? pet.rarity.toLowerCase() : "common";
      const rarity = ["common","rare","epic","legendary","mythic"].includes(rarityRaw) ? rarityRaw : "common";
      const multiplier = boundedNumber(pet.multiplier ?? 1, 10);
      if (!name || multiplier === null) return null;
      pets.push({ name, rarity, multiplier, equipped: pet.equipped === true });
    }
    result.pets = pets;
  }
  if (source.quest_state !== undefined) {
    if (!source.quest_state || typeof source.quest_state !== "object" || Array.isArray(source.quest_state)) return null;
    const serialized = JSON.stringify(source.quest_state);
    if (serialized.length > 12000) return null;
    result.quest_state = source.quest_state;
  }
  if (source.save_version !== undefined) result.save_version = String(source.save_version).slice(0, 32);
  if (JSON.stringify(result).length > 90000) return null;
  return result;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { status: 204, headers: {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  }});
  if (req.method !== "GET" && req.method !== "POST") return reply({ error: "GET or POST required" }, 405);
  if (!PROJECT_URL || !SERVICE_KEY) return reply({ error: "Server is not configured" }, 503);

  const auth = req.headers.get("Authorization") ?? "";
  if (!/^Bearer\s+\S+$/i.test(auth)) return reply({ error: "Sign in required" }, 401);
  const userResponse = await fetch(PROJECT_URL + "/auth/v1/user", {
    headers: { apikey: SERVICE_KEY, Authorization: auth },
  });
  if (!userResponse.ok) return reply({ error: "Session is invalid or expired" }, 401);
  const user = await userResponse.json();
  if (!user?.id || !UUID.test(String(user.id))) return reply({ error: "Invalid user identity" }, 401);

  if (req.method === "GET") {
    const response = await fetch(
      PROJECT_URL + "/rest/v1/player_cloud_saves?user_id=eq." + encodeURIComponent(user.id) +
      "&select=payload,client_build,revision,is_unverified_offline_snapshot,updated_at&limit=1",
      { headers: headers() },
    );
    if (!response.ok) return reply({ error: "Cloud save could not be loaded" }, 503);
    const data = await response.json();
    return reply({ save: data?.[0] ?? null });
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
    if (!body || typeof body !== "object" || Array.isArray(body)) throw new Error("Invalid body");
  } catch {
    return reply({ error: "A valid JSON object is required" }, 400);
  }
  const payload = sanitizeSnapshot(body.payload);
  if (!payload) return reply({ error: "Save data is invalid or too large" }, 400);
  const clientBuild = typeof body.client_build === "string" ? body.client_build.slice(0, 80) : "unknown";

  const result = await fetch(PROJECT_URL + "/rest/v1/rpc/upsert_player_cloud_save", {
    method: "POST",
    headers: headers(),
    body: JSON.stringify({ p_user_id: user.id, p_payload: payload, p_client_build: clientBuild }),
  });
  if (!result.ok) return reply({ error: "Cloud save could not be stored" }, 503);
  const revision = await result.json();
  return reply({
    ok: true,
    save: revision,
    note: "Offline snapshot only; server-side economy and leaderboard values are not trusted from this save.",
  });
});
