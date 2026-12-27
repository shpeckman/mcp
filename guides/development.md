---
title: Development
description: Layout of the code and how the specs work
tags: [development]
---

# Development

```sh
shards install
crystal spec
```

- `src/guarded/` must not depend on `MCP`: other shards require it alone, as `mcp/guarded`.
- `src/mcp/client.cr` is the public API. Connections and processes are internal.
- The fake server in `spec/support/fake_mcp_server.cr` is also used by the specs of utcp and toolcall.

Do not run `crystal spec` twice at once with the same `CRYSTAL_CACHE_DIR`: both write the same program, and the specs start that program themselves as an MCP server.
