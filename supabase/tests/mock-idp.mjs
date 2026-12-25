// A stand-in for Google, Microsoft, Apple and the browser providers, for the local test stack only.
// GoTrue knows it as the provider "keycloak" (supabase/config.toml), because that is the one whose issuer can be set freely.
//   GET  /.well-known/openid-configuration, /jwks     discovery and the public key
//   GET  /protocol/openid-connect/auth                the browser step: signs in at once as ?login_hint=<base64url JSON of claims>
//   POST /protocol/openid-connect/token               code -> access_token + id_token
//   GET  /protocol/openid-connect/userinfo            the claims of the access token
//   POST /mint            {claims}                    -> {id_token}   any claims, for the ID-token tests
//   POST /auth/token, /auth/revoke                    Apple's two endpoints for the deletion of an account
//   GET  /__calls, DELETE /__calls                    what arrived, for assertions
// Usage: node supabase/tests/mock-idp.mjs [port=54390] [issuer=http://host.docker.internal:<port>]
import { generateKeyPairSync, randomBytes, sign } from "node:crypto";
import { createServer } from "node:http";

const port = Number(process.argv[2] ?? 54390);
const issuer = process.argv[3] ?? `http://host.docker.internal:${port}`;
const clientId = "klimabilanz-test";
const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const kid = randomBytes(6).toString("hex");
const b64 = (value) => Buffer.from(value).toString("base64url");
const codes = new Map();
const tokens = new Map();
let calls = [];

function idToken(claims) {
  const now = Math.floor(Date.now() / 1000);
  const body = { iss: issuer, aud: clientId, iat: now, exp: now + 600, ...claims };
  const input = `${b64(JSON.stringify({ alg: "RS256", kid, typ: "JWT" }))}.${b64(JSON.stringify(body))}`;
  return `${input}.${sign("sha256", Buffer.from(input), privateKey).toString("base64url")}`;
}

function answer(response, status, body, headers = {}) {
  response.writeHead(status, { "Content-Type": "application/json", ...headers });
  response.end(body === undefined ? "" : JSON.stringify(body));
}

createServer(async (request, response) => {
  const url = new URL(request.url, issuer);
  const raw = await new Promise((done) => {
    let text = "";
    request.on("data", (part) => (text += part)).on("end", () => done(text));
  });
  const form = new URLSearchParams(raw);
  if (!url.pathname.startsWith("/__calls") && !url.pathname.startsWith("/.well-known") && url.pathname !== "/jwks") {
    calls.push({ method: request.method, path: url.pathname, query: Object.fromEntries(url.searchParams), form: Object.fromEntries(form) });
  }
  switch (`${request.method} ${url.pathname}`) {
    case "GET /.well-known/openid-configuration":
      return answer(response, 200, {
        issuer, jwks_uri: `${issuer}/jwks`, authorization_endpoint: `${issuer}/protocol/openid-connect/auth`,
        token_endpoint: `${issuer}/protocol/openid-connect/token`, userinfo_endpoint: `${issuer}/protocol/openid-connect/userinfo`,
        id_token_signing_alg_values_supported: ["RS256"], response_types_supported: ["code"], subject_types_supported: ["public"],
      });
    case "GET /jwks":
      return answer(response, 200, { keys: [{ ...publicKey.export({ format: "jwk" }), kid, alg: "RS256", use: "sig" }] });
    case "GET /protocol/openid-connect/auth": {
      const back = new URL(url.searchParams.get("redirect_uri"));
      back.searchParams.set("state", url.searchParams.get("state") ?? "");
      const login = JSON.parse(Buffer.from(url.searchParams.get("login_hint") ?? b64("{}"), "base64url").toString());
      if (login.error) {
        back.searchParams.set("error", login.error);
        back.searchParams.set("error_description", "The user said no");
      } else {
        const code = randomBytes(18).toString("base64url");
        codes.set(code, login);
        back.searchParams.set("code", code);
      }
      return answer(response, 302, undefined, { Location: back.toString() });
    }
    case "POST /protocol/openid-connect/token": {
      const login = codes.get(form.get("code"));
      if (!login) return answer(response, 400, { error: "invalid_grant" });
      codes.delete(form.get("code"));
      const access = randomBytes(18).toString("base64url");
      tokens.set(access, login);
      return answer(response, 200, { access_token: access, token_type: "Bearer", expires_in: 600, id_token: idToken(login) });
    }
    case "GET /protocol/openid-connect/userinfo": {
      const login = tokens.get((request.headers.authorization ?? "").replace("Bearer ", ""));
      return login ? answer(response, 200, login) : answer(response, 401, { error: "invalid_token" });
    }
    case "POST /mint":
      return answer(response, 200, { id_token: idToken(JSON.parse(raw)) });
    case "POST /auth/token":
      if (form.get("code") !== "good-code") return answer(response, 400, { error: "invalid_grant" });
      return answer(response, 200, { access_token: "apple-access", refresh_token: "apple-refresh", token_type: "Bearer", expires_in: 3600 });
    case "POST /auth/revoke":
      return answer(response, 200);
    case "GET /__calls":
      return answer(response, 200, calls);
    case "DELETE /__calls":
      calls = [];
      return answer(response, 204);
    default:
      return answer(response, 404, { error: "not_found", path: url.pathname });
  }
}).listen(port, "0.0.0.0", () => console.log(`mock identity provider: ${issuer} (port ${port})`));
