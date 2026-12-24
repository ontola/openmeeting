import { createServer, type Server } from 'node:http';

/** Serves [handle] over HTTP. TLS belongs to the proxy in front. */
export function serve(handle: (request: Request) => Promise<Response>, port: number): Promise<Server> {
  const server = createServer(async (req, res) => {
    try {
      // Only path and query count; a site never builds an address from Host.
      const url = new URL('http://site' + (req.url?.startsWith('/') ? req.url : '/'));
      const response = await handle(new Request(url, { method: req.method === 'HEAD' ? 'HEAD' : req.method === 'GET' ? 'GET' : 'POST' }));
      res.writeHead(response.status, Object.fromEntries(response.headers));
      res.end(req.method === 'HEAD' ? undefined : await response.text());
    } catch (e) {
      console.error(e);
      if (!res.headersSent) res.writeHead(500, { 'content-type': 'text/plain; charset=utf-8' });
      res.end('Er ging iets mis.');
    }
  });
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, () => resolve(server));
  });
}
