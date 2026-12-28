# MCP

Crystal client for [Model Context Protocol](https://modelcontextprotocol.io) servers, which run as child processes or answer over Streamable HTTP. Protocol versions 2024-11-05 to 2026-07-28 work.

## Installation

```yaml
dependencies:
  mcp:
    github: shpeckman/mcp
```

Needs Crystal 1.19.0 or newer.

## Quick start

```crystal
require "mcp"

client = MCP::Client.new(MCP::Server.new("npx", ["-y", "@modelcontextprotocol/server-filesystem", "/srv"]))

client.tools.each { |tool| puts "#{tool.name}: #{tool.description}" }
client.call("read_text_file", {path: "/srv/a.txt"}) # => JSON::Any
client.close                                        # ends the server
```

## Guides

- [Using servers](guides/client.md): HTTP, results, limits and errors
- [Guarded HTTP](guides/guarded.md): the HTTP code, usable without MCP
- [Development](guides/development.md)
