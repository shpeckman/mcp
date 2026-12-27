# Uses the tools and resources of one server.
#
# Connects on first use, starting the server if it is a program. When the connection is
# lost, the next request connects again; the one it interrupted is not repeated.
#
# Methods that talk to the server raise `Guarded::Error`: `ToolError` when it reports a
# failure, `Guarded::TransportError` when it cannot be reached.
class MCP::Client
  alias Authorize = ::HTTP::Headers, URI::Params ->

  # Returns what errors and logs call the server.
  getter name : String

  @connection : Connection?
  @closed = false
  @schemas : Hash(String, JSON::Any)?
  @root : Path
  @identity : JSON::Any

  # Creates a client for *server*, whose programs start in *root* by default.
  #
  # *identity* is the name and version the server is told. Raises
  # `Guarded::ConfigurationError` when *server* names no supported transport.
  def self.new(server : Server, *, name : String = "MCP server", root : String | Path = Dir.current,
               identity : {String, String} = {"mcp-crystal", VERSION}) : self
    new(server, name: name, root: root, identity: identity) { }
  end

  # Creates a client that lets the block add credentials to the headers and query of every
  # HTTP request.
  def initialize(@server : Server, *, @name : String = "MCP server", root : String | Path = Dir.current,
                 identity : {String, String} = {"mcp-crystal", VERSION}, &@authorize : Authorize)
    @server.check(@name)
    @root = Path[root].expand
    @identity = JSON.parse({name: identity[0], version: identity[1]}.to_json)
    @lock = Mutex.new
  end

  # Returns the tools of the server.
  #
  # Tools whose `x-mcp-header` annotations are invalid are logged and left out when the
  # server reads them.
  def tools : Array(Tool)
    connection = connection()
    tools = connection.list("tools/list", "tools").compact_map { |item| Tool.from(item) }
    if mirrored?(connection)
      tools.reject! do |tool|
        problem = ParameterHeaders.problem(tool.input_schema)
        Log.warn { "Left out tool #{tool.name} of #{@name}: #{problem}" } if problem
        problem
      end
    end
    @schemas = tools.to_h { |tool| {tool.name, tool.input_schema} }
    tools
  end

  # Calls the tool *name* and returns its result.
  #
  # *arguments* is anything that serializes to a JSON object. The result is the structured
  # content if there is any, else the content: one item alone, or an array. Text that is a
  # JSON object or array is parsed.
  #
  # Some servers want arguments repeated in headers, as the input schema says. Give the
  # known *schema* to save looking it up.
  def call(name : String, arguments = NamedTuple.new, *, schema : JSON::Any? = nil) : JSON::Any
    values = object(arguments)
    connection = connection()
    headers = ParameterHeaders.build(schema || schema(name), values) if mirrored?(connection)
    params = {"name" => JSON::Any.new(name), "arguments" => JSON::Any.new(values)}
    unpack(connection.request("tools/call", params, headers))
  end

  # Returns the resources of the server. Raises `ToolError` when it has none to offer.
  def resources : Array(Resource)
    connection.list("resources/list", "resources").compact_map { |item| Resource.from(item) }
  end

  # Returns the contents of the resource at *uri*, an array.
  def read(uri : String) : JSON::Any
    connection.request("resources/read", {"uri" => JSON::Any.new(uri)})["contents"]? || JSON::Any.new([] of JSON::Any)
  end

  # Ends the connection, and the server if it is a program. The client cannot be used again.
  def close : Nil
    @lock.synchronize do
      @closed = true
      @connection.try(&.close)
      @connection = nil
    end
  end

  private def connection : Connection
    @lock.synchronize do
      raise Guarded::TransportError.new("#{@name}: the client is closed") if @closed
      current = @connection
      return current if current && !current.closed?
      current.try(&.close)
      @connection = nil
      @connection = connect
    end
  end

  private def connect : Connection
    url = @server.url || return StdioConnection.new(@server, @root, @identity)
    HTTPConnection.new(url, @name, @identity) do |headers, query|
      @server.headers.try &.each { |name, value| Guarded::HTTP.set_header(headers, name, value) }
      @server.auth_token.try { |token| Guarded::HTTP.set_header(headers, "Authorization", "Bearer #{token}") }
      @authorize.call(headers, query)
    end
  end

  # Returns whether the server reads some arguments from headers too.
  private def mirrored?(connection : Connection) : Bool
    connection.is_a?(HTTPConnection) && connection.modern?
  end

  private def schema(name : String) : JSON::Any
    tools unless @schemas
    @schemas.try(&.[name]?) || JSON::Any.new({} of String => JSON::Any)
  end

  private def object(arguments) : Hash(String, JSON::Any)
    return arguments if arguments.is_a?(Hash(String, JSON::Any))
    any = arguments.is_a?(JSON::Any) ? arguments : JSON.parse(arguments.to_json)
    any.as_h? || raise ArgumentError.new("Arguments must be an object")
  end

  private def unpack(result : Connection::Message) : JSON::Any
    kind = result["resultType"]?.try(&.as_s?) || "complete"
    raise ToolError.new("The tool needs further input, which is not supported (#{kind})") unless kind == "complete"
    content = result["content"]?.try(&.as_a?)
    if result["isError"]?.try(&.as_bool?)
      text = content.try(&.compact_map { |item| item.as_h?.try(&.["text"]?).try(&.as_s?) }.join('\n')).presence
      raise ToolError.new(text || "The tool failed")
    end

    if (structured = result["structuredContent"]?) && !structured.raw.nil?
      # Servers wrap results that are no objects, which older versions do not allow.
      inner = structured.as_h?.try { |hash| hash["result"]? if hash.size == 1 }
      return inner && inner.as_h?.nil? ? inner : structured
    end
    return JSON::Any.new(result) unless content
    items = content.map { |item| text(item) }
    items.size == 1 ? items[0] : JSON::Any.new(items)
  end

  private def text(item : JSON::Any) : JSON::Any
    text = item.as_h?.try(&.["text"]?).try(&.as_s?) || return item
    trimmed = text.strip
    return JSON::Any.new(text) unless trimmed.starts_with?('{') || trimmed.starts_with?('[')
    begin
      JSON.parse(trimmed)
    rescue JSON::ParseException
      JSON::Any.new(text)
    end
  end
end
