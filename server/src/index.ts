import type { AddressInfo } from 'node:net';
import { createSyncWatchServer } from './app.js';
import { env } from './config/env.js';
import { logger } from './utils/logger.js';

const app = createSyncWatchServer();

app.server.listen(env.PORT, () => {
  const addr = app.server.address() as AddressInfo;
  logger.info(`SyncWatch server listening on port ${addr.port}`);
});

function shutdown(signal: string): void {
  logger.info(`Received ${signal} – shutting down gracefully`);
  void app
    .close()
    .then(() => {
      logger.info('Server closed');
      process.exit(0);
    })
    .catch((err) => {
      logger.error('Error during shutdown', err);
      process.exit(1);
    });

  setTimeout(() => {
    logger.warn('Forced exit after timeout');
    process.exit(1);
  }, 10_000).unref();
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
