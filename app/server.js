'use strict';
const { createApp } = require('./app');

const port = Number(process.env.PORT ?? 3000);
const host = process.env.HOST ?? '0.0.0.0';

const server = createApp().listen(port, host, () => {
  console.log(JSON.stringify({ msg: 'listening', host, port }));
});

// Graceful shutdown so `docker stop` / systemd / Kubernetes get a clean exit
for (const signal of ['SIGTERM', 'SIGINT']) {
  process.on(signal, () => {
    console.log(JSON.stringify({ msg: 'shutting down', signal }));
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(1), 10000).unref();
  });
}
