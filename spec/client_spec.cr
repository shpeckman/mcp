require "./spec_helper"

private def fake(mode = "modern", **env) : MCP::Server
  variables = {"MCP_FAKE_SERVER" => mode}
  env.each { |name, value| variables[name.to_s] = value }
  MCP::Server.new(Process.executable_path.not_nil!, env: variables)
end

private def with_client(server : MCP::Server, &)
  client = MCP::Client.new(server)
  begin
    yield client
  ensure
    client.close
  end
end

private def alive?(pid) : Bool
  Process.exists?(pid.as_i64)
end

private def serve(fake : FakeMCPServer, context : HTTP::Server::Context, message : JSON::Any) : Nil
  if fake.mode != "modern" && message["method"]? == "initialize"
    context.response.headers["Mcp-Session-Id"] = "s1"
  elsif fake.mode != "modern" && context.request.headers["Mcp-Session-Id"]? != "s1"
    return reply(context, "no session", "text/plain", 400)
  end
  answer = fake.answer(message)
  answer ? reply(context, answer) : reply(context, "", status: 202)
end

# Serves a `FakeMCPServer` over HTTP. The block may answer a request itself and return `true`.
private def with_http_server(mode : String, intercept = ->(_context : HTTP::Server::Context, _message : JSON::Any?) { false }, &)
  fake = FakeMCPServer.new(mode)
  seen = [] of {String, HTTP::Headers}
  server = HTTP::Server.new do |context|
    seen << {context.request.method, context.request.headers.dup}
    message = context.request.body.try(&.gets_to_end).presence.try { |text| JSON.parse(text) }
    serve(fake, context, message) unless intercept.call(context, message) || message.nil?
  end
  address = server.bind_tcp("127.0.0.1", 0)
  spawn { server.listen }
  Fiber.yield
  begin
    yield "http://127.0.0.1:#{address.port}/mcp", seen
  ensure
    server.close
  end
end

describe MCP::Client do
  it "starts servers in the directory they ask for" do
    program = Process.executable_path.not_nil!
    {"/", "."}.each do |cwd|
      server = MCP::Server.new("sh", ["-c", %([ "$(pwd -P)" = / ] && exec "$0"), program], env: {"MCP_FAKE_SERVER" => "modern"}, cwd: cwd)
      client = MCP::Client.new(server, root: cwd == "/" ? Dir.current : "/")
      client.tools.should_not be_empty
      client.close
    end
  end

  {"modern", "legacy", "legacy-exit", "legacy-silent"}.each do |mode|
    it "talks to #{mode} servers over stdio" do
      with_client(fake(mode)) do |client|
        client.tools.map(&.name).should eq(%w(echo bad b.dotted fail crash ask more env))
        client.call("echo", {n: 1}).should eq({"n" => 1})
        client.call("b.dotted").should eq([1, 2])
        client.call("ask").should eq(["0123", {"type" => "image", "data" => "x"}])
        expect_raises(MCP::ToolError, "broken") { client.call("fail") }.code.should be_nil
        expect_raises(MCP::ToolError, "Unknown tool") { client.call("bad") }.code.should eq(-32602)
        expect_raises(MCP::ToolError, "further input") { client.call("more") }
        client.resources.map(&.uri).should eq(["memo://notes"])
        client.read("memo://notes")[0]["text"].should eq("remember")
      end
    end
  end

  it "keeps the process, restarts it after a crash and ends it" do
    client = MCP::Client.new(fake)
    first = client.call("env")["pid"]
    client.call("env")["pid"].should eq(first)
    expect_raises(Guarded::TransportError, "crashed on purpose") { client.call("crash") }
    second = client.call("env")["pid"]
    second.should_not eq(first)
    client.close
    alive?(second).should be_false
    expect_raises(Guarded::TransportError, "closed") { client.tools }
  end

  it "answers concurrent calls over one connection" do
    with_client(fake) do |client|
      results = Channel(JSON::Any).new
      20.times { |n| spawn { results.send(client.call("echo", {n: n})["n"]) } }
      Array.new(20) { results.receive.as_i }.sort!.should eq((0...20).to_a)
    end
  end

  it "passes only harmless and given variables to programs" do
    ENV["MCP_SPEC_SECRET"] = "x"
    with_client(fake(TOKEN: "t")) do |client|
      result = client.call("env")
      result["token"].should eq("t")
      result["secret"].raw.should be_nil
    end
  ensure
    ENV.delete("MCP_SPEC_SECRET")
  end

  it "explains why a server cannot be used" do
    broken = MCP::Server.new("sh", ["-c", "echo no luck >&2; exit 1"])
    expect_raises(Guarded::TransportError, "no luck") { with_client(broken, &.tools) }
    expect_raises(Guarded::ConfigurationError, "Cannot find") { with_client(MCP::Server.new("no-such-program-here"), &.tools) }
    expect_raises(Guarded::SecurityError, "HTTPS") { with_client(MCP::Server.new(url: "http://example.com"), &.tools) }
    old = MCP::Server.from_json(%({"url": "https://example.com", "transport": "sse"}))
    expect_raises(Guarded::ConfigurationError, "Streamable HTTP") { MCP::Client.new(old) }
    expect_raises(Guarded::ConfigurationError, "either") { MCP::Client.new(MCP::Server.from_json("{}")) }
  end

  it "talks to modern servers over HTTP" do
    with_http_server("modern") do |url, seen|
      client = MCP::Client.new(MCP::Server.new(url: url, headers: {"X-Key" => "k"})) { |headers, _| headers["Authorization"] = "Bearer b" }
      # The schema is looked up when it is not known yet.
      client.call("echo", {region: "ø", n: 1})["n"].should eq(1)
      headers = seen.last[1]
      headers["Mcp-Method"].should eq("tools/call")
      headers["Mcp-Name"].should eq("echo")
      headers["Mcp-Param-Region"].should eq("=?base64?w7g=?=")
      headers["MCP-Protocol-Version"].should eq("2026-07-28")
      headers["X-Key"].should eq("k")
      headers["Authorization"].should eq("Bearer b")
      client.tools.map(&.name).should_not contain("bad")
      expect_raises(MCP::ToolError, "broken") { client.call("fail") }
      client.close
      seen.map(&.[0]).uniq!.should eq(["POST"])
    end
  end

  it "keeps, renews and ends sessions of legacy servers over HTTP" do
    expired = false
    intercept = ->(context : HTTP::Server::Context, message : JSON::Any?) do
      gone = expired && message.try(&.["method"]?) == "tools/call"
      if gone
        expired = false
        reply(context, "gone", "text/plain", 404)
      end
      gone
    end
    with_http_server("legacy", intercept) do |url, seen|
      with_client(MCP::Server.new(url: url, auth_token: "t")) do |client|
        client.call("echo", {n: 1}).should eq({"n" => 1})
        seen.last[1]["MCP-Protocol-Version"].should eq("2025-06-18")
        seen.last[1]["Authorization"].should eq("Bearer t")
        seen.last[1]["Mcp-Method"]?.should be_nil
        expired = true
        client.call("echo", {n: 2}).should eq({"n" => 2})
      end
      seen.last[0].should eq("DELETE")
    end
  end

  it "reads answers from event streams, also resumed ones" do
    hold = Channel(Nil).new
    id = JSON::Any.new(nil)
    intercept = ->(context : HTTP::Server::Context, message : JSON::Any?) do
      if context.request.method == "GET"
        context.request.headers["Last-Event-ID"].should eq("e1")
        context.response.content_type = "text/event-stream"
        context.response.print(%(data: {"jsonrpc":"2.0","id":#{id.to_json},"result":{"content":[{"type":"text","text":"done"}]}}\n\n))
        context.response.flush
        # The stream may outlive the answer.
        hold.receive?
        true
      elsif message && message["method"]? == "tools/call"
        id = message["id"]
        context.response.content_type = "text/event-stream"
        context.response.print("id: e1\nretry: 1\ndata:\n\n")
        true
      else
        false
      end
    end
    with_http_server("legacy", intercept) do |url, _|
      with_client(MCP::Server.new(url: url), &.call("echo").should eq("done"))
      hold.close
    end
  end

  it "reports refusals instead of trying older versions" do
    with_server(->(context : HTTP::Server::Context) { reply(context, "who?", status: 401) }) do |url, seen|
      expect_raises(Guarded::HTTPError, "401") { with_client(MCP::Server.new(url: url), &.tools) }
      seen.size.should eq(1)
    end
    with_server(->(context : HTTP::Server::Context) { reply(context, "", status: 405) }) do |url, _|
      expect_raises(Guarded::TransportError, "HTTP+SSE") { with_client(MCP::Server.new(url: url), &.tools) }
    end
  end
end

describe MCP::ParameterHeaders do
  it "validates and encodes header annotations" do
    [%({"properties": {"a": {"type": "number", "x-mcp-header": "A"}}}),
     %({"properties": {"a": {"type": "string", "x-mcp-header": "a b"}}}),
     %({"properties": {"a": {"type": "string", "x-mcp-header": "A"}, "b": {"type": "string", "x-mcp-header": "a"}}}),
     %({"properties": {"a": {"type": "array", "items": {"type": "string", "x-mcp-header": "A"}}}}),
     %({"anyOf": [{"properties": {"a": {"type": "string", "x-mcp-header": "A"}}}]}),
     %({"$defs": {"d": {"type": "string", "x-mcp-header": "A"}}})].each do |schema|
      MCP::ParameterHeaders.problem(json(schema)).should_not be_nil
    end
    MCP::ParameterHeaders.problem(json(%({"properties": {"a": {"enum": [{"x-mcp-header": 1}], "default": {"x-mcp-header": 1}}}}))).should be_nil
    nested = json(%({"properties": {"a": {"properties": {"x-mcp-header": {"type": "boolean", "x-mcp-header": "Deep"}}}}}))
    MCP::ParameterHeaders.build(nested, json(%({"a": {"x-mcp-header": true}})).as_h)["Mcp-Param-Deep"].should eq("true")
    MCP::ParameterHeaders.build(nested, json(%({"a": null})).as_h).should be_empty
    {"us-west1" => "us-west1", " padded " => "=?base64?IHBhZGRlZCA=?=", "line1\nline2" => "=?base64?bGluZTEKbGluZTI=?=",
     "=?base64?literal?=" => "=?base64?PT9iYXNlNjQ/bGl0ZXJhbD89?="}.each do |value, encoded|
      MCP::ParameterHeaders.encode(value).should eq(encoded)
    end
  end
end
