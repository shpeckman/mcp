require "json"
require "log"
require "./guarded"

# Talks to Model Context Protocol servers.
#
# ```
# client = MCP::Client.new(MCP::Server.new("uvx", ["mcp-server-time"]))
# client.call("get_current_time", {timezone: "Europe/Oslo"})
# client.close
# ```
module MCP
  VERSION = {{ `shards version "#{__DIR__}"`.chomp.stringify }}

  # :nodoc:
  Log = ::Log.for("mcp")
end

require "./mcp/tool_error"
require "./mcp/server"
require "./mcp/tool"
require "./mcp/resource"
require "./mcp/connection"
require "./mcp/parameter_headers"
require "./mcp/server_process"
require "./mcp/stdio_connection"
require "./mcp/http_connection"
require "./mcp/client"
