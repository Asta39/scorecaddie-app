// Caller checks shared by the edge functions.
//
// The platform's verify_jwt only proves a token was issued by this project.
// The anon key shipped inside the app passes that check too, so a function
// that must not be open to the public has to check the caller itself.

import { createClient, type User } from "https://esm.sh/@supabase/supabase-js@2.39.3"

function bearer(req: Request): string {
  const header = req.headers.get("Authorization") ?? ""
  return header.startsWith("Bearer ") ? header.slice(7).trim() : ""
}

/// True only for server-to-server calls: database triggers (pg_net), cron
/// jobs and other edge functions, which send the service-role key.
export function isServiceRole(req: Request): boolean {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""
  const token = bearer(req)
  if (!key || !token || token.length !== key.length) return false
  // Constant-time compare so the key can't be guessed byte by byte.
  let diff = 0
  for (let i = 0; i < key.length; i++) diff |= key.charCodeAt(i) ^ token.charCodeAt(i)
  return diff === 0
}

/// The signed-in user behind the request, or null for the anon key, an
/// expired token or no token at all.
export async function signedInUser(req: Request): Promise<User | null> {
  const token = bearer(req)
  if (!token) return null
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    { global: { headers: { Authorization: `Bearer ${token}` } } },
  )
  const { data: { user }, error } = await supabase.auth.getUser()
  return error ? null : user
}

export function unauthorized(message: string, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify({ error: message }), {
    status: 401,
    headers: { ...headers, "Content-Type": "application/json" },
  })
}
