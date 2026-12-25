import { createClient } from "npm:@supabase/supabase-js@2.57.4";

type CoverRequest = {
  challengeId?: string;
};

const json = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });

function cleanText(value: unknown, maxLength: number): string {
  return String(value ?? "")
    .replace(/[\r\n\t]+/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, maxLength);
}

function standardRecipe(kind: string) {
  switch (kind) {
    case "sessions":
      return {
        palette: "violet",
        scene: "track",
        light: "daylight",
        motif: "group",
        energy: "energetic",
        variant: 2,
      };
    case "minutes":
      return {
        palette: "ocean",
        scene: "coast",
        light: "golden_hour",
        motif: "pulse",
        energy: "steady",
        variant: 3,
      };
    case "streak":
      return {
        palette: "amber",
        scene: "forest",
        light: "sunrise",
        motif: "streak",
        energy: "steady",
        variant: 4,
      };
    case "distance":
    default:
      return {
        palette: "sage",
        scene: "coast",
        light: "daylight",
        motif: "route",
        energy: "energetic",
        variant: 1,
      };
  }
}

function coverAsset(recipe: Record<string, unknown>): string {
  const params = new URLSearchParams();
  for (const key of [
    "palette",
    "scene",
    "light",
    "motif",
    "energy",
    "variant",
  ]) {
    params.set(key, String(recipe[key] ?? ""));
  }

  return `athlth-cover://v1?${params.toString()}`;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return json({ error: "Method not allowed." }, 405);
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json({ error: "Missing authenticated user." }, 401);
  }

  const supabaseURL = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  if (!supabaseURL || !serviceRoleKey) {
    return json({ error: "ATHLTH backend is unavailable." }, 503);
  }

  const token = authorization.slice(7).trim();
  const admin = createClient(supabaseURL, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: { user }, error: userError } = await admin.auth.getUser(token);
  if (userError || !user) {
    return json({ error: "Your sign-in session is no longer valid." }, 401);
  }

  const { data: roleRow, error: roleError } = await admin
    .from("account_roles")
    .select("role")
    .eq("user_id", user.id)
    .maybeSingle();

  if (roleError || !roleRow || !["admin", "owner"].includes(roleRow.role)) {
    return json({ error: "Admin access required." }, 403);
  }

  let body: CoverRequest = {};
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid request body." }, 400);
  }

  const challengeId = cleanText(body.challengeId, 64);
  if (!challengeId) {
    return json({ error: "Missing challenge ID." }, 400);
  }

  const { data: challenge, error: challengeError } = await admin
    .from("official_weekly_challenges")
    .select("id,title,subtitle,kind,target_value,starts_at,ends_at")
    .eq("id", challengeId)
    .maybeSingle();

  if (challengeError) {
    console.error("Unable to load challenge for cover generation", {
      message: challengeError.message,
      challengeId,
      userID: user.id,
    });
    return json({ error: "Unable to load the challenge." }, 500);
  }

  if (!challenge) {
    return json({ error: "Challenge not found." }, 404);
  }

  const now = new Date();
  const startsAt = new Date(challenge.starts_at ?? "");
  const endsAt = new Date(challenge.ends_at ?? "");

  if (
    Number.isFinite(startsAt.getTime()) &&
    Number.isFinite(endsAt.getTime()) &&
    startsAt <= now &&
    endsAt > now
  ) {
    return json(
      {
        generated: false,
        reason: "active_challenge_locked",
        error: "The active weekly challenge is locked and its cover cannot be changed.",
      },
      409,
    );
  }

  // Only for app versions before 3.3.9. Newer versions choose the look with
  // Apple AI on the phone and store it themselves.
  const heroAsset = coverAsset(standardRecipe(challenge.kind));

  const { error: updateError } = await admin
    .from("official_weekly_challenges")
    .update({
      hero_asset: heroAsset,
      updated_at: new Date().toISOString(),
    })
    .eq("id", challenge.id);

  if (updateError) {
    console.error("Weekly challenge cover recipe update failed", {
      challengeId,
      message: updateError.message,
    });
    return json({
      generated: false,
      reason: "challenge_update_failed",
    });
  }

  return json({
    generated: true,
    heroAsset,
  });
});
