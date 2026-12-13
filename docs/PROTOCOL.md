# SyncWatch Wire Protocol

> Version: **v1** (field `v: 1` on all messages)  
> Transport: JSON over WebSocket at `/ws`  
> Validation: zod on server; typed Dart models mirror all schemas  
> Status: **Active (v1)** — full schemas enforced on server & client

---

## Versioning

Every message carries `"v": 1`. If the server rejects a client version, it
sends `{"type":"error","code":"VERSION_MISMATCH","v":1}` and closes.

---

## Client → Server messages

### hello
Sent immediately after connection. Identifies the client.

```json
{
  "type": "hello",
  "v": 1,
  "displayName": "Alice",
  "roomCode": "ABC123",
  "password": "optional",
  "resumeToken": "optional-uuid"
}
```

### ping
Used for clock synchronisation (8 rounds on connect, every 30 s).

```json
{ "type": "ping", "v": 1, "clientSentMs": 1700000000000 }
```

### cmd.play / cmd.pause

```json
{ "type": "cmd.play",  "v": 1 }
{ "type": "cmd.pause", "v": 1 }
```

### cmd.seek

```json
{ "type": "cmd.seek", "v": 1, "positionMs": 125000 }
```

### cmd.rate

```json
{ "type": "cmd.rate", "v": 1, "rate": 1.5 }
```

### cmd.setSource

```json
{
  "type": "cmd.setSource",
  "v": 1,
  "sourceId": "uuid",
  "sourceType": "hostStream | localFile | url | youtube",
  "meta": { }
}
```

### buffering

```json
{ "type": "buffering", "v": 1, "isBuffering": true }
```

### chat

```json
{
  "type": "chat",
  "v": 1,
  "text": "hello",
  "reactionEmoji": null
}
```

---

## Server → Client messages

### welcome

```json
{
  "type": "welcome",
  "v": 1,
  "memberId": "uuid",
  "resumeToken": "uuid",
  "state": { /* PlaybackState */ },
  "members": [ /* MemberInfo[] */ ]
}
```

### pong

```json
{
  "type": "pong",
  "v": 1,
  "clientSentMs": 1700000000000,
  "serverTimeMs": 1700000000050
}
```

### state
Broadcast on every command and every 5 s heartbeat.

```json
{
  "type": "state",
  "v": 1,
  "seq": 42,
  "sourceId": "uuid",
  "playing": true,
  "positionMs": 125000,
  "rate": 1.0,
  "serverTimeMs": 1700000000000
}
```

### members

```json
{
  "type": "members",
  "v": 1,
  "members": [
    {
      "id": "uuid",
      "displayName": "Alice",
      "color": "#6C63FF",
      "role": "host",
      "muted": false,
      "speaking": false,
      "buffering": false,
      "connectionQuality": "good"
    }
  ]
}
```

### error

```json
{
  "type": "error",
  "v": 1,
  "code": "ROOM_NOT_FOUND | WRONG_PASSWORD | ROOM_FULL | VERSION_MISMATCH | MSG_TOO_LARGE | INVALID_JSON | RATE_LIMITED",
  "message": "Human-readable description"
}
```

---

## PlaybackState schema

```typescript
interface PlaybackState {
  seq:          number;   // Monotonically increasing
  sourceId:     string | null;
  playing:      boolean;
  positionMs:   number;
  rate:         number;   // 0.25 – 4.0
  serverTimeMs: number;   // Unix ms when this state was computed
}
```

## Drift correction algorithm (implemented M3)

```
expectedPositionMs = positionMs + (serverNow - serverTimeMs) * rate  // while playing

drift = actualPositionMs - expectedPositionMs

if |drift| < 40ms        → do nothing
if |drift| < 400ms       → setRate(rate ± 3%)  until corrected
if |drift| >= 400ms      → hard seek to expectedPositionMs
```
