// Server-only fixtures for the Winter UI. No arbitrary uploads or game data.
const encoder = new TextEncoder();
const headers = {
  'Cache-Control': 'private, no-store',
  'X-Content-Type-Options': 'nosniff',
  'Content-Type': 'application/json'
};
const files = new Map([
  ['palette.json', encoder.encode(JSON.stringify({ accent: '#9275FF' }))],
  ['copy.json', encoder.encode(JSON.stringify({ title: 'Winter Edition' }))]
]);

async function sha256(data) {
  const digest = await crypto.subtle.digest('SHA-256', data);
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
}

export async function winterDemoResources(path, requestBody) {
  const entries = await Promise.all([...files].map(async ([name, data]) => ({
    name, size: data.byteLength, sha256: await sha256(data)
  })));
  const version = await sha256(encoder.encode(JSON.stringify(entries)));
  if (path.endsWith('/manifest')) {
    return Response.json({ version, files: entries }, { headers });
  }
  const data = files.get(requestBody.name);
  if (!data) return Response.json({ error: 'not_found' }, { status: 404, headers });
  if (requestBody.version !== version) {
    return Response.json({ error: 'stale' }, { status: 409, headers });
  }
  return new Response(data, {
    headers: { ...headers, 'Content-Length': String(data.byteLength) }
  });
}
