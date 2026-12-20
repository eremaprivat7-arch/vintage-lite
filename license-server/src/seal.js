// Подписанные пропуска доступа (Ed25519).
// Сервер выдаёт короткоживущий токен только после успешной проверки ключа.
// Клиент проверяет подпись офлайн по встроенному публичному ключу,
// поэтому подделать пропуск без приватного ключа нельзя — даже зная весь код приложения.

const encoder = new TextEncoder();

export const TOKEN_TTL = 900;          // 15 минут жизни пропуска
export const TOKEN_APP = "vintagelite";
export const TOKEN_VERSION = 2;

function b64url(bytes) {
  const view = new Uint8Array(bytes);
  let binary = "";
  for (let i = 0; i < view.length; i += 1) binary += String.fromCharCode(view[i]);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

async function edKey(env) {
  if (!env.TOKEN_ED25519_PRIVATE_KEY) return null;
  try {
    const normalized = env.TOKEN_ED25519_PRIVATE_KEY.trim()
      .replace(/-/g, "+").replace(/_/g, "/");
    const binary = atob(normalized);
    const der = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) der[i] = binary.charCodeAt(i);
    return await crypto.subtle.importKey("pkcs8", der, { name: "Ed25519" }, false, ["sign"]);
  } catch (error) {
    console.error("seal: ed25519 key unavailable", error?.message || error);
    return null;
  }
}

export function sealReady(env) {
  return Boolean(env.TOKEN_ED25519_PRIVATE_KEY);
}

export async function mintToken(env, claims) {
  const payload = b64url(encoder.encode(JSON.stringify(claims)));
  const key = await edKey(env);
  if (!key) return null;
  const body = `v${TOKEN_VERSION}.e.${payload}`;
  const signature = await crypto.subtle.sign({ name: "Ed25519" }, key, encoder.encode(body));
  return `${body}.${b64url(signature)}`;
}
