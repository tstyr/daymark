import {
  authScopes,
  base64,
  digest,
  hasGrantedScopes,
  json,
  randomValue,
  type Row,
  type Service,
  StatusError,
  synchronize,
} from "./provider.ts";

function setting(name: string) {
  const value = Deno.env.get(name);
  if (!value) throw new StatusError(503);
  return value;
}

const securityHeaders = {
  "cache-control": "no-store",
  "referrer-policy": "no-referrer",
  "x-content-type-options": "nosniff",
  "content-security-policy": "default-src 'none'; frame-ancestors 'none'",
};
function plain(value: string, status = 200) {
  return new Response(value, {
    status,
    headers: {
      ...securityHeaders,
      "content-type": "text/plain; charset=utf-8",
    },
  });
}
function reply(value: unknown, status = 200) {
  return Response.json(value, { status, headers: securityHeaders });
}

function webOrigin(value: string | null): string | null {
  if (!value) return null;
  const origins = (Deno.env.get("DAYMARK_WEB_ORIGINS") ?? "").split(",")
    .map((entry) => entry.trim());
  return origins.includes(value) && (
      /^https:\/\/[a-z0-9.-]+(?::\d+)?$/.test(value) ||
      /^http:\/\/(?:localhost|127\.0\.0\.1)(?::\d+)?$/.test(value)
    )
    ? value
    : null;
}

function browserHeaders(origin: string) {
  return {
    "access-control-allow-origin": origin,
    "access-control-allow-methods": "POST, OPTIONS",
    "access-control-allow-headers":
      "authorization, x-client-info, apikey, content-type",
    vary: "Origin",
  };
}

function base() {
  return setting("SUPABASE_URL").replace(/\/$/, "");
}
function adminHeaders() {
  const key = setting("SUPABASE_SERVICE_ROLE_KEY");
  return {
    apikey: key,
    authorization: `Bearer ${key}`,
    "content-type": "application/json",
  };
}

async function db(
  action: string,
  owner: string | null,
  service: Service | null,
  data: Row = {},
) {
  const rpc = action.startsWith("exports:")
    ? "daymark_google_exports"
    : "daymark_google_edge";
  return json(
    await fetch(`${base()}/rest/v1/rpc/${rpc}`, {
      method: "POST",
      headers: adminHeaders(),
      body: JSON.stringify({
        p_action: action.includes(":") ? action.split(":")[1] : action,
        p_owner: owner,
        p_service: service,
        p_data: data,
      }),
      signal: AbortSignal.timeout(12_000),
    }),
  );
}

async function identity(authorization: string | null) {
  if (!authorization || !/^Bearer [\w.-]{60,8192}$/.test(authorization)) {
    throw new StatusError(401);
  }
  const session = await json(
    await fetch(`${base()}/auth/v1/user`, {
      headers: { apikey: setting("SUPABASE_ANON_KEY"), authorization },
      signal: AbortSignal.timeout(8000),
    }),
  ) as {
    id?: string;
    app_metadata?: { provider?: string };
    identities?: { provider: string; identity_data?: { sub?: string } }[];
  };
  if (!session.id || session.app_metadata?.provider !== "google") {
    throw new StatusError(403);
  }
  const googleSubject = session.identities?.find((entry) =>
    entry.provider === "google"
  )?.identity_data?.sub;
  return { owner: session.id, googleSubject };
}

function oauthConfig() {
  const redirect = setting("DAYMARK_GOOGLE_REDIRECT_URL");
  if (new URL(redirect).protocol !== "https:") throw new StatusError(503);
  return {
    client_id: setting("DAYMARK_GOOGLE_CLIENT_ID"),
    client_secret: setting("DAYMARK_GOOGLE_CLIENT_SECRET"),
    redirect_uri: redirect,
  };
}

async function aesKey() {
  const bytes = Uint8Array.from(
    atob(setting("DAYMARK_GOOGLE_TOKEN_KEY")),
    (character) => character.charCodeAt(0),
  );
  if (bytes.byteLength !== 32) throw new StatusError(503);
  return crypto.subtle.importKey("raw", bytes, "AES-GCM", false, [
    "encrypt",
    "decrypt",
  ]);
}
const aad = (owner: string, service: Service) =>
  new TextEncoder().encode(`daymark:v1:${owner}:${service}`);
type Tokens = {
  access_token: string;
  refresh_token: string;
  expire_at: number;
};

async function seal(owner: string, service: Service, tokens: Tokens) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ciphertext = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv, additionalData: aad(owner, service) },
    await aesKey(),
    new TextEncoder().encode(JSON.stringify(tokens)),
  );
  return `v1.${base64(iv)}.${base64(new Uint8Array(ciphertext))}`;
}
async function unseal(
  owner: string,
  service: Service,
  encoded: string,
): Promise<Tokens> {
  const [version, nonce, payload] = encoded.split(".");
  if (version !== "v1") throw new StatusError(503);
  const bytes = (value: string) =>
    Uint8Array.from(atob(value), (character) => character.charCodeAt(0));
  const decrypted = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: bytes(nonce), additionalData: aad(owner, service) },
    await aesKey(),
    bytes(payload),
  );
  return JSON.parse(new TextDecoder().decode(decrypted));
}

async function getToken(fields: Record<string, string>, previous?: string) {
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    body: new URLSearchParams(fields),
    signal: AbortSignal.timeout(12_000),
  });
  const payload = await json(response) as {
    access_token?: string;
    refresh_token?: string;
    expires_in?: number;
    scope?: string;
  };
  if (
    !payload.access_token || !(payload.refresh_token ?? previous) ||
    !payload.expires_in
  ) throw new StatusError(401);
  return {
    access_token: payload.access_token,
    refresh_token: (payload.refresh_token ?? previous)!,
    expire_at: Date.now() + payload.expires_in * 1000,
    scope: payload.scope,
  };
}

function integrationAvailable(service: Service): boolean {
  const name = service === "calendar"
    ? "DAYMARK_GOOGLE_CALENDAR_ENABLED"
    : "DAYMARK_GOOGLE_TASKS_ENABLED";
  return Deno.env.get(name) !== "false";
}

async function callback(url: URL) {
  const states = url.searchParams.getAll("state");
  if (states.length !== 1 || !/^[\w-]{43}$/.test(states[0])) {
    return plain(
      "Authorization request expired.\n認可リクエストの期限が切れました。",
      400,
    );
  }
  const state = await db("consume", null, null, {
    digest: await digest(states[0]),
  }) as { user_id: string; service: Service; verifier: string } | null;
  const codes = url.searchParams.getAll("code");
  if (
    !state || url.searchParams.has("error") || codes.length !== 1 ||
    codes[0].length > 2048
  ) {
    return plain(
      "Authorization was not completed.\n連携の認可を完了できませんでした。",
      400,
    );
  }
  if (!integrationAvailable(state.service)) {
    return plain("This integration is paused.\nこの連携は停止中です。", 503);
  }
  const [verification, returnTo] = state.verifier.split("\n", 2);
  const [verifier, expectedSubject] = verification.split(".");
  if (!verifier || !expectedSubject) throw new StatusError(400);
  const config = oauthConfig();
  const tokens = await getToken({
    ...config,
    code: codes[0],
    code_verifier: verifier,
    grant_type: "authorization_code",
  });
  if (!hasGrantedScopes(state.service, tokens.scope)) {
    return plain(
      "Allow the requested Google permissions and try connecting again.\nGoogle の画面で、連携に必要なアクセス権を選んでからやり直してください。",
      403,
    );
  }
  const account = await json(
    await fetch("https://openidconnect.googleapis.com/v1/userinfo", {
      headers: { authorization: "Bearer " + tokens.access_token },
      signal: AbortSignal.timeout(8000),
    }),
  ) as { sub?: string };
  const subjectHash = account.sub ? await digest(account.sub) : null;
  if (
    !subjectHash ||
    subjectHash !== expectedSubject
  ) {
    return plain(
      "Choose the Google account used to sign in to Daymark.\nDaymark にログインした Google アカウントを選択してください。",
      403,
    );
  }
  const { scope: _scope, ...onlyTokens } = tokens;
  const sealed = await seal(state.user_id, state.service, onlyTokens);
  await db("store", state.user_id, state.service, { sealed });
  const origin = webOrigin(returnTo ?? null);
  if (origin) {
    return new Response(null, {
      status: 303,
      headers: { ...securityHeaders, location: origin + "/" },
    });
  }
  return plain(
    "Connection complete. Return to the app to sync.\n連携しました。アプリに戻って同期してください。",
  );
}

async function disconnect(owner: string, service: Service) {
  const grant = await db("credential", owner, service) as
    | { sealed?: string }
    | null;
  if (grant?.sealed) {
    const tokens = await unseal(owner, service, grant.sealed);
    const response = await fetch("https://oauth2.googleapis.com/revoke", {
      method: "POST",
      body: new URLSearchParams({ token: tokens.refresh_token }),
      signal: AbortSignal.timeout(12_000),
    });
    if (!response.ok && response.status !== 400) throw new StatusError(503);
  }
  await db("disconnect", owner, service);
}

async function sync(
  owner: string,
  service: Service,
) {
  const grant = await db("acquire", owner, service) as {
    status: string;
    lease?: string;
    sealed?: string;
  };
  if (grant.status !== "ok") {
    throw new StatusError(grant.status === "rate" ? 429 : 401);
  }
  let replacement: string | undefined;
  let reconnect = false;
  let ok = false;
  let refreshing = false;
  try {
    let tokens = await unseal(owner, service, grant.sealed!);
    if (tokens.expire_at <= Date.now() + 60_000) {
      const { client_id, client_secret } = oauthConfig();
      refreshing = true;
      const refresh = await getToken({
        client_id,
        client_secret,
        grant_type: "refresh_token",
        refresh_token: tokens.refresh_token,
      }, tokens.refresh_token);
      refreshing = false;
      const { scope: _scope, ...onlyTokens } = refresh;
      tokens = onlyTokens;
      replacement = await seal(owner, service, tokens);
    }
    const save = (action: string, data?: Row) =>
      db(action, owner, service, { ...data, lease: grant.lease });
    await synchronize(service, tokens.access_token, save);
    ok = true;
    return { synchronized: true };
  } catch (error) {
    reconnect = error instanceof StatusError &&
      (error.status === 401 || (refreshing && error.status === 400));
    throw error;
  } finally {
    await db("finish", owner, service, {
      lease: grant.lease,
      sealed: replacement,
      reconnect,
      ok,
    });
  }
}

async function handle(request: Request, origin: string | null) {
  const url = new URL(request.url);
  const route = url.pathname.replace(/^\/(?:functions\/v1\/)?google\//, "");
  try {
    if (route === "callback" && request.method === "GET") {
      return await callback(url);
    }
    if (
      ![
        "status",
        "conflicts",
        "targets",
        "queue",
        "resolve",
        "start",
        "sync",
        "disconnect",
        "delete-account",
      ].includes(route)
    ) {
      return reply({ error: "route" }, 404);
    }
    if (request.method !== "POST") return reply({ error: "method" }, 405);
    const { owner, googleSubject } = await identity(
      request.headers.get("authorization"),
    );
    if (route === "delete-account") {
      await disconnect(owner, "calendar");
      await disconnect(owner, "tasks");
      await json(
        await fetch(
          `${base()}/auth/v1/admin/users/${encodeURIComponent(owner)}`,
          {
            method: "DELETE",
            headers: adminHeaders(),
            signal: AbortSignal.timeout(12_000),
          },
        ),
      );
      return reply({ deleted: true });
    }
    const raw = await request.text();
    if (raw.length > 1024) throw new StatusError(400);
    const input = JSON.parse(raw) as Record<string, unknown> | null;
    if (!input || typeof input !== "object") throw new StatusError(400);
    const { service } = input;
    if (service !== "calendar" && service !== "tasks") {
      throw new StatusError(400);
    }
    const available = integrationAvailable(service);
    if (!available && route !== "status" && route !== "disconnect") {
      return reply({ error: "integration_paused" }, 503);
    }
    switch (route) {
      case "status": {
        const status = await db("status", owner, service) as Record<
          string,
          unknown
        >;
        return reply({ ...status, available });
      }
      case "conflicts":
        return reply(await db("exports:conflicts", owner, service));
      case "targets":
      case "queue":
      case "resolve": {
        const { localId, collection, choice } = input;
        if (
          typeof localId !== "string" ||
          !/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(localId)
        ) {
          throw new StatusError(400);
        }
        if (
          route === "queue" &&
          (typeof collection !== "string" || !collection ||
            collection.length > 512)
        ) {
          throw new StatusError(400);
        }
        if (route === "resolve" && choice !== "local" && choice !== "remote") {
          throw new StatusError(400);
        }
        return reply(
          await db("exports:" + route, owner, service, {
            localId,
            collection,
            choice,
          }),
        );
      }
      case "start": {
        if (!googleSubject || googleSubject.length > 255) {
          throw new StatusError(403);
        }
        const expectedSubject = await digest(googleSubject);
        const { client_id, redirect_uri } = oauthConfig();
        const state = randomValue();
        const verifier = randomValue();
        await db("issue", owner, service, {
          digest: await digest(state),
          verifier: verifier + "." + expectedSubject +
            (origin ? "\n" + origin : ""),
        });
        const authorization = new URL(
          "https://accounts.google.com/o/oauth2/v2/auth",
        );
        authorization.search = new URLSearchParams({
          client_id,
          redirect_uri,
          state,
          response_type: "code",
          access_type: "offline",
          prompt: "consent select_account",
          scope: ["openid", ...authScopes[service]].join(" "),
          login_hint: googleSubject,
          code_challenge: await digest(verifier),
          code_challenge_method: "S256",
        }).toString();
        return reply({ url: authorization.toString() });
      }
      case "sync":
        return reply(await sync(owner, service));
      case "disconnect":
        await disconnect(owner, service);
        return reply({ disconnected: true });
      default:
        return reply({ error: "route" }, 404);
    }
  } catch (error) {
    const status = error instanceof StatusError &&
        [400, 401, 403, 404, 413, 415, 428, 429, 503].includes(error.status)
      ? error.status
      : error instanceof SyntaxError
      ? 400
      : 502;
    return route === "callback"
      ? plain("Connection unavailable.\n連携できませんでした。", status)
      : reply({ error: "request" }, status);
  }
}

export async function googleRequest(request: Request) {
  const source = request.headers.get("origin");
  const origin = webOrigin(source);
  if (source && !origin) return reply({ error: "origin" }, 403);
  if (request.method === "OPTIONS" && origin) {
    return new Response(null, {
      status: 204,
      headers: { ...securityHeaders, ...browserHeaders(origin) },
    });
  }
  const response = await handle(request, origin);
  if (origin) {
    for (const [name, value] of Object.entries(browserHeaders(origin))) {
      response.headers.set(name, value);
    }
  }
  return response;
}
