import { createServer, connect, type AddressInfo, type Server, type Socket } from 'node:net';
import { testDatabaseUrl } from './testDatabase.js';

const listen = (server: Server, port = 0) =>
  new Promise<number>((resolve) => server.listen(port, '127.0.0.1', () => resolve((server.address() as AddressInfo).port)));
const urlAt = (port: number) => testDatabaseUrl().replace(/@.*?\//, `@127.0.0.1:${port}/`);

/** The real test database, behind a cable that a test can cut, block and repair. */
export async function databaseBehindCable() {
  const real = new URL(testDatabaseUrl());
  let blocked = false;
  /** Called for everything the app sends; true cuts the cable after the database got it. */
  let cutAfter: (sent: string) => boolean = () => false;
  const sockets = new Set<Socket>();
  const server = createServer((app) => {
    const database = connect(Number(real.port), real.hostname);
    let deaf = false;
    for (const socket of [app, database]) {
      sockets.add(socket);
      socket.on('error', () => {});
      socket.on('close', () => {
        sockets.delete(socket);
        if (!deaf) (socket === app ? database : app).destroy();
      });
    }
    app.on('data', (data) => {
      if (blocked) return;
      database.write(data);
      if (cutAfter(data.toString('latin1'))) {
        deaf = true; // The database keeps working, but its answer never arrives.
        database.removeAllListeners('data');
        app.destroy();
        setTimeout(() => database.destroy(), 300);
      }
    });
    database.on('data', (data) => blocked || deaf || app.write(data));
  });
  const port = await listen(server);
  const cut = () => {
    server.close();
    for (const socket of sockets) socket.destroy();
  };
  return {
    url: urlAt(port),
    cut,
    repair: () => listen(server, port),
    block: (value: boolean) => {
      blocked = value;
    },
    cutAfter: (when: typeof cutAfter) => {
      cutAfter = when;
    },
  };
}

/** Accepts connections and answers each with this PostgreSQL error, or never when there is none. */
export async function fakeDatabase(state?: string) {
  const sockets = new Set<Socket>();
  const server = createServer((socket) => {
    sockets.add(socket);
    socket.on('error', () => {});
    socket.once('data', () => {
      if (!state) return;
      const fields = Buffer.from(`SFATAL\0VFATAL\0C${state}\0Msecret for sara@example.test\0\0`);
      const length = Buffer.alloc(4);
      length.writeInt32BE(fields.length + 4);
      socket.end(Buffer.concat([Buffer.from('E'), length, fields]));
    });
  });
  const port = await listen(server);
  return {
    url: urlAt(port),
    close: () => {
      server.close();
      for (const socket of sockets) socket.destroy();
    },
  };
}

/** The address of a port where nothing listens. */
export async function closedPortUrl(): Promise<string> {
  const server = createServer();
  const port = await listen(server);
  await new Promise((resolve) => server.close(resolve));
  return urlAt(port);
}
