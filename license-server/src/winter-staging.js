import server from './index.js';
const paths = new Set(['/api/status','/api/check','/api/content/session','/api/content/winter-demo/manifest','/api/content/winter-demo/file']);
export default {fetch(request, env, ctx) {
  if (!paths.has(new URL(request.url).pathname)) return new Response(null,{status:404});
  return server.fetch(request, env, ctx);
}};