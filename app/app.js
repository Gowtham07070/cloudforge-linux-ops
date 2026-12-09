'use strict';
const express = require('express');

function createApp() {
  const app = express();
  const startedAt = Date.now();
  let requests = 0;

  app.disable('x-powered-by');

  app.use((req, _res, next) => {
    requests += 1;
    next();
  });

  app.get('/', (_req, res) => {
    res.json({ service: 'cloudforge', version: process.env.APP_VERSION || 'dev' });
  });

  // Liveness/readiness endpoint used by Docker HEALTHCHECK, Nginx and CI smoke tests
  app.get('/health', (_req, res) => {
    res.json({ status: 'ok' });
  });

  // Minimal Prometheus-style metrics (text exposition format)
  app.get('/metrics', (_req, res) => {
    res.type('text/plain').send(
      [
        '# HELP cloudforge_uptime_seconds Seconds since process start',
        '# TYPE cloudforge_uptime_seconds gauge',
        `cloudforge_uptime_seconds ${Math.floor((Date.now() - startedAt) / 1000)}`,
        '# HELP cloudforge_http_requests_total Total HTTP requests handled',
        '# TYPE cloudforge_http_requests_total counter',
        `cloudforge_http_requests_total ${requests}`,
        ''
      ].join('\n')
    );
  });

  return app;
}

module.exports = { createApp };
