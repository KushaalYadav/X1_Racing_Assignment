
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "GET") return json({ error: "Method not allowed. Use GET." }, 405);

  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    const { data, error } = await supabase
      .from("books")
      .select("title, author, loans(count)");

    if (error) {
      console.error("popular-books query failed:", error);
      return json({ error: "Could not load popular books." }, 500);
    }

    const top = (data ?? [])
      .map((b: any) => ({
        title: b.title,
        author: b.author,
        borrow_count: b.loans?.[0]?.count ?? 0,
      }))
      .sort((a, b) => b.borrow_count - a.borrow_count || a.title.localeCompare(b.title))
      .slice(0, 3);

    return json(top);
  } catch (e) {
    console.error("popular-books crashed:", e);
    return json({ error: "Unexpected server error." }, 500);
  }
});
