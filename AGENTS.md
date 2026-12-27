# mcp

Crystal client for Model Context Protocol servers. See [README.md](README.md) for usage.

- `src/guarded/`: HTTP, URL checks, event streams and environments. Must not depend on `MCP`; other shards require it alone.
- `src/mcp/client.cr`: the public API. Connections and processes are internal.

## Development

```sh
shards install
crystal spec
```

The specs start the spec program itself as a server, see `spec/support/fake_mcp_server.cr`. The specs of utcp use that file too.

Treat servers and their answers as untrusted. Update the README when changing public behavior.
