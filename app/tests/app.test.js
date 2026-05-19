'use strict';

const request = require('supertest');
const { app, server } = require('../app');

afterAll((done) => {
  server.close(done);
});

describe('GET /', () => {
  test('returns 200', async () => {
    const res = await request(app).get('/');
    expect(res.statusCode).toBe(200);
  });

  test('returns json', async () => {
    const res = await request(app).get('/');
    expect(res.headers['content-type']).toMatch(/application\/json/);
  });

  test('has message field', async () => {
    const res = await request(app).get('/');
    expect(res.body).toHaveProperty('message');
    expect(typeof res.body.message).toBe('string');
  });

  test('has version and environment', async () => {
    const res = await request(app).get('/');
    expect(res.body).toHaveProperty('version');
    expect(res.body).toHaveProperty('environment');
    expect(res.body).toHaveProperty('timestamp');
  });
});

describe('GET /health', () => {
  test('returns 200', async () => {
    const res = await request(app).get('/health');
    expect(res.statusCode).toBe(200);
  });

  test('status is healthy', async () => {
    const res = await request(app).get('/health');
    expect(res.body.status).toBe('healthy');
  });

  test('uptime is a number', async () => {
    const res = await request(app).get('/health');
    expect(typeof res.body.uptime).toBe('number');
    expect(res.body.uptime).toBeGreaterThanOrEqual(0);
  });

  test('has version and timestamp', async () => {
    const res = await request(app).get('/health');
    expect(res.body).toHaveProperty('version');
    expect(res.body).toHaveProperty('timestamp');
  });

  test('timestamp is valid ISO string', async () => {
    const res = await request(app).get('/health');
    const ts = new Date(res.body.timestamp);
    expect(ts.toISOString()).toBe(res.body.timestamp);
  });
});

describe('GET /metrics', () => {
  test('returns 200', async () => {
    const res = await request(app).get('/metrics');
    expect(res.statusCode).toBe(200);
  });

  test('content-type is prometheus text format', async () => {
    const res = await request(app).get('/metrics');
    expect(res.headers['content-type']).toMatch(/text\/plain/);
  });

  test('includes node process metrics', async () => {
    const res = await request(app).get('/metrics');
    expect(res.text).toMatch(/process_cpu_seconds_total/);
    expect(res.text).toMatch(/nodejs_heap_size_total_bytes/);
  });

  test('includes custom request counter', async () => {
    await request(app).get('/');
    const res = await request(app).get('/metrics');
    expect(res.text).toMatch(/http_requests_total/);
  });

  test('includes request duration histogram', async () => {
    const res = await request(app).get('/metrics');
    expect(res.text).toMatch(/http_request_duration_seconds/);
  });
});

describe('unknown routes', () => {
  test('returns 404', async () => {
    const res = await request(app).get('/unknown-route');
    expect(res.statusCode).toBe(404);
  });

  test('returns error in body', async () => {
    const res = await request(app).get('/this-does-not-exist');
    expect(res.body).toHaveProperty('error', 'Route not found');
    expect(res.body).toHaveProperty('path');
  });

  test('nested paths also 404', async () => {
    const res = await request(app).get('/api/v1/unknown');
    expect(res.statusCode).toBe(404);
  });
});
