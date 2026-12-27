---
title: Guarded HTTP
description: HTTP for programs that follow URLs from untrusted input
tags: [http, security]
---

# Guarded HTTP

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
