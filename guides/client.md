---
title: Using servers
description: Starting and reaching MCP servers, results, limits and errors
tags: [mcp, client]
---

# Using servers

## Servers over HTTP

Over HTTP, with a fixed token or one added to each request:

```crystal
server = MCP::Server.new(url: "https://example.com/mcp", auth_token: "secret")
client = MCP::Client.new(server)

client = MCP::Client.new(MCP::Server.new(url: "https://example.com/mcp")) do |headers, query|
  headers["Authorization"] = "Bearer #{current_token}"
end
```

`MCP::Server` also reads the JSON that MCP clients share: `{"command": "npx", "args": ["…"], "env": {"A": "b"}}`.

## Good to know

- The client connects on first use. A server that exits is started again by the next request; the one it interrupted is not repeated.
- Results are the structured content if there is any, else the content: one item alone, or an array. Text that is a JSON object or array is parsed.
- Programs see only a few variables of this process, such as `PATH` and `HOME`, and those in `env`.
- Arguments are not validated against `MCP::Tool#input_schema`.
- Calls end after 5 minutes.
- Every error derives from `Guarded::Error`: `MCP::ToolError` for failures the server reports, `Guarded::TransportError`, `Guarded::HTTPError`, `Guarded::InvalidResponse`, `Guarded::SecurityError` and `Guarded::ConfigurationError`.

Not supported: the HTTP+SSE transport of 2024-11-05, WebSocket, prompts, and tools that ask for further input.
