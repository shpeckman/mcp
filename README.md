# MCP

Crystal client for [Model Context Protocol](https://modelcontextprotocol.io) servers, which run as child processes or answer over Streamable HTTP. Protocol versions 2024-11-05 to 2026-07-28 work.

## Installation

```yaml
dependencies:
  mcp:
    github: shpeckman/mcp
```

## Quick start

```crystal
require "mcp"

client = MCP::Client.new(MCP::Server.new("npx", ["-y", "@modelcontextprotocol/server-filesystem", "/srv"]))

client.tools.each { |tool| puts "#{tool.name}: #{tool.description}" }
client.call("read_text_file", {path: "/srv/a.txt"}) # => JSON::Any
client.close                                        # ends the server
```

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

## Guarded

The HTTP code is usable without MCP, for programs that follow URLs from untrusted input:

```crystal
require "mcp/guarded"

Guarded::HTTP.request("GET", Guarded::URL.parse(url), "Download").body
```

- Only HTTPS is used, except for HTTP to loopback hosts.
- Every redirect is checked the same way, and a remote server cannot redirect to this machine.
- Redirects to another origin lose all headers except `Accept`, `Accept-Encoding`, `Accept-Language`, `Content-Type` and `User-Agent`. A request with a body is not sent on.
- Responses over 64 MiB are refused.

Hosts are judged by name: a public name that resolves to a private address is not detected, and HTTPS to private networks is allowed.

`Guarded::EventStream` reads server-sent events, and `Guarded::Environment` chooses the variables child processes see.
