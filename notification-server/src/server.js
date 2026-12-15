import http from 'node:http';

export function startDiagnosticHttpServer({
  port = 3099,
  host = '127.0.0.1',
  projectId,
  queue,
  listeners,
  dryRun,
}) {
  const startedAt = new Date().toISOString();

  const server = http.createServer(async (req, res) => {
    const url = new URL(req.url || '/', `http://${host}:${port}`);
    res.setHeader('Content-Type', 'application/json');

    if (url.pathname === '/health') {
      res.writeHead(200);
      res.end(
        JSON.stringify({
          status: 'ok',
          nodeVersion: process.version,
          projectId,
          dryRun,
          startedAt,
          uptimeSeconds: Math.round(process.uptime()),
          listeners: listeners?.listenerStates ?? {},
          queueStats: queue?.stats ?? {},
        }),
      );
      return;
    }

    if (url.pathname === '/diagnostics') {
      res.writeHead(200);
      res.end(
        JSON.stringify({
          status: 'ok',
          projectId,
          dryRun,
          workerId: queue?.workerId,
          queueStats: queue?.stats ?? {},
          listeners: listeners?.listenerStates ?? {},
          recentEvents: queue?.recentLogs ?? [],
        }),
      );
      return;
    }

    res.writeHead(404);
    res.end(JSON.stringify({ error: 'Not found' }));
  });

  return new Promise((resolve) => {
    server.listen(port, host, () => resolve(server));
  });
}
