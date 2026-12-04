import { googleRequest } from "../../supabase/functions/google/handler.ts";

Deno.serve({ hostname: "127.0.0.1", port: 18376 }, googleRequest);
