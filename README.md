# realbackend (Erlang)

Erlang/OTP port of the Node.js `realbackend` IPTV API. Same routes, same MySQL schema, JWT auth, FFmpeg HLS, and stream status events.

## Stack

| Concern | Node.js | Erlang |
|---------|---------|--------|
| HTTP | Express | Cowboy |
| JSON | express.json | jsx |
| DB | knex + mysql2 | mysql-otp |
| Auth | jsonwebtoken + bcryptjs | jose + bcryptjs (via Node) |
| FFmpeg | child_process | open_port |
| Realtime | Socket.IO | Cowboy WebSocket (`/ws`) |

## Requirements

- Erlang/OTP 26+ and [rebar3](https://rebar3.org/)
- Node.js on `PATH` (for `bcryptjs` password hashing, same as the Node app)
- MySQL (same DB as the Node app is fine)
- FFmpeg on `PATH` or set `ffmpeg_binary` in `config/sys.config`

## Setup

1. Create the **Erlang-only** database and schema:

```bash
mysql -u root -p < sql/schema.sql
```

Database name: **`iptv_erlang`** (not shared with Symfony/Node).

2. Seed demo data (default **5000** TV users, Erlang-branded):

```bash
php scripts/seed.php --count=5000
# optional wipe first:
php scripts/seed.php --fresh --count=5000
```

Login after seed:
- Admin: `erlang-admin@iptv.local` / `password`
- TV sample: `erlang_user_0001` / `password`

3. Edit `config/sys.config` (`port`, `jwt_secret`, `mysql`, HLS paths).

4. Install the small Node helper (bcryptjs) and run:

```bash
npm install
rebar3 compile
rebar3 shell
```

Or release:

```bash
rebar3 release
_build/default/rel/realbackend/bin/realbackend console
```

Server listens on **port 3000** by default.

## API map (parity with Node)

### Auth
- `POST /api/auth/login`

### TV customers (JWT)
- `POST /api/tvs/index`
- `POST /api/tvs/pending`
- `GET  /api/tvs/get_profiles`
- `POST /api/tvs/create`
- `GET  /api/tvs/get/:id`
- `POST /api/tvs/update`
- `POST /api/tvs/activate`
- `POST /api/tvs/delete`
- `POST /api/tvs/activate_or_cancel`

### Profiles (JWT)
- `POST /api/tv_profiles/index`
- `POST /api/tv_profiles/create`
- `GET  /api/tv_profiles/get/:id`
- `POST /api/tv_profiles/update`
- `POST /api/tv_profiles/delete`

### Streams (JWT)
- `GET    /api/streams`
- `POST   /api/streams`
- `GET    /api/streams/:id`
- `PUT    /api/streams/:id`
- `DELETE /api/streams/:id`
- `POST   /api/streams/:id/start`
- `POST   /api/streams/:id/stop`

### HLS / stream auth
- `GET /api/stream/auth`
- `GET /api/stream-auth-check`
- `GET /api/stream-auth-check/:slug`
- `GET /api/hls-proxy/:slug/:file`

### Realtime

Connect to `ws://HOST:3000/ws`. Events are JSON:

```json
{"event":"stream.status.changed","data":{"stream":{"id":1,"status":"active"}}}
```

Note: this is a plain WebSocket, not the Socket.IO wire protocol. Point clients at `/ws` or adapt the frontend transport.

## Auth header

```
Authorization: Bearer <jwt>
```

## Project layout

```
src/
  realbackend_app.erl      application callback
  realbackend_sup.erl      supervisor
  rb_http.erl              Cowboy routes
  rb_auth*.erl             login + JWT
  rb_tv_*.erl              TV customers
  rb_profile_*.erl         profiles
  rb_stream_*.erl          streams CRUD + start/stop
  rb_hls_handler.erl       stream auth + HLS proxy
  rb_ffmpeg_manager.erl    FFmpeg process manager
  rb_ws_*.erl              websocket hub
  rb_db.erl                MySQL pool/connection
config/sys.config          runtime config
sql/schema.sql             MySQL schema
```

## Websites & companies using Erlang

Erlang (and Elixir on the same BEAM VM) powers large real-time and telecom systems worldwide:

| Company / product | How Erlang is used |
|-------------------|--------------------|
| **WhatsApp** | Messaging servers at massive scale |
| **Discord** | Elixir on the Erlang VM for WebSockets and real-time chat |
| **Klarna** | Core payment / backend systems |
| **bet365** | High-concurrency live betting platform |
| **Ericsson** | Original creator — telecom infrastructure |
| **RabbitMQ** | Message broker written in Erlang |
| **CouchDB** | Document database |
| **Cisco / Nintendo / BBC** | Messaging / notifications (often via ejabberd) |
| **GoDaddy** | Parts of cloud / platform infrastructure |

Erlang is strongest for messaging, payments, and telecom — concurrency and fault-tolerance — more than typical content websites.
