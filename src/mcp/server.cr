# Describes how to start or reach one server, in the format MCP clients share.
#
# ```
# MCP::Server.new("npx", ["-y", "@modelcontextprotocol/server-filesystem", "/tmp"])
# MCP::Server.new(url: "https://example.com/mcp", auth_token: token)
# ```
struct MCP::Server
  include JSON::Serializable

  # Returns the program to start.
  getter command : String?
  getter args : Array(String) = [] of String

  # Returns the environment variables to set, besides a few inherited ones such as `PATH`.
  getter env : Hash(String, String)?

  # Returns the directory to start in, relative to the root of the `Client`.
  getter cwd : String?

  # Returns the endpoint of a server that is reached over HTTP.
  getter url : String?
  getter headers : Hash(String, String)?

  # Returns the bearer token to send.
  getter auth_token : String?
  getter transport : String?
  getter type : String?

  # Only read to refuse it.
  @[JSON::Field(key: "ws_url")]
  @websocket_url : String?

  def initialize(@command : String, @args : Array(String) = [] of String, *, @env = nil, @cwd = nil)
  end

  def initialize(*, @url : String, @headers = nil, @auth_token = nil)
  end

  # Raises `Guarded::ConfigurationError` when it names no supported transport.
  def check(context : String) : Nil
    if @websocket_url || {@transport, @type}.any? { |value| value.in?("sse", "ws", "websocket") }
      raise Guarded::ConfigurationError.new("#{context}: only stdio and Streamable HTTP are supported")
    end
    return if @command.nil? != @url.nil?
    raise Guarded::ConfigurationError.new("#{context} needs either a command or a url")
  end
end
