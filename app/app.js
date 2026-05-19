'use strict';

const express = require('express');
const client = require('prom-client');

const PORT = process.env.PORT || 3000;
const NODE_ENV = process.env.NODE_ENV || 'development';
const APP_VERSION = process.env.APP_VERSION || '1.0.0';

// prometheus setup
const register = new client.Registry();
client.collectDefaultMetrics({ register });

const httpRequestCounter = new client.Counter({
  name: 'http_requests_total',
  help: 'Total number of HTTP requests',
  labelNames: ['method', 'route', 'status_code'],
  registers: [register],
});

const activeRequestsGauge = new client.Gauge({
  name: 'http_active_requests',
  help: 'In-flight requests',
  registers: [register],
});

const requestDurationHistogram = new client.Histogram({
  name: 'http_request_duration_seconds',
  help: 'Request duration in seconds',
  labelNames: ['method', 'route'],
  buckets: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5],
  registers: [register],
});

const app = express();
app.use(express.json());

// track metrics for every request
app.use((req, res, next) => {
  const start = Date.now();
  activeRequestsGauge.inc();

  res.on('finish', () => {
    const duration = (Date.now() - start) / 1000;
    const route = req.route ? req.route.path : req.path;

    httpRequestCounter.inc({
      method: req.method,
      route,
      status_code: res.statusCode,
    });

    requestDurationHistogram.observe({ method: req.method, route }, duration);
    activeRequestsGauge.dec();
  });

  next();
});

app.get('/', (req, res) => {
  res.status(200).json({
    message: 'Hello from the CI/CD Pipeline Sample App!',
    version: APP_VERSION,
    environment: NODE_ENV,
    timestamp: new Date().toISOString(),
  });
});

// used by k8s liveness and readiness probes
app.get('/health', (req, res) => {
  res.status(200).json({
    status: 'healthy',
    uptime: Math.floor(process.uptime()),
    version: APP_VERSION,
    environment: NODE_ENV,
    timestamp: new Date().toISOString(),
  });
});

// scraped by prometheus every 15s
app.get('/metrics', async (req, res) => {
  try {
    res.set('Content-Type', register.contentType);
    res.end(await register.metrics());
  } catch (err) {
    res.status(500).end(err.message);
  }
});

app.use((req, res) => {
  res.status(404).json({ error: 'Route not found', path: req.path });
});

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error('[ERROR]', err.message);
  res.status(500).json({ error: 'Internal server error' });
});

const server = app.listen(PORT, () => {
  console.log(`env: ${NODE_ENV} | version: ${APP_VERSION}`);
  console.log(`listening on http://0.0.0.0:${PORT}`);
});

// handle SIGTERM from k8s during rolling updates
const gracefulShutdown = (signal) => {
  console.log(`received ${signal}, shutting down...`);
  server.close(() => {
    console.log('server closed');
    process.exit(0);
  });

  setTimeout(() => {
    console.error('forced exit after timeout');
    process.exit(1);
  }, 10000);
};

process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));
process.on('SIGINT', () => gracefulShutdown('SIGINT'));

module.exports = { app, server };
