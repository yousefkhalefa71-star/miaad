// Sends one in-app notification as a phone notification (Firebase Cloud Messaging).
// The database calls it with {id} when a notification is added. It reads the row
// itself and claims it once (pushed_at), so a caller can't send any other text.
// Needs the Edge Function secret FIREBASE_SERVICE_ACCOUNT (the Firebase service-account JSON).
import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const APP_LINK = "https://yousefkhalefa71-star.github.io/miaad/";

let cached: { token: string; until: number } | null = null;

async function googleToken(sa: { client_email: string; private_key: string }): Promise<string> {
  if (cached && cached.until > Date.now()) return cached.token;
  const jwt = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt()
    .setExpirationTime("1h")
    .sign(await importPKCS8(sa.private_key, "RS256"));
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: jwt }),
  });
  if (!res.ok) throw new Error(`google token ${res.status}`);
  const { access_token, expires_in } = await res.json();
  cached = { token: access_token, until: Date.now() + (expires_in - 300) * 1000 };
  return access_token;
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!secret) return new Response("push off", { status: 200 });
  let id: unknown;
  try {
    ({ id } = await req.json());
  } catch {
    return new Response("bad request", { status: 400 });
  }
  if (typeof id !== "string" || !/^[0-9a-f-]{36}$/.test(id)) return new Response("bad request", { status: 400 });

  const { data: note } = await db.from("notifications").update({ pushed_at: new Date().toISOString() })
    .eq("id", id).is("pushed_at", null).select("student_id, kind, title, body").maybeSingle();
  if (!note) return new Response("nothing to send", { status: 200 });

  const { data: rows } = await db.from("push_tokens").select("token").eq("student_id", note.student_id);
  if (!rows?.length) return new Response("no devices", { status: 200 });

  const sa = JSON.parse(secret);
  const access = await googleToken(sa);
  let sent = 0;
  for (const { token } of rows) {
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token,
          notification: { title: note.title, body: note.body },
          data: { kind: note.kind }, // the app opens the right page when it is tapped
          webpush: { fcm_options: { link: APP_LINK } },
        },
      }),
    });
    if (res.ok) sent++;
    else if (res.status === 404 || (await res.text()).includes("UNREGISTERED")) {
      await db.from("push_tokens").delete().eq("token", token); // browser turned it off or the app was removed
    }
  }
  return new Response(`sent ${sent}`, { status: 200 });
});
